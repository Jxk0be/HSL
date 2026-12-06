-- Not-counted matches (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- admin_set_match_counted: players refused, reason required, a not-counted match leaves
-- match_results_v (standings) and stat_lines (player stats), one audit row with a readable line,
-- and counting it again puts it back.
do $test$
declare
  -- u1 Staff (no team), u2 captain A, u3 captain B
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_season uuid;
  v_a uuid; v_b uuid;
  m_done uuid;
  v_n int;
  v_line text;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'mc' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'mc' || left(id::text, 6) || '#1234567', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[1], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('MC ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular' where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'MC A ' || left(gen_random_uuid()::text, 4), 'MCA', u[2], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'MC B ' || left(gen_random_uuid()::text, 4), 'MCB', u[3], 'approved') returning id into v_b;
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id, confirmed_at)
  values (v_season, 1, 'regular', v_a, v_b, now() - interval '2 days', now() - interval '2 days', 'confirmed', 2, 0, v_a, now())
  returning id into m_done;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id)
  select m_done, n, mm.mode_id, mm.map_id, 250, 100, v_a
    from (select mode_id, map_id from public.map_modes limit 1) mm cross join generate_series(1, 2) n;
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  values (m_done, 1, v_a, '9' || floor(random() * 1e15)::bigint::text, u[2], 20, 10);

  -- 1. New matches count by default and show in standings and stats.
  select count(*) into v_n from public.match_results_v where match_id = m_done;
  if v_n <> 2 then raise exception 'FAIL 1: expected 2 result rows, got %', v_n; end if;
  select count(*) into v_n from public.stat_lines() where match_id = m_done;
  if v_n <> 1 then raise exception 'FAIL 1: expected 1 stat line, got %', v_n; end if;
  v_checks := v_checks + 1;

  -- 2. A captain can't change it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_match_counted(m_done, false, 'Opponent left');
    raise exception 'FAIL 2: captain changed counted';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 3. Staff need a reason.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_match_counted(m_done, false, '  ');
    raise exception 'FAIL 3: no reason accepted';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  v_checks := v_checks + 1;

  -- 4. Not counted: out of standings and stats, still a confirmed match.
  perform public.admin_set_match_counted(m_done, false, 'Opponent left the league');
  reset role;
  select count(*) into v_n from public.match_results_v where match_id = m_done;
  if v_n <> 0 then raise exception 'FAIL 4: still in match_results_v'; end if;
  select count(*) into v_n from public.stat_lines() where match_id = m_done;
  if v_n <> 0 then raise exception 'FAIL 4: still in stat_lines'; end if;
  if (select status from public.matches where id = m_done) <> 'confirmed' then raise exception 'FAIL 4: status changed'; end if;
  v_checks := v_checks + 1;

  -- 5. One audit row (no generic update row) with a readable line.
  select count(*) into v_n from public.audit_log where table_name = 'matches' and row_id = m_done::text and action = 'update';
  if v_n <> 0 then raise exception 'FAIL 5: generic update row written'; end if;
  select public.audit_summary(a.actor_role, 'mc', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.row_id = m_done::text and a.action = 'match_uncounted';
  if v_line is null or v_line not like 'Staff mc stopped counting % in standings and stats (Opponent left the league)' then
    raise exception 'FAIL 5: audit line %', v_line;
  end if;
  v_checks := v_checks + 1;

  -- 6. Counting it again puts it back.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_set_match_counted(m_done, true, 'Mistake');
  reset role;
  select count(*) into v_n from public.match_results_v where match_id = m_done;
  if v_n <> 2 then raise exception 'FAIL 6: not back in match_results_v'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
