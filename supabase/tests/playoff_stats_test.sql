-- One set of stats per season (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Covers: the leaderboard, team player stats, season lines, breakdown, standings, league records,
-- award nominees and Player Analysis count playoff maps with the regular season by default;
-- p_stage still narrows to one stage; player of the week stays regular season; XP counts every map.
do $test$
declare
  a uuid[] := array[gen_random_uuid(), gen_random_uuid()];
  b uuid[] := array[gen_random_uuid(), gen_random_uuid()];
  v_admin uuid := gen_random_uuid();
  v_season uuid;
  v_ta uuid; v_tb uuid;
  v_mode uuid; v_map uuid;
  v_reg uuid; v_po uuid;
  v_bd jsonb;
  r record;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array a || b || array[v_admin] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || lpad(i::text, 2, '0'),
                               'full_name', 'ps' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'ps' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id = any (a || b || array[v_admin]);
  insert into public.staff_roles (user_id, role) values (v_admin, 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('PS ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PS A ' || left(gen_random_uuid()::text, 4), 'PSA', a[1], 'approved') returning id into v_ta;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PS B ' || left(gen_random_uuid()::text, 4), 'PSB', b[1], 'approved') returning id into v_tb;
  insert into public.team_members (team_id, user_id) values (v_ta, a[2]), (v_tb, b[2]);

  insert into public.game_modes (name) values ('PS HP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('PS Map ' || gen_random_uuid()) returning id into v_map;

  -- Regular season: A beats B 2-0, two hours ago.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id)
  values (v_season, 1, v_ta, v_tb, now() - interval '2 hours', now() - interval '2 hours', 'confirmed', 2, 0, v_ta) returning id into v_reg;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_reg, 1, v_mode, v_map, 250, 200, v_ta), (v_reg, 2, v_mode, v_map, 250, 180, v_ta);
  -- Playoffs: B beats A 2-1, three hours ago (inside the same player-of-the-week window).
  insert into public.matches (season_id, week, stage, playoff_round, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id)
  values (v_season, 1, 'playoff', 1, v_ta, v_tb, now() - interval '3 hours', now() - interval '3 hours', 'confirmed', 1, 2, v_tb) returning id into v_po;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_po, 1, v_mode, v_map, 250, 200, v_ta), (v_po, 2, v_mode, v_map, 100, 250, v_tb), (v_po, 3, v_mode, v_map, 2, 6, v_tb);

  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select l.m, l.n, l.team, p.discord_id, p.id, l.k, l.d
    from (values
      (v_reg, a[1], v_ta, 1, 20, 10), (v_reg, a[1], v_ta, 2, 20, 10),
      (v_reg, b[1], v_tb, 1, 10, 20), (v_reg, b[1], v_tb, 2, 10, 20),
      (v_po, a[1], v_ta, 1, 5, 30), (v_po, a[1], v_ta, 2, 5, 30), (v_po, a[1], v_ta, 3, 5, 30),
      (v_po, b[1], v_tb, 1, 40, 5), (v_po, b[1], v_tb, 2, 40, 5), (v_po, b[1], v_tb, 3, 40, 5),
      -- b[2] played only in the playoffs.
      (v_po, b[2], v_tb, 1, 9, 9), (v_po, b[2], v_tb, 2, 9, 9)
    ) as l(m, uid, team, n, k, d)
    join public.profiles p on p.id = l.uid;

  -- 1. Season leaderboard (as a visitor): every stage by default, one stage on request.
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  select * into r from public.season_leaderboard(v_season) where user_id = a[1];
  if r.maps_played <> 5 or r.kills <> 55 or r.deaths <> 110 or r.map_wins <> 3 then
    raise exception 'FAIL: the leaderboard should count playoff maps %', row_to_json(r);
  end if;
  if not exists (select 1 from public.season_leaderboard(v_season) where user_id = b[2] and maps_played = 2) then
    raise exception 'FAIL: a playoff-only player is missing from the leaderboard';
  end if;
  if (select kills from public.season_leaderboard(v_season, 'regular') where user_id = a[1]) <> 40
     or (select kills from public.season_leaderboard(v_season, 'playoff') where user_id = a[1]) <> 15 then
    raise exception 'FAIL: p_stage should still narrow the leaderboard';
  end if;
  v_checks := v_checks + 3;

  -- 2. Team player stats, season lines and the standings.
  if (select kills from public.team_player_stats(v_tb) where user_id = b[1]) <> 140
     or not exists (select 1 from public.team_player_stats(v_tb) where user_id = b[2]) then
    raise exception 'FAIL: team_player_stats should count the playoffs';
  end if;
  if (select kills from public.player_seasons(a[1]) where season_id = v_season) <> 55
     or (select count(*) from public.player_seasons(a[1]) where season_id = v_season) <> 1 then
    raise exception 'FAIL: player_seasons should be one line per season with the playoffs in it';
  end if;
  select * into r from public.division_standings(v_season) where team_id = v_ta;
  if r.wins <> 1 or r.losses <> 1 or r.maps_won <> 3 or r.maps_lost <> 2 then
    raise exception 'FAIL: standings should count playoff matches %', row_to_json(r);
  end if;
  v_checks := v_checks + 3;

  -- 3. Match history lists both, marked.
  if (select stage from public.player_match_history(a[1]) where match_id = v_reg) <> 'regular'
     or (select stage from public.player_match_history(a[1]) where match_id = v_po) <> 'playoff'
     or (select kills from public.player_match_history(a[1]) where match_id = v_po) <> 15 then
    raise exception 'FAIL: player_match_history should list both stages';
  end if;
  v_checks := v_checks + 1;

  -- 4. Breakdown and records: the whole season.
  v_bd := public.player_breakdown(a[1], v_season);
  if (v_bd -> 'career' ->> 'maps')::int <> 5 or (v_bd -> 'career' ->> 'kills')::int <> 55
     or (v_bd -> 'career' ->> 'matches')::int <> 2 or (v_bd -> 'career' ->> 'losses')::int <> 1 then
    raise exception 'FAIL: player_breakdown should count the playoffs %', v_bd;
  end if;
  if (public.league_records(v_season) -> 'kills_map' -> 0 ->> 'kills')::int < 40 then
    raise exception 'FAIL: league_records should count playoff maps';
  end if;
  begin
    perform 1 from public.regular_stat_lines();
    raise exception 'FAIL: anon can run regular_stat_lines';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- Award nominees use the same numbers as the leaderboard.
  if (select facts ->> 'kills' from public.award_pool(v_season) where category = 'mvp' and user_id = a[1]) <> '55'
     or (select facts ->> 'losses' from public.award_pool(v_season) where category = 'best_captain' and team_id = v_ta) <> '1' then
    raise exception 'FAIL: award_pool should count the playoffs';
  end if;
  v_checks := v_checks + 1;

  -- 5. Player of the week: the playoff match in the window doesn't count (b[1]'s 40-5 maps).
  -- b[1] played 2 regular maps (20 kills) and 3 playoff maps (120); b[2] only playoff maps.
  if exists (select 1 from public.week_top_players(now() - interval '3 hours 1 second', now() - interval '1 hour 59 minutes 59 seconds', 10)
              where user_id = b[2] or (user_id = b[1] and kills <> 20)) then
    raise exception 'FAIL: week_top_players counted the playoffs';
  end if;
  v_checks := v_checks + 1;

  -- 6. Player Analysis (staff): the whole season.
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select * into r from public.admin_player_analysis(v_season) where user_id = a[1];
  if r.maps <> 5 or r.kills <> 55 or r.matches <> 2 then
    raise exception 'FAIL: admin_player_analysis should count the playoffs %', row_to_json(r);
  end if;
  if not exists (select 1 from public.admin_player_analysis(v_season) where user_id = b[2]) then
    raise exception 'FAIL: playoff-only player missing from Player Analysis';
  end if;
  reset role;
  v_checks := v_checks + 2;

  -- 7. XP still counts every map, playoffs included.
  if (select count from public.player_xp_lines(array[a[1]]) where key = 'league_map') <> 5 then
    raise exception 'FAIL: XP should count playoff maps %', (select json_agg(x) from public.player_xp_lines(array[a[1]]) x);
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
