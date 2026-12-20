-- Availability poll tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 12));
  v_season uuid; v_a uuid; v_b uuid; v_c uuid; v_m uuid; v_other uuid;
  v_play timestamptz;
  t1 timestamptz; t2 timestamptz;
  s jsonb;
  x uuid;
  v_checks int := 0;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'av' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', platform = 'xbox', activision_id = 'av' || left(id::text, 6) || '#1234567' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[12], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Poll ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', availability_poll_enabled = true, roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Poll A ' || left(u[1]::text, 6), 'PQA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Poll B ' || left(u[1]::text, 6), 'PQB', u[6], 'approved') returning id into v_b;
  insert into public.team_members (team_id, season_id, user_id, role)
  values (v_a, v_season, u[2], 'starter'), (v_a, v_season, u[3], 'starter'), (v_a, v_season, u[4], 'starter'), (v_a, v_season, u[5], 'manager'),
         (v_b, v_season, u[7], 'starter'), (v_b, v_season, u[8], 'starter'), (v_b, v_season, u[9], 'starter'), (v_b, v_season, u[10], 'sub');

  -- Next week's match whose channel is already open, so the poll doesn't depend on today's weekday.
  v_play := (date_trunc('week', now() at time zone 'America/New_York') + interval '13 days 19 hours') at time zone 'America/New_York';
  insert into public.matches (season_id, week, home_team_id, away_team_id, scheduled_at, default_at, play_by, time_tbd, status)
  values (v_season, 1, v_a, v_b, v_play, v_play, v_play, true, 'scheduled') returning id into v_m;

  -- 1. Not open before its week, unless the channel exists.
  if public.availability_open(v_m) then raise exception 'FAIL: open a week early'; end if;
  update public.matches set discord_match_channel_id = 'x' where id = v_m;
  if not public.availability_open(v_m) then raise exception 'FAIL: not open with a channel'; end if;
  v_checks := v_checks + 1;

  -- 2. Offered times: noon to 11 PM for six days, noon to 7 PM on the deadline day.
  if (select count(*) from public.availability_slots(v_m)) <> 6 * 12 + 8 or (select max(at) from public.availability_slots(v_m)) <> v_play then
    raise exception 'FAIL: slots %', (select count(*) from public.availability_slots(v_m));
  end if;
  v_checks := v_checks + 1;

  -- 3. Three and four players: counted, but no time is good enough yet. Times that aren't offered are dropped.
  t1 := v_play - interval '2 days'; t2 := v_play - interval '1 day';
  foreach x in array u[1:3] || u[6:9] loop
    perform public.save_availability_as(x, v_m, array[t1, t2, t1 + interval '7 minutes']);
  end loop;
  s := public.availability_state(v_m);
  if s -> 'best' <> '[]' or s -> 'answered' <> '{"home":3,"away":4}' or s -> 'players' <> '{"home":4,"away":5}'
     or (select (e ->> 'home') || (e ->> 'away') from jsonb_array_elements(s -> 'slots') e where (e ->> 'at')::timestamptz = t1) <> '34'
     or (select cardinality(slots) from public.match_availability where match_id = v_m and user_id = u[1]) <> 2 then
    raise exception 'FAIL: counts %', s - 'slots';
  end if;
  v_checks := v_checks + 1;

  -- 4. With a fourth player both work; the one more people can make is first.
  perform public.save_availability_as(u[4], v_m, array[t1, t2]);
  perform public.save_availability_as(u[10], v_m, array[t2]);
  s := public.availability_state(v_m);
  if (s -> 'best' ->> 0)::timestamptz <> t2 or (s -> 'best' ->> 1)::timestamptz <> t1 or jsonb_array_length(s -> 'best') <> 2 then
    raise exception 'FAIL: best %', s -> 'best';
  end if;
  v_checks := v_checks + 1;

  -- 5. A time next to another match of one of the teams is never suggested.
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Poll C ' || left(u[1]::text, 6), 'PQC', u[11], 'approved') returning id into v_c;
  insert into public.matches (season_id, week, home_team_id, away_team_id, scheduled_at, default_at, status)
  values (v_season, 1, v_a, v_c, t2, t2, 'scheduled') returning id into v_other;
  if public.availability_state(v_m) -> 'best' <> jsonb_build_array(t1) then raise exception 'FAIL: suggested a clash'; end if;
  delete from public.matches where id = v_other;
  v_checks := v_checks + 1;

  -- 6. One day at a time: the other days stay; an empty answer still counts as an answer.
  perform public.save_availability_as(u[4], v_m, '{}', (t1 at time zone 'America/New_York')::date);
  if (select slots from public.match_availability where match_id = v_m and user_id = u[4]) <> array[t2] then raise exception 'FAIL: day'; end if;
  perform public.save_availability_as(u[4], v_m, '{}');
  if public.availability_state(v_m) -> 'answered' ->> 'home' <> '4' then raise exception 'FAIL: empty answer'; end if;
  v_checks := v_checks + 1;

  -- 7. Managers and outsiders can't answer.
  foreach x in array array[u[5], u[11], u[12]] loop
    begin perform public.save_availability_as(x, v_m, array[t1]); raise exception 'FAIL: outsider answered'; exception when sqlstate '42501' then null; end;
  end loop;
  v_checks := v_checks + 1;

  -- 8. A player who leaves no longer counts.
  perform public.save_availability_as(u[4], v_m, array[t2]);
  update public.team_members set left_at = now() where team_id = v_b and user_id = u[10];
  s := public.availability_state(v_m);
  if s -> 'players' ->> 'away' <> '4' or (select e ->> 'away' from jsonb_array_elements(s -> 'slots') e where (e ->> 'at')::timestamptz = t2) <> '4' then
    raise exception 'FAIL: left player counted';
  end if;
  v_checks := v_checks + 1;

  -- 9. Answers never count as a proposal (rule 6.6).
  if exists (select 1 from public.match_time_proposals where match_id = v_m) then raise exception 'FAIL: proposal'; end if;
  v_checks := v_checks + 1;

  -- 10. The teams and staff can read it, nobody else; no direct writes.
  set local role authenticated;
  foreach x in array array[u[5], u[7], u[12]] loop
    perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
    if public.match_availability_poll(v_m) is null or not exists (select 1 from public.match_availability where match_id = v_m) then raise exception 'FAIL: cannot read'; end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  if exists (select 1 from public.match_availability where match_id = v_m) then raise exception 'FAIL: outsider reads rows'; end if;
  begin perform public.match_availability_poll(v_m); raise exception 'FAIL: outsider reads'; exception when sqlstate '42501' then null; end;
  begin insert into public.match_availability (match_id, user_id) values (v_m, u[11]); raise exception 'FAIL: direct write'; exception when sqlstate '42501' then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  perform public.save_availability(v_m, array[t1]);
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_checks := v_checks + 1;

  -- 11. A suggested time is a normal proposal; once accepted, the poll closes.
  perform public.match_propose_time_as(u[1], v_m, t2);
  perform public.match_respond_time_as(u[6], (select id from public.match_time_proposals where match_id = v_m and status = 'pending'), true);
  if public.availability_open(v_m) then raise exception 'FAIL: open after a time was agreed'; end if;
  begin perform public.save_availability_as(u[1], v_m, array[t1]); raise exception 'FAIL: saved when closed'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  v_checks := v_checks + 1;

  -- 12. Off for the season: no poll.
  update public.matches set time_tbd = true, scheduled_at = v_play where id = v_m;
  if not public.availability_open(v_m) then raise exception 'FAIL: should be open again'; end if;
  update public.seasons set availability_poll_enabled = false where id = v_season;
  if public.availability_open(v_m) then raise exception 'FAIL: open while off'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end $test$;
