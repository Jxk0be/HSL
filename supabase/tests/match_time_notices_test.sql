-- Match time notices (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Proposed → the other team's captains; a counter-proposal doesn't also say "declined"; accepted →
-- both rosters "Match time set" (once); a plain decline → the proposing captains; staff-set times.
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); x uuid; i int := 0;
  v_checks int := 0; v_season uuid; v_home uuid; v_away uuid; v_m uuid; v_m2 uuid; p1 uuid; p2 uuid; p3 uuid;
  v_home_tag text := 'Q' || upper(left(md5(random()::text), 4));
  v_away_tag text := 'Y' || upper(left(md5(random()::text), 4));
begin
  foreach x in array array[a, b, c] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '81' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'mt' || left(x::text, 6)), now(), now());
  end loop;
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Time notices ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set roster_lock_at = now() + interval '30 days' where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Mt Home ' || v_home_tag, v_home_tag, a, 'approved') returning id into v_home;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Mt Away ' || v_away_tag, v_away_tag, c, 'approved') returning id into v_away;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, season_id, user_id, role) values (v_home, v_season, b, 'starter');
  perform set_config('hal.internal', '', true);
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, v_home, v_away, now() + interval '5 hours', now() + interval '5 hours', true, now() + interval '5 hours')
  returning id into v_m;

  -- 1. a proposes: c (the other captain) is told; b (a teammate, not captain) isn't.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  p1 := public.match_propose_time(v_m, date_trunc('minute', now()) + interval '2 hours');
  reset role;
  if not exists (select 1 from public.notifications where user_id = c and kind = 'match_time_proposed' and ref_key = 'mprop:' || p1
                  and title = v_home_tag || ' proposed a time: ' || v_home_tag || ' vs ' || v_away_tag)
     or exists (select 1 from public.notifications where user_id in (a, b) and kind like 'match_time%') then
    raise exception 'FAIL: proposed';
  end if;
  v_checks := v_checks + 1;

  -- 2. c counter-proposes: a hears "proposed", not also "declined"; c's notice is done (read).
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated')::text, true);
  set local role authenticated;
  p2 := public.match_propose_time(v_m, date_trunc('minute', now()) + interval '150 minutes');
  reset role;
  if not exists (select 1 from public.notifications where user_id = a and ref_key = 'mprop:' || p2)
     or exists (select 1 from public.notifications where kind = 'match_time_declined' and user_id = a)
     or exists (select 1 from public.notifications where user_id = c and ref_key = 'mprop:' || p1 and read_at is null) then
    raise exception 'FAIL: counter-proposal';
  end if;
  v_checks := v_checks + 1;

  -- 3. a accepts: both rosters get "Match time set" once.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.match_respond_time(p2, true);
  reset role;
  if (select count(*) from public.notifications where kind = 'match_time_set' and link = '/matches/' || v_m) <> 3
     or not exists (select 1 from public.notifications where user_id = b and kind = 'match_time_set'
                     and body = v_home_tag || ' accepted the time.' and event_at = date_trunc('minute', now()) + interval '150 minutes') then
    raise exception 'FAIL: accepted';
  end if;
  v_checks := v_checks + 1;

  -- 4. A plain decline tells the proposing captains.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 2, v_home, v_away, now() + interval '6 hours', now() + interval '6 hours', true, now() + interval '6 hours')
  returning id into v_m2;
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated')::text, true);
  set local role authenticated;
  p3 := public.match_propose_time(v_m2, date_trunc('minute', now()) + interval '5 hours');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.match_respond_time(p3, false);
  reset role;
  if not exists (select 1 from public.notifications where user_id = c and kind = 'match_time_declined' and ref_key = 'mprop:' || p3 || ':declined') then
    raise exception 'FAIL: declined';
  end if;
  v_checks := v_checks + 1;

  -- 5. A time League Staff set (outbox from the desk) is announced by the job, once.
  perform set_config('request.jwt.claims', '', true);
  update public.matches set scheduled_at = date_trunc('minute', now()) + interval '4 hours', time_tbd = false where id = v_m2;
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', v_m2, 'action', 'time_set', 'at', date_trunc('minute', now()) + interval '4 hours', 'reason', 'test'));
  perform public.notifications_tick();
  perform public.notifications_tick();
  if (select count(*) from public.notifications where kind = 'match_time_set' and link = '/matches/' || v_m2 and body = 'League Staff set the time.') <> 3 then
    raise exception 'FAIL: staff time';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
