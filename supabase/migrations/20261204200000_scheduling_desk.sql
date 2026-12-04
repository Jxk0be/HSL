-- Step 10: Admin → Scheduling. Staff (Admin and Staff, is_admin()) follow every regular-season and
-- playoff match's scheduling and override it: set a time, extend a deadline, forfeit one team or
-- both. Recusal through can_staff_match; every action writes one readable audit row with the
-- reason and queues a 'match_staff_action' outbox event (the bot posts it in the matchup channel
-- and both team channels).

-- ---------------------------------------------------------------------------------------------
-- 1. What happens if the deadline passes with no agreed time (mirrors enforce_match_deadlines).
-- ---------------------------------------------------------------------------------------------
create function public.match_tried_flags(p_match_id uuid)
returns table (home_tried boolean, away_tried boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.match_time_proposals p
                  where p.match_id = m.id and p.team_id = m.home_team_id and p.created_at <= m.play_by - interval '24 hours'),
         exists (select 1 from public.match_time_proposals p
                  where p.match_id = m.id and p.team_id = m.away_team_id and p.created_at <= m.play_by - interval '24 hours')
    from public.matches m
   where m.id = p_match_id and m.play_by is not null;
$$;
revoke all on function public.match_tried_flags(uuid) from public, anon, authenticated;

/** 'away_forfeits' | 'home_forfeits' | 'double' | 'seed' (playoffs: the higher seed, home, advances). */
create function public.deadline_outcome(p_stage public.match_stage, p_home_tried boolean, p_away_tried boolean)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_home_tried and not p_away_tried then 'away_forfeits'
              when p_away_tried and not p_home_tried then 'home_forfeits'
              when p_stage = 'playoff' then 'seed'
              else 'double' end;
$$;
grant execute on function public.deadline_outcome(public.match_stage, boolean, boolean) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. The desk: one row per regular/playoff match of a season (optionally one week).
-- ---------------------------------------------------------------------------------------------
create function public.scheduling_desk(p_season_id uuid, p_week integer default null)
returns table (
  match_id uuid, division_id uuid, division_name text, stage public.match_stage, playoff_round integer, week integer,
  status public.match_status, time_tbd boolean, scheduled_at timestamptz, default_at timestamptz, play_by timestamptz,
  double_forfeit boolean, forfeit_team_id uuid, winner_team_id uuid, home_series integer, away_series integer,
  home_team_id uuid, home_name text, home_tag text, home_logo_url text, home_forfeits integer,
  away_team_id uuid, away_name text, away_tag text, away_logo_url text, away_forfeits integer,
  home_tried boolean, away_tried boolean, proposal_count integer, pending_proposal jsonb,
  predicted_outcome text, reschedule jsonb, discord_match_channel_id text, recused boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Only Admin and Staff can open the scheduling desk' using errcode = '42501';
  end if;
  return query
  select m.id, m.division_id, d.name, m.stage, m.playoff_round::int, m.week::int,
         m.status, m.time_tbd, m.scheduled_at, m.default_at, m.play_by,
         m.double_forfeit, m.forfeit_team_id, m.winner_team_id, m.home_series::int, m.away_series::int,
         ht.id, ht.name, ht.tag, ht.logo_url, ht.forfeit_count,
         at.id, at.name, at.tag, at.logo_url, at.forfeit_count,
         coalesce(tf.home_tried, false), coalesce(tf.away_tried, false),
         (select count(*)::int from public.match_time_proposals p where p.match_id = m.id),
         (select jsonb_build_object('id', p.id, 'team_id', p.team_id, 'proposed_at', p.proposed_at, 'created_at', p.created_at,
                                    'by', coalesce(pr.discord_username, pr.activision_id))
            from public.match_time_proposals p
            left join public.profiles pr on pr.id = p.proposed_by
           where p.match_id = m.id and p.status = 'pending'
           order by p.created_at desc limit 1),
         case when m.time_tbd and m.play_by is not null and m.status = 'scheduled'
              then public.deadline_outcome(m.stage, coalesce(tf.home_tried, false), coalesce(tf.away_tried, false)) end,
         (select jsonb_build_object('id', r.id, 'team_id', r.requested_by_team_id, 'proposed_at', r.proposed_at,
                                    'status', r.status, 'created_at', r.created_at, 'responded_at', r.responded_at)
            from public.reschedule_requests r
           where r.match_id = m.id
           order by r.status = 'pending' desc, r.created_at desc limit 1),
         m.discord_match_channel_id,
         public.is_party_to_match(m.id)
    from public.matches m
    join public.teams ht on ht.id = m.home_team_id
    join public.teams at on at.id = m.away_team_id
    left join public.divisions d on d.id = m.division_id
    left join lateral public.match_tried_flags(m.id) tf on true
   where m.season_id = p_season_id
     and m.stage in ('regular', 'playoff')
     and (p_week is null or m.week = p_week)
   order by m.week, coalesce(m.play_by, m.scheduled_at), m.scheduled_at, ht.name;
end;
$$;
revoke all on function public.scheduling_desk(uuid, integer) from public, anon;
grant execute on function public.scheduling_desk(uuid, integer) to authenticated;

/** Every time proposal and reschedule request of a match, newest first (staff). */
create function public.match_time_history(p_match_id uuid)
returns table (kind text, id uuid, team_id uuid, team_tag text, by_name text, proposed_at timestamptz, status public.reschedule_status,
               created_at timestamptz, responded_at timestamptz, responded_by_name text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Only Admin and Staff can see scheduling history' using errcode = '42501';
  end if;
  return query
  select x.* from (
    select 'proposal'::text, p.id, p.team_id, t.tag, coalesce(a.discord_username, a.activision_id), p.proposed_at, p.status,
           p.created_at, p.responded_at, coalesce(b.discord_username, b.activision_id)
      from public.match_time_proposals p
      join public.teams t on t.id = p.team_id
      left join public.profiles a on a.id = p.proposed_by
      left join public.profiles b on b.id = p.responded_by
     where p.match_id = p_match_id
    union all
    select 'reschedule'::text, r.id, r.requested_by_team_id, t.tag, coalesce(a.discord_username, a.activision_id), r.proposed_at, r.status,
           r.created_at, r.responded_at, coalesce(b.discord_username, b.activision_id)
      from public.reschedule_requests r
      left join public.teams t on t.id = r.requested_by_team_id
      left join public.profiles a on a.id = r.requested_by
      left join public.profiles b on b.id = r.responded_by
     where r.match_id = p_match_id
  ) x
  order by 8 desc;
end;
$$;
revoke all on function public.match_time_history(uuid) from public, anon;
grant execute on function public.match_time_history(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Shared checks and the audit row.
-- ---------------------------------------------------------------------------------------------
create function public.desk_match_for_update(p_match_id uuid, p_reason text)
returns public.matches
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
begin
  if not public.is_admin() then
    raise exception 'Only Admin and Staff can do this' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then
    raise exception 'Give a reason. It goes in the public audit log and the Discord post.' using errcode = 'P0001';
  end if;
  if length(p_reason) > 500 then
    raise exception 'Keep the reason under 500 characters' using errcode = 'P0001';
  end if;
  return m;
end;
$$;
revoke all on function public.desk_match_for_update(uuid, text) from public, anon, authenticated;

create function public.desk_audit(p_action text, p_match_id uuid, p_old jsonb, p_new jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(),
          case when public.is_owner() then 'owner' else 'admin' end,
          p_action, 'matches', p_match_id::text, p_old, p_new);
$$;
revoke all on function public.desk_audit(text, uuid, jsonb, jsonb) from public, anon, authenticated;

/** Withdraw pending time proposals and reschedule requests quietly (staff took over). */
create function public.desk_close_pending(p_match_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  for v_id in
    update public.match_time_proposals set status = 'cancelled', responded_at = now(), responded_by = auth.uid()
     where match_id = p_match_id and status = 'pending'
    returning id
  loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_id, 'quiet', true));
  end loop;
  update public.reschedule_requests set status = 'cancelled', responded_at = now(), responded_by = auth.uid()
   where match_id = p_match_id and status = 'pending';
end;
$$;
revoke all on function public.desk_close_pending(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Set the time.
-- ---------------------------------------------------------------------------------------------
create function public.admin_set_match_time(p_match_id uuid, p_at timestamptz, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  if m.status not in ('scheduled', 'checkin_open', 'awaiting_reports') then
    raise exception 'This match is already % and can''t be moved', replace(m.status::text, '_', ' ') using errcode = 'P0001';
  end if;
  if exists (select 1 from public.report_submissions where match_id = p_match_id) then
    raise exception 'A captain already reported this match. Clear or set the result instead.' using errcode = 'P0001';
  end if;
  if p_at is null or p_at <= now() then
    raise exception 'Pick a time in the future' using errcode = 'P0001';
  end if;
  if m.play_by is not null and p_at > m.play_by then
    raise exception 'That''s after the deadline (%). Extend the deadline first.',
      to_char(m.play_by at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"') using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform public.desk_close_pending(p_match_id);
  -- Check-ins and reminders belonged to the old time.
  delete from public.checkins where match_id = p_match_id;
  delete from public.bot_events
   where match_id = p_match_id and kind in ('reminder_24h', 'reminder_1h', 'checkin', 'checkin_missing', 'checkin_missing_admin', 'unreported_admin');
  update public.matches
     set scheduled_at = p_at, time_tbd = false, status = 'scheduled',
         default_at = case when play_by is null then p_at else default_at end
   where id = p_match_id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('time_set', p_match_id,
    jsonb_build_object('scheduled_at', case when m.time_tbd then null else m.scheduled_at end),
    jsonb_build_object('scheduled_at', p_at, 'reason', btrim(p_reason)));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'time_set', 'at', p_at, 'moved', not m.time_tbd, 'reason', btrim(p_reason)));
end;
$$;
revoke all on function public.admin_set_match_time(uuid, timestamptz, text) from public, anon;
grant execute on function public.admin_set_match_time(uuid, timestamptz, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. Extend the deadline (team-scheduled matches).
-- ---------------------------------------------------------------------------------------------
create function public.admin_extend_deadline(p_match_id uuid, p_play_by timestamptz, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  if m.play_by is null then
    raise exception 'This match has a fixed time, not a deadline. Set its time instead.' using errcode = 'P0001';
  end if;
  if m.status <> 'scheduled' then
    raise exception 'This match is already % and its deadline can''t change', replace(m.status::text, '_', ' ') using errcode = 'P0001';
  end if;
  if p_play_by is null or p_play_by <= m.play_by then
    raise exception 'The new deadline has to be later than the current one' using errcode = 'P0001';
  end if;
  if p_play_by < now() + interval '1 hour' then
    raise exception 'The new deadline has to be at least 1 hour away' using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  -- While no time is agreed, scheduled_at and default_at hold the deadline (placeholder).
  update public.matches
     set play_by = p_play_by,
         scheduled_at = case when time_tbd then p_play_by else scheduled_at end,
         default_at = case when time_tbd then p_play_by else default_at end
   where id = p_match_id;
  -- Deadline reminders count from the new deadline.
  delete from public.bot_events where match_id = p_match_id and kind like 'sched_remind:%';
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('deadline_extended', p_match_id,
    jsonb_build_object('play_by', m.play_by),
    jsonb_build_object('play_by', p_play_by, 'reason', btrim(p_reason)));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'deadline_extended', 'play_by', p_play_by, 'reason', btrim(p_reason)));
end;
$$;
revoke all on function public.admin_extend_deadline(uuid, timestamptz, text) from public, anon;
grant execute on function public.admin_extend_deadline(uuid, timestamptz, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Forfeit: one team or both (double forfeit, regular season only). Also overturns a settled
--    result, undoing any earlier forfeit counts first.
-- ---------------------------------------------------------------------------------------------
create function public.admin_forfeit_match(p_match_id uuid, p_side text, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_loser uuid;
  v_home int;
  v_away int;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  if p_side not in ('home', 'away', 'both') then
    raise exception 'Choose home, away or both' using errcode = 'P0001';
  end if;
  if m.status = 'cancelled' then
    raise exception 'This match was canceled' using errcode = 'P0001';
  end if;
  if p_side = 'both' and m.stage <> 'regular' then
    raise exception 'Double forfeits are for the regular season only: a playoff match needs a winner' using errcode = 'P0001';
  end if;
  v_loser := case p_side when 'home' then m.home_team_id when 'away' then m.away_team_id end;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform public.undo_forfeit_counts(m);
  if m.stage <> 'preseason' then
    update public.teams set forfeit_count = forfeit_count + 1
     where id in (m.home_team_id, m.away_team_id) and (v_loser is null or id = v_loser);
  end if;
  perform public.desk_close_pending(p_match_id);
  update public.matches
     set status = 'forfeit', forfeit_team_id = v_loser, double_forfeit = v_loser is null, time_tbd = false,
         winner_team_id = case when v_loser is null then null
                               when v_loser = m.home_team_id then m.away_team_id else m.home_team_id end,
         home_series = null, away_series = null, confirmed_at = now(), result_source = 'forfeit'
   where id = p_match_id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  select forfeit_count into v_home from public.teams where id = m.home_team_id;
  select forfeit_count into v_away from public.teams where id = m.away_team_id;
  perform public.desk_audit('forfeit_set', p_match_id,
    jsonb_build_object('status', m.status, 'forfeit_team_id', m.forfeit_team_id, 'double_forfeit', m.double_forfeit),
    jsonb_build_object('side', p_side, 'forfeit_team_id', v_loser, 'reason', btrim(p_reason),
                       'home_forfeits', v_home, 'away_forfeits', v_away));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'forfeit', 'side', p_side, 'reason', btrim(p_reason),
                       'overturned', m.status in ('confirmed', 'forfeit')));
  return jsonb_build_object('home_forfeits', v_home, 'away_forfeits', v_away);
end;
$$;
revoke all on function public.admin_forfeit_match(uuid, text, text) from public, anon;
grant execute on function public.admin_forfeit_match(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 7. Readable audit lines for the three actions.
-- ---------------------------------------------------------------------------------------------
create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('stats_saved', 'stats_cleared') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'stats_saved' then 'entered player stats for' else 'cleared the player stats of' end,
        public.audit_row_label('matches', p_row_id, null))
      || case when p_action = 'stats_saved'
              then format(' (%s %s, %s player lines)', p_new ->> 'maps', case when p_new ->> 'maps' = '1' then 'map' else 'maps' end, p_new ->> 'lines')
              else '' end
    when p_action in ('time_set', 'deadline_extended', 'forfeit_set') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'time_set' then
             'set the time of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'scheduled_at')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           when 'deadline_extended' then
             'extended the deadline of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'play_by')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           else
             case p_new ->> 'side'
               when 'both' then 'recorded a double forfeit in '
               else 'recorded a forfeit by ' || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'forfeit_team_id'), 'a team') || ' in '
             end || public.audit_row_label('matches', p_row_id, null)
         end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'HSL bot'
                else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
           case p_action when 'insert' then 'added' when 'update' then 'changed' when 'delete' then 'removed'
                else p_action end,
           public.audit_row_label(p_table, p_row_id, coalesce(p_new, p_old)))
         || case when p_action = 'update' then
              ': ' || (
                select string_agg(
                         format('%s %s → %s', replace(k, '_', ' '),
                                coalesce(p_old ->> k, '—'), coalesce(p_new ->> k, '—')),
                         ', ' order by k)
                  from jsonb_object_keys(coalesce(p_new, '{}'::jsonb)) k
              )
            else '' end
  end;
$$;

-- ---------------------------------------------------------------------------------------------
-- 8. Realtime for the desk.
-- ---------------------------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'match_time_proposals') then
    alter publication supabase_realtime add table public.match_time_proposals;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'reschedule_requests') then
    alter publication supabase_realtime add table public.reschedule_requests;
  end if;
end;
$$;
