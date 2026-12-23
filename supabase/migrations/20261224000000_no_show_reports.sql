-- No-show reports (Season 2 match week, step 4; docs/season2-match-week-plan.md section 4): in regular-season
-- matches with `schedule_by`, a captain whose team has 4 players checked in can report the other team as a
-- no-show, 15 to 60 minutes after the start and before anything is scored. It's a series forfeit at once and
-- counts toward the 2-forfeit limit. Staff can overturn it, which puts the match and the count back.
-- Every other match keeps forfeits as a Staff decision.

create table public.no_show_reports (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  -- The match time it's about: one report per time, so an overturned one can't just be sent again.
  match_time timestamptz not null,
  team_id uuid not null references public.teams (id) on delete cascade,
  absent_team_id uuid not null references public.teams (id) on delete cascade,
  reported_by uuid references public.profiles (id) on delete set null,
  source public.submission_source not null default 'site',
  -- What the match goes back to when Staff overturn it.
  status_before public.match_status not null,
  created_at timestamptz not null default now(),
  overturned_at timestamptz,
  overturned_by uuid references public.profiles (id) on delete set null,
  overturn_reason text,
  unique (match_id, match_time)
);
create index no_show_reports_team_idx on public.no_show_reports (team_id);
create index no_show_reports_absent_team_idx on public.no_show_reports (absent_team_id);
create index no_show_reports_reported_by_idx on public.no_show_reports (reported_by);
create index no_show_reports_overturned_by_idx on public.no_show_reports (overturned_by) where overturned_by is not null;
comment on table public.no_show_reports is
  'Captains reporting the other team as a no-show. No grants: read with match_no_show(), written only by report_no_show(_as) and admin_overturn_no_show. Not on the audit trigger: both write their own row.';
alter table public.no_show_reports enable row level security;
revoke all on public.no_show_reports from anon, authenticated;

-- Why this team can't report the other one now; null = it can. The site mirrors the times in lib/noShow.ts.
create function public.no_show_problem(m public.matches, p_team_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when m.schedule_by is null or m.stage <> 'regular' then 'In this match only Staff record a no-show'
    when m.time_tbd then 'This match has no time yet'
    when exists (select 1 from public.no_show_reports r where r.match_id = m.id and r.match_time = m.scheduled_at)
      then 'A no-show was already reported for this match. Staff decide what happens now.'
    when m.status in ('confirmed', 'forfeit', 'cancelled') then 'This match is already settled'
    when m.status = 'disputed' then 'This match has an open dispute, so Staff decide'
    when now() < m.scheduled_at + interval '15 minutes' then 'You can report a no-show from 15 minutes after the match time'
    when now() >= m.scheduled_at + interval '60 minutes' then 'A no-show can be reported until 1 hour after the match time. Ask Staff now.'
    when exists (select 1 from public.match_maps x where x.match_id = m.id)
      or exists (select 1 from public.report_submissions x where x.match_id = m.id)
      or exists (select 1 from public.caster_map_stats x where x.match_id = m.id)
      or exists (select 1 from public.imported_map_stats x where x.match_id = m.id)
      then 'This match already has scores, so it was played. Use a dispute if something is wrong.'
    when not public.team_checked_in(m.id, p_team_id) then 'Your team needs 4 players checked in to report a no-show. Ask Staff if yours are here.'
  end;
$$;

create function public.report_no_show_as(p_actor uuid, p_match_id uuid, p_source public.submission_source default 'site')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_team uuid;
  v_absent uuid;
  v_problem text;
  v_id uuid;
  v_forfeits int;
begin
  -- Locked first: when both captains report at once, the second one finds a settled match.
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  v_team := case when public.is_captain_of_for(p_actor, m.home_team_id) then m.home_team_id
                 when public.is_captain_of_for(p_actor, m.away_team_id) then m.away_team_id end;
  if v_team is null then
    raise exception 'Only a captain, co-captain or manager of the two teams can report a no-show' using errcode = '42501';
  end if;
  v_absent := case when v_team = m.home_team_id then m.away_team_id else m.home_team_id end;
  v_problem := public.no_show_problem(m, v_team);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;

  insert into public.no_show_reports (match_id, match_time, team_id, absent_team_id, reported_by, source, status_before)
  values (m.id, m.scheduled_at, v_team, v_absent, p_actor, p_source, m.status) returning id into v_id;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.teams set forfeit_count = forfeit_count + 1 where id = v_absent returning forfeit_count into v_forfeits;
  perform public.desk_close_pending(m.id);
  update public.matches
     set status = 'forfeit', forfeit_team_id = v_absent, double_forfeit = false, winner_team_id = v_team,
         home_series = null, away_series = null, confirmed_at = now(), result_source = 'forfeit'
   where id = m.id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  -- A captain did this, not Staff: logged as the bot, naming the teams.
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (null, 'system', 'no_show_reported', 'matches', m.id::text, jsonb_build_object('status', m.status),
          jsonb_build_object('team_id', v_team, 'forfeit_team_id', v_absent, 'forfeits', v_forfeits));
  perform public.no_show_changed(v_id, m.id, 'reported');
  return jsonb_build_object('absent_team_id', v_absent, 'forfeits', v_forfeits);
end;
$$;

-- Discord hears at once (discord-sync); the outbox row is the scheduler's retry. Posts are claimed, so never twice.
create function public.no_show_changed(p_report_id uuid, p_match_id uuid, p_event text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payload jsonb := jsonb_build_object('report_id', p_report_id, 'match_id', p_match_id, 'event', p_event);
begin
  perform public.enqueue_notification('no_show', v_payload);
  perform public.discord_sync_enqueue('no_show_changed', v_payload);
end;
$$;

create function public.report_no_show(p_match_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in to report a no-show' using errcode = '42501';
  end if;
  return public.report_no_show_as((select auth.uid()), p_match_id, 'site');
end;
$$;

-- For the bot: the caller's team in this match (null = not a captain) and why it can't report. Without a match:
-- the one the caller captains that started within the last hour (matches of a team are 2 hours apart).
create function public.no_show_check(p_actor uuid, p_match_id uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object('match_id', m.id, 'team_id', t.id, 'problem', public.no_show_problem(m, t.id))
    from public.matches m
    join public.teams t on t.id in (m.home_team_id, m.away_team_id) and public.is_captain_of_for(p_actor, t.id)
   where case when p_match_id is not null then m.id = p_match_id
              else m.schedule_by is not null and not m.time_tbd
                   and m.scheduled_at between now() - interval '1 hour' and now() end
   order by m.scheduled_at desc, t.id
   limit 1;
$$;

-- The match page. Everyone sees a report on this match time; `problem` and `may_report` are for the caller's own team.
create function public.match_no_show(p_match_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
           'may_report', c.team_id is not null and public.no_show_problem(m, c.team_id) is null,
           'problem', case when c.team_id is not null then public.no_show_problem(m, c.team_id) end,
           'report', (select jsonb_build_object('team_id', r.team_id, 'absent_team_id', r.absent_team_id, 'at', r.created_at,
                                                'overturned_at', r.overturned_at, 'overturn_reason', r.overturn_reason,
                                                -- False once Staff replaced the forfeit with another result.
                                                'stands', r.overturned_at is null and m.status = 'forfeit' and m.forfeit_team_id = r.absent_team_id)
                        from public.no_show_reports r where r.match_id = m.id and r.match_time = m.scheduled_at))
    from public.matches m
    left join lateral (
      select t.id as team_id from public.teams t
       where t.id in (m.home_team_id, m.away_team_id) and public.is_captain_of_for((select auth.uid()), t.id)
       order by t.id = m.home_team_id desc limit 1) c on true
   where m.id = p_match_id;
$$;

-- Staff take a no-show back: the match is open again as it was, and the forfeit comes off the count.
create function public.admin_overturn_no_show(p_match_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  r public.no_show_reports;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  select * into r from public.no_show_reports where match_id = m.id and match_time = m.scheduled_at and overturned_at is null for update;
  if not found or m.status <> 'forfeit' or m.forfeit_team_id is distinct from r.absent_team_id then
    raise exception 'This match has no reported no-show to overturn' using errcode = 'P0001';
  end if;
  if (select s.status from public.seasons s where s.id = m.season_id) = 'complete' then
    raise exception 'The season has ended, so its results are final' using errcode = 'P0001';
  end if;

  update public.no_show_reports set overturned_at = now(), overturned_by = (select auth.uid()), overturn_reason = btrim(p_reason) where id = r.id;
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform public.undo_forfeit_counts(m);
  update public.matches
     set status = r.status_before, forfeit_team_id = null, winner_team_id = null, confirmed_at = null, result_source = null
   where id = m.id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('no_show_overturned', m.id, jsonb_build_object('status', m.status, 'forfeit_team_id', m.forfeit_team_id),
    jsonb_build_object('status', r.status_before, 'team_id', r.absent_team_id, 'reason', btrim(p_reason)));
  perform public.no_show_changed(r.id, m.id, 'overturned');
  -- The last forfeit of the season can have built the bracket already: Staff have to check its seeds.
  return jsonb_build_object('bracket_exists', exists (
    select 1 from public.playoff_brackets b where b.season_id = m.season_id and b.division_id is not distinct from m.division_id));
end;
$$;

-- Readable lines in the public audit log.
do $$
declare
  v text := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new text;
begin
  v_new := replace(v, $q$    when p_action in ('checkin_added', 'checkin_removed') then$q$,
$q$    when p_action = 'no_show_reported' then
      coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'team_id'), 'A team') || ' reported '
      || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'forfeit_team_id'), 'the other team')
      || ' as a no-show in ' || public.audit_row_label('matches', p_row_id, null) || ': series forfeit'
    when p_action = 'no_show_overturned' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' overturned the no-show of '
      || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'team_id'), 'a team')
      || ' in ' || public.audit_row_label('matches', p_row_id, null) || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('checkin_added', 'checkin_removed') then$q$);
  if v_new = v then raise exception 'audit_summary patch did not apply'; end if;
  execute v_new;
end $$;

revoke execute on function public.no_show_problem(public.matches, uuid), public.report_no_show_as(uuid, uuid, public.submission_source),
  public.no_show_changed(uuid, uuid, text), public.report_no_show(uuid), public.no_show_check(uuid, uuid), public.match_no_show(uuid),
  public.admin_overturn_no_show(uuid, text) from public, anon, authenticated;
grant execute on function public.report_no_show(uuid), public.admin_overturn_no_show(uuid, text) to authenticated;
grant execute on function public.match_no_show(uuid) to anon, authenticated;
grant execute on function public.report_no_show_as(uuid, uuid, public.submission_source), public.no_show_check(uuid, uuid) to service_role;
grant select on public.no_show_reports to service_role;
