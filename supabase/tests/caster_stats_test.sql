-- Caster stats tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- u1 captain A, u2 captain B, u3 caster, u4 second caster, u5 Staff on team A, u6 Staff, u7 player
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  d text[];
  v_guest text := '9' || lpad((floor(random() * 1e15))::bigint::text, 17, '0');
  v_guest_user uuid := gen_random_uuid();
  v_season uuid;
  v_a uuid; v_b uuid;
  v_m uuid; v_future uuid; v_tbd uuid; v_mode uuid; v_map uuid;
  v_sheet jsonb;
  v_res jsonb;
  v_outbox bigint;
  v_n int;
  x uuid;
  i int := 0;
  v_checks int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    d := d || ('8' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i);
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', d[i], 'full_name', 'cs' || left(x::text, 6)), now(), now());
  end loop;
  insert into public.staff_roles (user_id, role) values (u[3], 'caster'), (u[4], 'caster'), (u[5], 'admin'), (u[6], 'admin');
  -- Someone in the Discord server who never signed in.
  perform public.server_members_upsert(jsonb_build_array(jsonb_build_object('id', v_guest, 'username', 'guest', 'display_name', 'Guest Player')));

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Stats ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Alpha ' || left(gen_random_uuid()::text, 4), 'CSA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Bravo ' || left(gen_random_uuid()::text, 4), 'CSB', u[2], 'approved') returning id into v_b;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, season_id, user_id, role) values (v_a, v_season, u[5], 'sub');
  perform set_config('hal.internal', '', true);
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_a, v_b, now() - interval '2 hours', now() - interval '2 hours') returning id into v_m;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, v_a, v_b, now() + interval '1 day', now() + interval '1 day') returning id into v_future;
  update public.matches set broadcast_by = u[3] where id = v_m;
  select coalesce(max(id), 0) into v_outbox from public.notifications_outbox;

  v_sheet := jsonb_build_object('notes', 'Clean series', 'maps', jsonb_build_array(
    jsonb_build_object('number', 1, 'players', jsonb_build_array(
      jsonb_build_object('key', d[1], 'side', 'home', 'kills', 30, 'deaths', 20),
      jsonb_build_object('key', v_guest, 'side', 'home', 'kills', 22, 'deaths', 25),
      jsonb_build_object('key', d[2], 'side', 'away', 'kills', 18, 'deaths', 31))),
    jsonb_build_object('number', 2, 'players', jsonb_build_array(
      jsonb_build_object('key', d[1], 'side', 'home', 'kills', 9, 'deaths', 4),
      jsonb_build_object('key', d[2], 'side', 'away', 'kills', 5, 'deaths', 9)))));

  -- Visitors can't read the tables or the editor functions.
  set local role anon;
  begin
    perform 1 from public.caster_map_stats limit 1;
    raise exception 'FAIL: anon reads caster_map_stats';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.server_members limit 1;
    raise exception 'FAIL: anon reads server_members';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.stat_player_options(v_m, null);
    raise exception 'FAIL: anon lists stat players';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 3;

  set local role authenticated;
  -- A player can't enter stats.
  perform set_config('request.jwt.claims', json_build_object('sub', u[7], 'role', 'authenticated')::text, true);
  begin
    perform public.caster_save_stats(v_m, v_sheet);
    raise exception 'FAIL: player entered stats';
  exception when insufficient_privilege then null;
  end;
  -- Staff on one of the teams is recused.
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  begin
    perform public.caster_save_stats(v_m, v_sheet);
    raise exception 'FAIL: recused Staff entered stats';
  exception when insufficient_privilege then null;
  end;
  -- A caster can't enter stats for a match another caster claimed.
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  begin
    perform public.caster_save_stats(v_m, v_sheet);
    raise exception 'FAIL: second caster entered stats on a claimed match';
  exception when insufficient_privilege then null;
  end;
  v_checks := v_checks + 3;

  -- The claiming caster saves; fewer than 4 per side is a warning, not a refusal.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  v_res := public.caster_save_stats(v_m, v_sheet);
  if (v_res ->> 'lines')::int <> 5 or jsonb_array_length(v_res -> 'warnings') <> 2 then
    raise exception 'FAIL: first save returned %', v_res;
  end if;
  -- Saving the same sheet again replaces it (idempotent).
  v_res := public.caster_save_stats(v_m, v_sheet);
  reset role;
  select count(*) into v_n from public.caster_map_stats where match_id = v_m;
  if v_n <> 5 or (select count(*) from public.caster_stat_sheets where match_id = v_m) <> 1 then
    raise exception 'FAIL: replace is not idempotent (% lines)', v_n;
  end if;
  if not exists (select 1 from public.audit_log where action = 'stats_saved' and row_id = v_m::text and actor_id = u[3]) then
    raise exception 'FAIL: no audit row for the save';
  end if;
  if exists (select 1 from public.audit_log where table_name = 'caster_map_stats' and new_data ->> 'match_id' = v_m::text) then
    raise exception 'FAIL: per-line audit rows written';
  end if;
  v_checks := v_checks + 3;

  -- Validation.
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,number}', '4'));
    raise exception 'FAIL: map 4 accepted in a best-of-3';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,1,number}', '1'));
    raise exception 'FAIL: duplicate map accepted';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,2,key}', to_jsonb(d[1])));
    raise exception 'FAIL: player on both sides accepted';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,0,kills}', '301'));
    raise exception 'FAIL: 301 kills accepted';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,0,kills}', '"ten"'));
    raise exception 'FAIL: text kills accepted';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,0,key}', '"123456789"'));
    raise exception 'FAIL: unknown player accepted';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,1,players}', jsonb_build_array(jsonb_build_object('key', d[1], 'side', 'home', 'kills', 1, 'deaths', 1))));
    raise exception 'FAIL: map with no away players accepted';
  exception when sqlstate 'P0001' then null;
  end;
  begin
    perform public.caster_save_stats(v_future, v_sheet);
    raise exception 'FAIL: stats accepted before the match started';
  exception when sqlstate 'P0001' then null;
  end;
  v_checks := v_checks + 8;

  -- The editor lists both rosters first and finds server members by name; stats stay hidden
  -- from the public until the result is confirmed.
  if (select array_agg(team_id order by 1) from (select team_id from public.stat_player_options(v_m, null) limit 3) t) is null
     or exists (select 1 from public.stat_player_options(v_m, null) where team_id is null) then
    raise exception 'FAIL: rosters not listed first';
  end if;
  -- An approved emergency sub for this match is listed with the team they play for.
  reset role;
  set local session_replication_role = replica;
  insert into public.roster_requests (team_id, user_id, type, match_id, status, requested_by)
  values (v_b, u[7], 'emergency_sub', v_m, 'approved', u[2]);
  set local session_replication_role = origin;
  set local role authenticated;
  if not exists (select 1 from public.stat_player_options(v_m, null) where user_id = u[7] and team_id = v_b and is_esub) then
    raise exception 'FAIL: emergency sub not listed';
  end if;
  if exists (select 1 from public.stat_player_options(v_future, null) where user_id = u[7]) then
    raise exception 'FAIL: emergency sub listed for another match';
  end if;
  v_checks := v_checks + 2;
  if not exists (select 1 from public.stat_player_options(v_m, 'Guest Pl') where player_key = v_guest and not registered and team_id is null) then
    raise exception 'FAIL: server member not found by search';
  end if;
  if exists (select 1 from public.match_caster_stats(v_m)) then
    raise exception 'FAIL: stats public before confirmation';
  end if;
  v_checks := v_checks + 3;

  -- Staff (not on either team) can edit any match, including one a caster claimed.
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  v_res := public.caster_save_stats(v_m, v_sheet);
  if (public.caster_sheet(v_m) ->> 'can_edit')::boolean is not true then
    raise exception 'FAIL: Staff cannot edit';
  end if;
  v_checks := v_checks + 1;
  reset role;

  -- Confirmed: public names (no Discord ids) and the #results post is refreshed on save.
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = v_a, confirmed_at = now() where id = v_m;
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  perform public.caster_save_stats(v_m, v_sheet);
  set local role anon;
  if (select count(*) from public.match_caster_stats(v_m)) <> 5
     or not exists (select 1 from public.match_caster_stats(v_m) where player_name = 'Guest Player' and user_id is null) then
    raise exception 'FAIL: confirmed stats not public';
  end if;
  reset role;
  if not exists (select 1 from public.notifications_outbox where id > v_outbox and type = 'match_result' and payload ->> 'match_id' = v_m::text) then
    raise exception 'FAIL: no match_result queued after saving a confirmed match';
  end if;
  v_checks := v_checks + 2;

  -- The unregistered player signs in: their stat lines and member row attach to the profile.
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (v_guest_user, 'authenticated', 'authenticated', v_guest_user || '@test.hal', jsonb_build_object('provider_id', v_guest, 'full_name', 'guest'), now(), now());
  if exists (select 1 from public.caster_map_stats where discord_id = v_guest and user_id is distinct from v_guest_user)
     or not exists (select 1 from public.caster_map_stats where discord_id = v_guest)
     or (select user_id from public.server_members where discord_id = v_guest) is distinct from v_guest_user then
    raise exception 'FAIL: unregistered player not linked on sign-up';
  end if;
  v_checks := v_checks + 1;

  -- Recusal also holds for the bot's check.
  if public.can_enter_stats_for(u[5], v_m) or not public.can_enter_stats_for(u[6], v_m) or public.can_enter_stats_for(u[4], v_m) then
    raise exception 'FAIL: can_enter_stats_for wrong';
  end if;
  v_checks := v_checks + 1;

  -- Stats right after a score (Dec 8, 2026): a team-scheduled match the teams never agreed a time
  -- for is locked for stats until Staff enter the score; the override records it as played now.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, play_by, time_tbd)
  values (v_season, 3, v_a, v_b, now() + interval '3 days', now() + interval '3 days', now() + interval '3 days', true) returning id into v_tbd;
  update public.game_modes set series_slot = null;
  insert into public.game_modes (name) values ('HP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('Map ' || gen_random_uuid()) returning id into v_map;
  insert into public.map_modes (map_id, mode_id) values (v_map, v_mode);
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  begin
    perform public.caster_save_stats(v_tbd, v_sheet);
    raise exception 'FAIL: stats saved on a TBD match with no score';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Stats can be entered once%' then raise; end if;
  end;
  perform public.admin_set_result(v_tbd, jsonb_build_array(
    jsonb_build_object('mode_id', v_mode, 'map_id', v_map, 'home_score', 250, 'away_score', 100),
    jsonb_build_object('mode_id', v_mode, 'map_id', v_map, 'home_score', 250, 'away_score', 180)), 'Teams played Tuesday, no report');
  v_res := public.caster_save_stats(v_tbd, v_sheet);
  reset role;
  if (v_res ->> 'lines')::int <> 5
     or (select scheduled_at > now() or time_tbd or status <> 'confirmed' from public.matches where id = v_tbd) then
    raise exception 'FAIL: stats after override %', v_res;
  end if;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
