-- Team-scheduled matches (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Proposals (captains only, time rules, a new proposal replaces a waiting one, accept sets the
-- time), the 2-hour gap between a team's matches, no check-in/report/reschedule before a time is
-- agreed, and the deadline: the team that never proposed forfeits, or both teams do.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  -- u1 captain A, u2 captain B, u3 captain C, u4 admin (on no team), u5 plain player on A
  v_season uuid;
  v_a uuid; v_b uuid; v_c uuid;
  m1 uuid; m2 uuid; m3 uuid; m4 uuid; m5 uuid;
  p1 uuid; p2 uuid;
  v_checks int := 0;
  v_n int;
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
  insert into public.staff_roles (user_id, role) values (u[4], 'admin');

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
    'home_team_id', v_a, 'away_team_id', v_b, 'play_by', (now() + interval '3 days')::text)));
  reset role;
  select id into m1 from public.matches where season_id = v_season and home_team_id = v_a and away_team_id = v_b;
  if not exists (select 1 from public.matches where id = m1 and time_tbd and play_by is not null and scheduled_at = play_by) then
    raise exception 'FAIL: create_matches did not make a team-scheduled match';
  end if;
  v_checks := v_checks + 1;

  -- Week 1: A vs C (m2); week 2: B vs C (m3).
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_a, v_c, now() + interval '3 days', now() + interval '3 days', true, now() + interval '3 days')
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
  begin
    perform public.match_propose_time_as(u[1], m1, now() + interval '4 days');
    raise exception 'FAIL: proposed a time after the deadline';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%has to start by%' then raise exception 'FAIL: deadline: %', sqlerrm; end if;
  end;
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

  -- 4. A team's matches need 2 hours between them: A vs C can't be 1 hour after A vs B.
  begin
    perform public.match_propose_time_as(u[3], m2, now() + interval '7 hours');
    raise exception 'FAIL: booked A twice within 2 hours';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%within 2 hours%' then raise exception 'FAIL: clash: %', sqlerrm; end if;
  end;
  v_checks := v_checks + 1;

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

  -- 6. Deadlines. m4: only B proposed early enough -> A forfeits. m5: nobody proposed -> double.
  --    m2: C proposed, but only 2 hours before the deadline -> double.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_a, v_b, now() - interval '1 minute', now() - interval '1 minute', true, now() - interval '1 minute')
  returning id into m4;
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_b, v_c, now() - interval '1 minute', now() - interval '1 minute', true, now() - interval '1 minute')
  returning id into m5;
  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at, status, created_at)
  values (m4, v_b, u[2], now() - interval '2 days', 'expired', now() - interval '3 days');
  update public.matches set play_by = now() - interval '1 minute', scheduled_at = now() - interval '1 minute' where id = m2;
  update public.matches set time_tbd = true where id = m2; -- the scheduled_at change above marked it agreed
  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at, status, created_at)
  values (m2, v_c, u[3], now() - interval '30 minutes', 'expired', now() - interval '2 hours');
  update public.teams set forfeit_count = 0 where id in (v_a, v_b, v_c);

  v_n := public.enforce_match_deadlines();
  if v_n <> 3 then raise exception 'FAIL: expected 3 forfeits, got %', v_n; end if;
  select * into v_row from public.matches where id = m4;
  if v_row.status <> 'forfeit' or v_row.forfeit_team_id <> v_a or v_row.winner_team_id <> v_b or v_row.double_forfeit then
    raise exception 'FAIL: the silent team did not forfeit alone';
  end if;
  select * into v_row from public.matches where id = m5;
  if v_row.status <> 'forfeit' or v_row.forfeit_team_id is not null or not v_row.double_forfeit or v_row.winner_team_id is not null then
    raise exception 'FAIL: no proposals should be a double forfeit';
  end if;
  if not (select double_forfeit from public.matches where id = m2) then
    raise exception 'FAIL: a last-day proposal should not count';
  end if;
  -- A: m4 + m2, B: m5, C: m5 + m2.
  if (select array_agg(forfeit_count order by name) from public.teams where id in (v_a, v_b, v_c)) <> array[2, 1, 2]::smallint[] then
    raise exception 'FAIL: forfeit counts %', (select array_agg(forfeit_count order by name) from public.teams where id in (v_a, v_b, v_c));
  end if;
  if (select count(*) from public.match_results_v where match_id = m5 and not won and maps_won = 0 and maps_lost = 3) <> 2 then
    raise exception 'FAIL: a double forfeit is not a 0-3 loss for both teams';
  end if;
  if not exists (select 1 from public.audit_log where row_id = m5::text and actor_role = 'system' and new_data ->> 'reason' like '%both teams forfeit%') then
    raise exception 'FAIL: no audit line for the double forfeit';
  end if;
  v_checks := v_checks + 6;

  -- 6b. Playoffs: no agreed time and nobody proposed -> the higher seed (home) advances, no double forfeit.
  insert into public.matches (season_id, week, stage, playoff_round, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 9, 'playoff', 1, v_c, v_a, now() - interval '1 minute', now() - interval '1 minute', true, now() - interval '1 minute')
  returning id into m3;
  perform public.enforce_match_deadlines();
  select * into v_row from public.matches where id = m3;
  if v_row.double_forfeit or v_row.forfeit_team_id <> v_a or v_row.winner_team_id <> v_c then
    raise exception 'FAIL: a playoff match with no time should send the higher seed through';
  end if;
  v_checks := v_checks + 1;

  -- 7. An admin clears the double forfeit: both counts go back down.
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_clear_result(m5);
  reset role;
  if (select array_agg(forfeit_count order by name) from public.teams where id in (v_b, v_c)) <> array[0, 1]::smallint[] then
    raise exception 'FAIL: clearing a double forfeit left counts %', (select array_agg(forfeit_count order by name) from public.teams where id in (v_b, v_c));
  end if;
  if (select double_forfeit from public.matches where id = m5) then raise exception 'FAIL: double flag kept'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
