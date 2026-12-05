-- Hiding players from the leaderboards (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Permissions (players refused, reason required, recusal), hidden players leave
-- season_leaderboard and week_top_players but keep their match and team stats, a hidden server
-- member or imported player stays hidden after signing in / being linked, unhide, audit lines.
do $test$
declare
  -- a1 Admin rostered on team A, a2 on team A, b1 on team B, st Staff (no team)
  a1 uuid := gen_random_uuid(); a2 uuid := gen_random_uuid(); b1 uuid := gen_random_uuid(); st uuid := gen_random_uuid();
  g_user uuid := gen_random_uuid(); i_user uuid := gen_random_uuid();
  v_guest text := '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0');
  v_season uuid; v_ta uuid; v_tb uuid; v_mode uuid; v_map uuid; v_match uuid; v_imp uuid;
  v_gkey text;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array array[a1, a2, b1, st] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'lh' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'lh' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now()
   where id in (a1, a2, b1, st);
  insert into public.staff_roles (user_id, role) values (a1, 'owner'), (st, 'admin');
  perform public.server_members_upsert(jsonb_build_array(jsonb_build_object('id', v_guest, 'username', 'lhguest', 'display_name', 'LH Guest')));
  select 'm:' || public_id::text into v_gkey from public.server_members where discord_id = v_guest;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('LH ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'LH A ' || left(gen_random_uuid()::text, 4), 'LHA', a1, 'approved') returning id into v_ta;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'LH B ' || left(gen_random_uuid()::text, 4), 'LHB', b1, 'approved') returning id into v_tb;
  insert into public.team_members (team_id, user_id) values (v_ta, a2);

  insert into public.game_modes (name) values ('LH HP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('LH Map ' || gen_random_uuid()) returning id into v_map;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_ta, v_tb, now() - interval '2 hours', now() - interval '2 hours') returning id into v_match;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_match, 1, v_mode, v_map, 250, 200, v_ta), (v_match, 2, v_mode, v_map, 250, 180, v_ta);
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select v_match, n, team, coalesce(p.discord_id, v_guest), p.id, 20, 10
    from (values (a1, v_ta, 1), (a1, v_ta, 2), (a2, v_ta, 1), (a2, v_ta, 2), (b1, v_tb, 1), (b1, v_tb, 2),
                 (null::uuid, v_tb, 1), (null::uuid, v_tb, 2)) as l(uid, team, n)
    left join public.profiles p on p.id = l.uid;
  -- An imported player (no account yet) on team B.
  insert into public.imported_players (external_key, name, team_id, role) values ('player:lh-' || gen_random_uuid(), 'LH Imported', v_tb, 'sub') returning id into v_imp;
  insert into public.imported_map_stats (match_id, map_number, team_id, imported_player_id, kills, deaths) values
    (v_match, 1, v_tb, v_imp, 15, 5), (v_match, 2, v_tb, v_imp, 15, 5);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = v_ta, confirmed_at = now() where id = v_match;

  if (select count(*) from public.season_leaderboard(v_season) where player_key in (a1::text, a2::text, b1::text, v_gkey, 'i:' || v_imp)) <> 5 then
    raise exception 'FAIL: setup, expected 5 players on the board';
  end if;

  -- 1. A player can't hide anyone or read the list.
  perform set_config('request.jwt.claims', json_build_object('sub', b1, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_hide_from_leaderboard(a2::text, 'x');
    raise exception 'FAIL: a player hid someone';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.leaderboard_hidden_list();
    raise exception 'FAIL: a player read the hidden list';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 2. Staff: a reason is required; hiding b1 takes them off the board but not off the match/team stats.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_hide_from_leaderboard(b1::text, '  ');
    raise exception 'FAIL: hid without a reason';
  exception when raise_exception then null;
  end;
  perform public.admin_hide_from_leaderboard(b1::text, 'Left the league');
  begin
    perform public.admin_hide_from_leaderboard(b1::text, 'again');
    raise exception 'FAIL: hid twice';
  exception when raise_exception then null;
  end;
  reset role;
  if exists (select 1 from public.season_leaderboard(v_season) where player_key = b1::text)
     or not exists (select 1 from public.team_player_stats(v_tb) where player_key = b1::text)
     or not exists (select 1 from public.match_caster_stats(v_match) where player_key = b1::text)
     or exists (select 1 from public.week_top_players(now() - interval '1 day', now() + interval '1 day', 10) where player_key = b1::text)
     or not exists (select 1 from public.audit_log_public where action = 'leaderboard_hidden' and row_id = b1::text
                     and summary like 'Staff % hid lh% from the leaderboards (Left the league)') then
    raise exception 'FAIL: hide b1';
  end if;
  v_checks := v_checks + 3;

  -- 3. Recusal: Staff on team A can't hide a teammate; the Admin on team A can (Admins are never
  -- recused, owner decision Dec 5, 2026).
  insert into public.team_members (team_id, user_id) values (v_ta, st);
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_hide_from_leaderboard(a2::text, 'x');
    raise exception 'FAIL: recused Staff hid a teammate';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', a1, 'role', 'authenticated')::text, true);
  perform public.admin_hide_from_leaderboard(a2::text, 'x');
  perform public.admin_unhide_from_leaderboard(a2::text);
  -- 4. A server member and an imported player: hidden, and still hidden once they have an account.
  perform public.admin_hide_from_leaderboard(v_gkey, 'Banned');
  perform public.admin_hide_from_leaderboard('i:' || v_imp, 'Banned');
  if (select count(*) from public.leaderboard_hidden_list() where player_key in (b1::text, v_gkey, 'i:' || v_imp)) <> 3 then
    raise exception 'FAIL: hidden list';
  end if;
  reset role;
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (g_user, 'authenticated', 'authenticated', g_user || '@test.hal', jsonb_build_object('provider_id', v_guest, 'full_name', 'lhg'), now(), now());
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (i_user, 'authenticated', 'authenticated', i_user || '@test.hal',
          jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'lhi'), now(), now());
  perform public.import_claim_player(v_imp, i_user);
  if exists (select 1 from public.season_leaderboard(v_season) where player_key in (v_gkey, g_user::text, 'i:' || v_imp, i_user::text))
     or not exists (select 1 from public.stat_lines() where player_key = g_user::text)
     or not exists (select 1 from public.stat_lines() where player_key = i_user::text) then
    raise exception 'FAIL: hidden players came back after signing in';
  end if;
  v_checks := v_checks + 3;

  -- 5. Unhide puts them back, with an audit line.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_unhide_from_leaderboard(b1::text);
  begin
    perform public.admin_unhide_from_leaderboard(b1::text);
    raise exception 'FAIL: unhid twice';
  exception when raise_exception then null;
  end;
  reset role;
  if not exists (select 1 from public.season_leaderboard(v_season) where player_key = b1::text)
     or not exists (select 1 from public.audit_log_public where action = 'leaderboard_unhidden' and row_id = b1::text
                     and summary like 'Staff % put back lh% on the leaderboards') then
    raise exception 'FAIL: unhide';
  end if;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
