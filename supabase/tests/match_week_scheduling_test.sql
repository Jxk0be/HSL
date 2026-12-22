-- Season 2 match week, scheduling (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Best of 5, 5 hours' notice, 2 hours between matches in both divisions, the Wednesday deadline,
-- times set by Staff (warnings, confirming them, the lock) and more time to agree.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  -- u1–u4 captain teams A–D, u5 is an Admin on no team
  v_season uuid; v_d1 uuid; v_d2 uuid;
  t uuid[] := '{}';
  m1 uuid; m2 uuid; m3 uuid; m4 uuid;  -- A v B, C v D, A v C (all week 3), B v D (week 4)
  p1 uuid; p2 uuid;
  v_checks int := 0;
  v_n int; v_past int;
  v_by timestamptz; v_mon timestamptz; v_fri timestamptz;
  v_row public.matches;
  x uuid;
  i int;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'mw' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'mw' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[5], 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('MW ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons
     set status = 'signups', roster_lock_at = null, regular_best_of = 5, play_by_time = '19:00',
         starts_on = date_trunc('week', now() at time zone 'America/New_York')::date
   where id = v_season;
  delete from public.divisions where season_id = v_season and not exists (select 1 from public.teams where division_id = divisions.id);
  insert into public.divisions (season_id, name, tier) values (v_season, 'MW one ' || left(gen_random_uuid()::text, 4), 8) returning id into v_d1;
  insert into public.divisions (season_id, name, tier) values (v_season, 'MW two ' || left(gen_random_uuid()::text, 4), 9) returning id into v_d2;
  for i in 1..4 loop
    insert into public.teams (season_id, name, tag, captain_id, status, division_id, requested_division_id)
    values (v_season, 'MW ' || i || ' ' || left(gen_random_uuid()::text, 4), 'MW' || i, u[i], 'approved',
            case when i <= 2 then v_d1 else v_d2 end, case when i <= 2 then v_d1 else v_d2 end)
    returning id into x;
    t := t || x;
  end loop;
  v_by := public.league_play_by(v_season, 3);
  v_mon := public.league_week_start(v_season, 3);
  v_fri := (((v_mon at time zone 'America/New_York')::date + 4) + time '20:00') at time zone 'America/New_York';

  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.create_matches(v_season, jsonb_build_array(
    jsonb_build_object('division_id', v_d1, 'week', 3, 'home_team_id', t[1], 'away_team_id', t[2], 'play_by', v_by),
    jsonb_build_object('division_id', v_d2, 'week', 3, 'home_team_id', t[3], 'away_team_id', t[4], 'play_by', v_by),
    jsonb_build_object('division_id', null, 'week', 3, 'home_team_id', t[1], 'away_team_id', t[3], 'play_by', v_by),
    jsonb_build_object('division_id', null, 'week', 4, 'home_team_id', t[2], 'away_team_id', t[4], 'play_by', public.league_play_by(v_season, 4))));
  reset role;
  select id into m1 from public.matches where home_team_id = t[1] and away_team_id = t[2];
  select id into m2 from public.matches where home_team_id = t[3] and away_team_id = t[4];
  select id into m3 from public.matches where home_team_id = t[1] and away_team_id = t[3];
  select id into m4 from public.matches where home_team_id = t[2] and away_team_id = t[4];

  -- 1. Best of 5 in CDL order; the teams have until Wednesday 5 PM Eastern of that week.
  select * into v_row from public.matches where id = m1;
  if v_row.best_of <> 5 or public.match_mode_slots(m1) <> array[1, 3, 2, 1, 3]::smallint[] then
    raise exception 'FAIL: best of % with slots %', v_row.best_of, public.match_mode_slots(m1);
  end if;
  if to_char(v_row.schedule_by at time zone 'America/New_York', 'Dy HH24:MI') <> 'Wed 17:00'
     or v_row.schedule_by < v_mon or v_row.schedule_by > v_by then
    raise exception 'FAIL: schedule_by is %', v_row.schedule_by;
  end if;
  v_checks := v_checks + 2;

  -- 2. At least 5 hours away, inside the week, by Sunday's last start.
  if public.match_time_problem(m1, now() + interval '4 hours 59 minutes') not like '%at least 5 hours%' then
    raise exception 'FAIL: notice: %', public.match_time_problem(m1, now() + interval '4 hours 59 minutes');
  end if;
  if public.match_time_problem(m1, v_mon - interval '1 hour') not like '%Pick a time from%' then
    raise exception 'FAIL: before the week: %', public.match_time_problem(m1, v_mon - interval '1 hour');
  end if;
  if public.match_time_problem(m1, v_by + interval '1 minute') not like '%has to start by%' then
    raise exception 'FAIL: after Sunday: %', public.match_time_problem(m1, v_by + interval '1 minute');
  end if;
  if public.match_time_problem(m1, v_by) is not null or public.match_time_problem(m1, v_mon) is not null then
    raise exception 'FAIL: the ends of the week were refused';
  end if;
  v_checks := v_checks + 4;

  -- 3. First accepted time gets the slot: other divisions' waiting proposals inside 2 hours close,
  --    one exactly 2 hours away stays, and the slot is refused from then on.
  p1 := public.match_propose_time_as(u[3], m2, v_fri + interval '90 minutes');
  p2 := public.match_propose_time_as(u[1], m3, v_fri + interval '2 hours');
  perform public.match_respond_time_as(u[2], public.match_propose_time_as(u[1], m1, v_fri), true);
  if (select time_tbd or time_set_by_staff or scheduled_at <> v_fri from public.matches where id = m1) then
    raise exception 'FAIL: the agreed time was not set, or was marked as set by Staff';
  end if;
  if (select status || '/' || coalesce(closed_reason, '') from public.match_time_proposals where id = p1) <> 'expired/time_conflict' then
    raise exception 'FAIL: the other division''s clashing proposal is still open';
  end if;
  if (select status from public.match_time_proposals where id = p2) <> 'pending' then
    raise exception 'FAIL: a proposal exactly 2 hours away was closed';
  end if;
  begin
    perform public.match_propose_time_as(u[4], m2, v_fri - interval '119 minutes');
    raise exception 'FAIL: overlapped the other division';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%too close to MW1 vs MW2%' then raise exception 'FAIL: overlap: %', sqlerrm; end if;
  end;
  if public.match_time_problem(m2, v_fri - interval '2 hours') is not null then
    raise exception 'FAIL: 2 hours apart was refused';
  end if;
  v_checks := v_checks + 5;

  -- 4. Before Wednesday the teams can still move it; a canceled or forfeited match gives its slot back.
  if public.match_time_problem(m1, v_fri + interval '5 hours') is not null then
    raise exception 'FAIL: could not move an agreed time: %', public.match_time_problem(m1, v_fri + interval '5 hours');
  end if;
  update public.matches set status = 'forfeit', forfeit_team_id = t[1], winner_team_id = t[2] where id = m1;
  if public.match_time_problem(m2, v_fri) is not null then raise exception 'FAIL: a forfeited match kept its slot'; end if;
  update public.matches set status = 'scheduled', forfeit_team_id = null, winner_team_id = null where id = m1;
  v_checks := v_checks + 2;

  -- 5. A waiting proposal closes once it's under 5 hours away.
  update public.match_time_proposals set proposed_at = now() + interval '4 hours' where id = p2;
  begin
    perform public.match_respond_time_as(u[3], p2, true);
    raise exception 'FAIL: accepted a time 4 hours away';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%at least 5 hours%' then raise exception 'FAIL: late accept: %', sqlerrm; end if;
  end;
  perform public.enforce_match_deadlines();
  if (select status || '/' || coalesce(closed_reason, '') from public.match_time_proposals where id = p2) <> 'expired/' then
    raise exception 'FAIL: a proposal 4 hours away stayed open';
  end if;
  v_checks := v_checks + 2;

  -- 6. At the deadline waiting proposals close, and only Staff set or move a time.
  set local role authenticated;
  v_past := (public.admin_overview() ->> 'past_deadline')::int;
  reset role;
  p1 := public.match_propose_time_as(u[3], m2, v_fri + interval '4 hours');
  update public.matches set schedule_by = now() - interval '1 minute' where id in (m1, m2);
  begin
    perform public.match_respond_time_as(u[4], p1, true);
    raise exception 'FAIL: accepted a time after the deadline';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%Only Staff can set or move it%' then raise exception 'FAIL: after the deadline: %', sqlerrm; end if;
  end;
  perform public.enforce_match_deadlines();
  if (select status || '/' || closed_reason from public.match_time_proposals where id = p1) <> 'expired/deadline' then
    raise exception 'FAIL: the proposal was not closed at the deadline';
  end if;
  if public.match_time_problem(m1, v_fri + interval '5 hours') not like '%Only Staff%' then
    raise exception 'FAIL: an agreed time could be moved after the deadline';
  end if;
  set local role authenticated;
  v_n := (public.admin_overview() ->> 'past_deadline')::int;
  reset role;
  if v_n <> v_past + 1 then raise exception 'FAIL: overview counts % past the deadline, was %', v_n, v_past; end if;
  if exists (select 1 from public.scheduling_desk(v_season) where match_id = m2 and predicted_outcome is not null) then
    raise exception 'FAIL: the desk still predicts a forfeit';
  end if;
  v_checks := v_checks + 5;

  -- 7. Staff: an overlap needs confirming and is in the audit log; the time is then theirs.
  set local role authenticated;
  begin
    perform public.admin_set_match_time(m2, v_fri + interval '1 hour', 'No time agreed');
    raise exception 'FAIL: set an overlapping time without confirming';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%Less than 2 hours from MW1 vs MW2%Confirm%' then raise exception 'FAIL: warning: %', sqlerrm; end if;
  end;
  perform public.admin_set_match_time(m2, v_fri + interval '1 hour', 'No time agreed', true);
  reset role;
  select * into v_row from public.matches where id = m2;
  if v_row.time_tbd or not v_row.time_set_by_staff or v_row.scheduled_at <> v_fri + interval '1 hour' then
    raise exception 'FAIL: the Staff time was not set';
  end if;
  if not exists (select 1 from public.audit_log_public where action = 'time_set' and row_id = m2::text and summary like '%confirming a warning: Less than 2 hours%') then
    raise exception 'FAIL: the audit log does not mention the warning';
  end if;
  update public.matches set schedule_by = v_mon + interval '2 days' where id = m2;
  if public.match_time_problem(m2, v_fri + interval '5 hours') not like 'Staff set%' then
    raise exception 'FAIL: the teams could move a Staff time';
  end if;
  begin
    insert into public.reschedule_requests (match_id, requested_by_team_id, requested_by, proposed_at) values (m2, t[3], u[3], v_fri + interval '5 hours');
    raise exception 'FAIL: reschedule request on a Staff time';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'Only Staff can change%' then raise exception 'FAIL: reschedule: %', sqlerrm; end if;
  end;
  v_checks := v_checks + 5;

  -- 8. One team never gets two matches within 2 hours, confirmed or not.
  set local role authenticated;
  begin
    perform public.admin_set_match_time(m3, v_fri + interval '30 minutes', 'x', true);
    raise exception 'FAIL: double-booked a team';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'One of these teams already plays%' then raise exception 'FAIL: double booking: %', sqlerrm; end if;
  end;
  -- After the week's last start: a warning, not a wall.
  perform public.admin_set_match_time(m3, v_by + interval '1 day', 'Moved a day', true);
  reset role;
  v_checks := v_checks + 2;

  -- 9. More time to agree: only the "agree by" deadline moves, and it leaves room for 5 hours' notice.
  update public.matches set schedule_by = now() - interval '1 minute' where id = m4;
  insert into public.bot_events (match_id, kind) values (m4, 'needs_time_admin');
  set local role authenticated;
  begin
    perform public.admin_extend_deadline(m4, public.league_play_by(v_season, 4) - interval '4 hours', 'x');
    raise exception 'FAIL: a deadline with no room to play';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%5 hours'' notice%' then raise exception 'FAIL: late deadline: %', sqlerrm; end if;
  end;
  perform public.admin_extend_deadline(m4, public.league_play_by(v_season, 4) - interval '1 day', 'Power cut');
  reset role;
  select * into v_row from public.matches where id = m4;
  if v_row.play_by <> public.league_play_by(v_season, 4) or v_row.schedule_by <> v_row.play_by - interval '1 day' or not v_row.time_tbd then
    raise exception 'FAIL: extending moved the wrong deadline';
  end if;
  if exists (select 1 from public.bot_events where match_id = m4 and kind = 'needs_time_admin') then
    raise exception 'FAIL: Staff would not be told again';
  end if;
  if public.match_time_problem(m4, public.league_week_start(v_season, 4) + interval '44 hours') is not null then
    raise exception 'FAIL: the teams can''t use the extra time';
  end if;
  v_checks := v_checks + 4;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
