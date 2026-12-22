-- Team-scheduled matches (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Proposals (captains only, time rules, a new proposal replaces a waiting one, accept sets the
-- time), the 1-hour gap between a team's matches (and closing proposals it makes impossible), no check-in/report/reschedule before a time is
-- agreed, and the deadline as a written rule (no automatic forfeits; staff forfeit by hand).
-- These are the rules without matches.schedule_by (Season 1, playoffs); Season 2's are in
-- match_week_scheduling_test.sql.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  -- u1 captain A, u2 captain B, u3 captain C, u4 admin (on no team), u5 plain player on A
  v_season uuid;
  v_a uuid; v_b uuid; v_c uuid;
  m1 uuid; m2 uuid; m3 uuid; m4 uuid; m5 uuid;
  p1 uuid; p2 uuid; p3 uuid; p4 uuid;
  v_checks int := 0;
  v_n int;
  -- This league week's deadline stand-in: Sunday 11:59 PM ET, so proposals stay in the deadline's week.
  v_pb timestamptz := (date_trunc('week', now() at time zone 'America/New_York') + interval '7 days' - interval '1 minute') at time zone 'America/New_York';
  v_row record;
  x uuid;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'ts' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'ts' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now(), cod_rank = 'gold'
   where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[4], 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('TS ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  -- Week 1 is this week (Monday of today, league time).
  update public.seasons
     set status = 'signups', roster_lock_at = null,
         starts_on = date_trunc('week', (now() at time zone 'America/New_York'))::date
   where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TS A ' || left(gen_random_uuid()::text, 4), 'TSA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TS B ' || left(gen_random_uuid()::text, 4), 'TSB', u[2], 'approved') returning id into v_b;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TS C ' || left(gen_random_uuid()::text, 4), 'TSC', u[3], 'approved') returning id into v_c;
  insert into public.team_members (team_id, user_id, role) values (v_a, u[5], 'starter');

  -- create_matches with a deadline makes a team-scheduled match (admin claims).
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.create_matches(v_season, jsonb_build_array(jsonb_build_object(
    'division_id', null, 'week', 1, 'stage', 'regular',
    'home_team_id', v_a, 'away_team_id', v_b, 'play_by', v_pb::text)));
  reset role;
  select id into m1 from public.matches where season_id = v_season and home_team_id = v_a and away_team_id = v_b;
  if not exists (select 1 from public.matches where id = m1 and time_tbd and play_by is not null and scheduled_at = play_by) then
    raise exception 'FAIL: create_matches did not make a team-scheduled match';
  end if;
  update public.matches set schedule_by = null where id = m1; -- the older rules
  v_checks := v_checks + 1;

  -- Week 1: A vs C (m2); week 2: B vs C (m3).
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_a, v_c, v_pb, v_pb, true, v_pb)
  returning id into m2;
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 2, 'regular', v_b, v_c, now() + interval '10 days', now() + interval '10 days', true, now() + interval '10 days')
  returning id into m3;

  -- 1. Only captains of the two teams propose.
  begin
    perform public.match_propose_time_as(u[5], m1, now() + interval '5 hours');
    raise exception 'FAIL: a non-captain proposed a time';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlstate <> '42501' then raise exception 'FAIL: non-captain: %', sqlerrm; end if;
  end;
  begin
    perform public.match_propose_time_as(u[3], m1, now() + interval '5 hours');
    raise exception 'FAIL: a captain of another team proposed a time';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  v_checks := v_checks + 2;

  -- 2. Time rules: 1 hour notice, by the deadline, inside the match's week.
  begin
    perform public.match_propose_time_as(u[1], m1, now() + interval '20 minutes');
    raise exception 'FAIL: proposed a time 20 minutes away';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%at least 1 hour%' then raise exception 'FAIL: notice: %', sqlerrm; end if;
  end;
  -- The deadline is a written rule only: a time after it is allowed.
  if public.match_time_problem(m1, now() + interval '4 days') is not null then
    raise exception 'FAIL: a time after the deadline was refused: %', public.match_time_problem(m1, now() + interval '4 days');
  end if;
  if public.league_week_start(v_season, 2) > now() + interval '2 hours' then
    begin
      perform public.match_propose_time_as(u[2], m3, now() + interval '2 hours');
      raise exception 'FAIL: proposed a week 2 match in week 1';
    exception when others then
      if sqlerrm like 'FAIL%' then raise; end if;
      if sqlerrm not like '%Pick a time from%' then raise exception 'FAIL: week: %', sqlerrm; end if;
    end;
  end if;
  v_checks := v_checks + 3;

  -- 3. A proposes; B counters (A's becomes declined); A can't answer its own; A accepts B's.
  p1 := public.match_propose_time_as(u[1], m1, now() + interval '5 hours');
  p2 := public.match_propose_time_as(u[2], m1, now() + interval '6 hours');
  if (select status from public.match_time_proposals where id = p1) <> 'declined' then
    raise exception 'FAIL: the counter-proposal did not replace the waiting one';
  end if;
  begin
    perform public.match_respond_time_as(u[2], p2, true);
    raise exception 'FAIL: a team accepted its own proposal';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform public.match_respond_time_as(u[1], p2, true);
  select * into v_row from public.matches where id = m1;
  if v_row.time_tbd or v_row.scheduled_at <> date_trunc('minute', now() + interval '6 hours') then
    raise exception 'FAIL: accepting did not set the time (%, %)', v_row.time_tbd, v_row.scheduled_at;
  end if;
  if (select count(*) from public.notifications_outbox where type = 'match_time_proposal' and payload ->> 'proposal_id' in (p1::text, p2::text)) < 3 then
    raise exception 'FAIL: proposal events not queued';
  end if;
  v_checks := v_checks + 4;

  -- 4. A team's matches need 1 hour between them: A vs C can't be 30 minutes after A vs B, but an
  --    hour after is fine. Then the race: A vs C's 1-hour-later proposal waits while A vs B moves
  --    next to it, so the waiting proposal is closed as a time conflict (and the bot is told).
  begin
    perform public.match_propose_time_as(u[3], m2, now() + interval '6 hours 30 minutes');
    raise exception 'FAIL: booked A twice within 1 hour';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%within 1 hour%' then raise exception 'FAIL: clash: %', sqlerrm; end if;
  end;
  p3 := public.match_propose_time_as(u[3], m2, now() + interval '7 hours');
  p4 := public.match_propose_time_as(u[2], m1, now() + interval '7 hours 15 minutes');
  perform public.match_respond_time_as(u[1], p4, true);
  if (select status::text || '/' || coalesce(closed_reason, '') || '/' || coalesce(conflict_match_id::text, '')
        from public.match_time_proposals where id = p3) <> 'expired/time_conflict/' || m1::text then
    raise exception 'FAIL: the clashing proposal was not closed as a time conflict';
  end if;
  if not exists (select 1 from public.notifications_outbox where type = 'match_time_proposal'
                  and payload ->> 'proposal_id' = p3::text and (payload ->> 'conflict')::boolean) then
    raise exception 'FAIL: no conflict event queued';
  end if;
  v_checks := v_checks + 4;

  -- 5. No check-in, report or reschedule request while the time is TBD.
  begin
    insert into public.checkins (match_id, team_id, captain_id, player_ids, checked_in_at, source)
    values (m2, v_a, u[1], array[u[1], u[5], u[1], u[5]], now(), 'site');
    raise exception 'FAIL: checked in before a time was agreed';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%agreed on a time%' then raise exception 'FAIL: check-in guard: %', sqlerrm; end if;
  end;
  begin
    insert into public.reschedule_requests (match_id, requested_by_team_id, requested_by, proposed_at)
    values (m1, v_a, u[1], now() + interval '2 days');
    raise exception 'FAIL: reschedule request on a team-scheduled match';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%Propose a new time%' then raise exception 'FAIL: reschedule guard: %', sqlerrm; end if;
  end;
  v_checks := v_checks + 2;

  -- 6. Deadlines are a written rule only: matches past the deadline with no time stay scheduled,
  --    nobody's forfeit count moves, and only proposals about to pass expire.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_a, v_b, now() - interval '1 minute', now() - interval '1 minute', true, now() - interval '1 minute')
  returning id into m4;
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_b, v_c, now() - interval '1 minute', now() - interval '1 minute', true, now() - interval '1 minute')
  returning id into m5;
  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at, status, created_at)
  values (m4, v_b, u[2], now() + interval '5 minutes', 'pending', now() - interval '3 days')
  returning id into p1;
  insert into public.matches (season_id, week, stage, playoff_round, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 9, 'playoff', 1, v_c, v_a, now() - interval '1 minute', now() - interval '1 minute', true, now() - interval '1 minute')
  returning id into m3;
  update public.teams set forfeit_count = 0 where id in (v_a, v_b, v_c);

  v_n := public.enforce_match_deadlines();
  if v_n <> 1 or (select status from public.match_time_proposals where id = p1) <> 'expired' then
    raise exception 'FAIL: expected only the near proposal to expire (got %)', v_n;
  end if;
  if exists (select 1 from public.matches where id in (m3, m4, m5) and (status <> 'scheduled' or not time_tbd)) then
    raise exception 'FAIL: a match past its deadline was forfeited automatically';
  end if;
  if exists (select 1 from public.teams where id in (v_a, v_b, v_c) and forfeit_count <> 0) then
    raise exception 'FAIL: forfeit counts moved';
  end if;
  -- A captain can still propose a time after the deadline.
  p2 := public.match_propose_time_as(u[2], m5, now() + interval '3 hours');
  if p2 is null then raise exception 'FAIL: no proposal after the deadline'; end if;
  v_checks := v_checks + 4;

  -- 7. Staff record a double forfeit by hand, then clear it: both counts go back down.
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_forfeit_match(m4, 'both', 'No time agreed by the deadline (rule 6.6)');
  reset role;
  if (select array_agg(forfeit_count order by name) from public.teams where id in (v_a, v_b)) <> array[1, 1]::smallint[] then
    raise exception 'FAIL: staff double forfeit counts %', (select array_agg(forfeit_count order by name) from public.teams where id in (v_a, v_b));
  end if;
  if (select count(*) from public.match_results_v where match_id = m4 and not won and maps_won = 0 and maps_lost = public.series_wins_needed()) <> 2 then
    raise exception 'FAIL: a double forfeit is not a 0-2 loss for both teams';
  end if;
  set local role authenticated;
  perform public.admin_clear_result(m4);
  reset role;
  if (select array_agg(forfeit_count order by name) from public.teams where id in (v_a, v_b)) <> array[0, 0]::smallint[] then
    raise exception 'FAIL: clearing a double forfeit left counts %', (select array_agg(forfeit_count order by name) from public.teams where id in (v_a, v_b));
  end if;
  if (select double_forfeit from public.matches where id = m4) then raise exception 'FAIL: double flag kept'; end if;
  v_checks := v_checks + 3;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
