-- Playoffs are team-scheduled too (owner, Nov 30 2026). Staff set each playoff round's deadline when
-- they create it, so the window to play is the league week of the deadline (Monday 12:00 AM to the
-- deadline) rather than the match's week number. In the playoffs a match with no agreed time can't be
-- a double forfeit (the bracket needs a winner): if neither team (or both) proposed in time, the
-- higher seed (the home team) advances and the lower seed takes the forfeit.

create or replace function public.match_time_problem(p_match_id uuid, p_at timestamptz, p_min_lead interval default interval '1 hour')
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_tz text;
  v_start timestamptz;
  v_clash record;
begin
  select * into m from public.matches where id = p_match_id;
  if not found then
    return 'Match not found.';
  end if;
  select coalesce(timezone, 'America/New_York') into v_tz from public.seasons where id = m.season_id;
  if m.play_by is null then
    return 'This match has a fixed time. Ask the other team with a reschedule request instead.';
  end if;
  if m.status <> 'scheduled' then
    return 'This match has started or finished, so its time can''t change.';
  end if;
  if not m.time_tbd and m.scheduled_at < now() + interval '1 hour' then
    return 'The match starts within an hour, so its time can''t change now.';
  end if;
  if p_at < now() + p_min_lead then
    return case when p_min_lead >= interval '1 hour' then 'Pick a time at least 1 hour from now.'
                else 'That time has passed or is too close now. Propose a new one.' end;
  end if;
  -- The window is the league week of the deadline (Monday 12:00 AM to the deadline), so a playoff
  -- round's deadline set by staff decides its week.
  v_start := (date_trunc('week', (m.play_by at time zone v_tz))::date)::timestamp at time zone v_tz;
  if p_at < v_start then
    return format('This match is played the week of %s. Pick a time from %s ET on.',
                  to_char(v_start at time zone v_tz, 'Mon FMDD'), to_char(v_start at time zone v_tz, 'Dy Mon FMDD'));
  end if;
  if p_at > m.play_by then
    return format('The match has to start by %s ET.', to_char(m.play_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  -- Each team needs 2 hours between its own matches.
  select x.scheduled_at, h.tag as home_tag, a.tag as away_tag into v_clash
    from public.matches x
    join public.teams h on h.id = x.home_team_id
    join public.teams a on a.id = x.away_team_id
   where x.id <> m.id
     and x.status <> 'cancelled'
     and not x.time_tbd
     and (x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
     and x.scheduled_at > p_at - interval '2 hours'
     and x.scheduled_at < p_at + interval '2 hours'
   order by x.scheduled_at
   limit 1;
  if found then
    return format('That''s within 2 hours of %s vs %s at %s ET. Leave at least 2 hours between a team''s matches.',
                  v_clash.home_tag, v_clash.away_tag, to_char(v_clash.scheduled_at at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  return null;
end;
$$;

create or replace function public.enforce_match_deadlines()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_ids uuid[];
  v_x uuid;
  v_home boolean;
  v_away boolean;
  v_loser uuid;
  v_n integer := 0;
begin
  with u as (
    update public.match_time_proposals
       set status = 'expired', responded_at = now()
     where status = 'pending' and proposed_at < now() + interval '15 minutes'
    returning id
  )
  select array_agg(id) into v_ids from u;
  foreach v_x in array coalesce(v_ids, '{}') loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'quiet', true));
  end loop;

  for m in
    select * from public.matches
     where time_tbd and status = 'scheduled' and play_by <= now()
     for update skip locked
  loop
    v_home := exists (select 1 from public.match_time_proposals p
                       where p.match_id = m.id and p.team_id = m.home_team_id and p.created_at <= m.play_by - interval '24 hours');
    v_away := exists (select 1 from public.match_time_proposals p
                       where p.match_id = m.id and p.team_id = m.away_team_id and p.created_at <= m.play_by - interval '24 hours');
    v_loser := case when v_home and not v_away then m.away_team_id
                    when v_away and not v_home then m.home_team_id
                    -- Playoffs need a winner: the higher seed (home) advances instead of a double forfeit.
                    when m.stage = 'playoff' then m.away_team_id end;

    perform set_config('hal.no_audit', 'on', true);
    perform set_config('hal.internal', 'on', true);
    update public.matches
       set status = 'forfeit', forfeit_team_id = v_loser, double_forfeit = v_loser is null,
           winner_team_id = case when v_loser is null then null
                                 when v_loser = m.home_team_id then m.away_team_id else m.home_team_id end,
           home_series = null, away_series = null, confirmed_at = now(), result_source = 'forfeit'
     where id = m.id;
    if m.stage <> 'preseason' then
      update public.teams set forfeit_count = forfeit_count + 1
       where id in (m.home_team_id, m.away_team_id) and (v_loser is null or id = v_loser);
    end if;
    perform set_config('hal.internal', '', true);
    perform set_config('hal.no_audit', '', true);

    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (null, 'system', 'update', 'matches', m.id::text,
            jsonb_build_object('status', m.status),
            jsonb_build_object('status', 'forfeit', 'forfeit_team_id', v_loser, 'double_forfeit', v_loser is null,
                               'reason', case when v_loser is null
                                              then 'No match time agreed by the deadline: both teams forfeit (rule 6.6)'
                                              when m.stage = 'playoff' and v_home = v_away
                                              then 'No playoff match time agreed by the deadline: the higher seed advances (rule 6.6)'
                                              else 'No match time agreed by the deadline: the team that never proposed a time forfeits (rule 6.6)' end));
    perform public.enqueue_notification('match_unplayed', jsonb_build_object('match_id', m.id));
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;
