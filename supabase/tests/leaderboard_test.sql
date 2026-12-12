-- Player leaderboard tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Every stat comes from caster stats (caster_map_stats) in confirmed, non-preseason matches.
-- Covers: totals, K/D (0 deaths = kills), map win %, the main team, an unregistered player, an
-- emergency sub who isn't on the roster, extra sheet maps and preseason not counting, admin
-- flags (and their recusal), player_seasons, team_player_stats, week_top_players,
-- player_breakdown and match_caster_stats.
do $test$
declare
  a uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  b uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_esub uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_guest text := '9' || lpad((floor(random() * 1e15))::bigint::text, 17, '0');
  v_season uuid;
  v_ta uuid; v_tb uuid;
  v_mode uuid; v_map uuid;
  v_match uuid; v_pre uuid;
  v_bd jsonb;
  r record;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array a || b || array[v_esub, v_admin] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || lpad(i::text, 2, '0'),
                               'full_name', 'lb' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'lb' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now()
   where id = any (a || b || array[v_esub, v_admin]);
  -- a[1] is an admin who plays on team A (recusal checks).
  insert into public.staff_roles (user_id, role) values (v_admin, 'admin'), (a[1], 'admin');
  -- Someone in the Discord server who never signed in.
  perform public.server_members_upsert(jsonb_build_array(jsonb_build_object('id', v_guest, 'username', 'guestname', 'display_name', 'Guest Slayer')));

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('LB ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'LB A ' || left(gen_random_uuid()::text, 4), 'LBA', a[1], 'approved') returning id into v_ta;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'LB B ' || left(gen_random_uuid()::text, 4), 'LBB', b[1], 'approved') returning id into v_tb;
  insert into public.team_members (team_id, user_id) values (v_ta, a[2]), (v_ta, a[3]), (v_ta, a[4]), (v_tb, b[2]), (v_tb, b[3]), (v_tb, b[4]);

  insert into public.game_modes (name) values ('LB HP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('LB Map ' || gen_random_uuid()) returning id into v_map;
  -- A beats B 2-1: A wins maps 1 and 3, B wins map 2.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_ta, v_tb, now() - interval '2 hours', now() - interval '2 hours') returning id into v_match;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_match, 1, v_mode, v_map, 250, 200, v_ta), (v_match, 2, v_mode, v_map, 180, 250, v_tb), (v_match, 3, v_mode, v_map, 6, 4, v_ta);
  -- A confirmed preseason match: never counts.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id)
  values (v_season, 0, 'preseason', v_ta, v_tb, now() - interval '3 days', now() - interval '3 days', 'confirmed', 2, 0, v_ta) returning id into v_pre;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_pre, 1, v_mode, v_map, 250, 10, v_ta);

  -- Caster lines.
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select v_match, l.n, l.team, p.discord_id, p.id, l.k, l.d
    from (values
      (a[1], v_ta, 1, 30, 20), (a[1], v_ta, 2, 10, 20), (a[1], v_ta, 3, 20, 10),
      (a[1], v_ta, 4, 99, 0),                  -- a map that isn't in the result: not counted
      (a[2], v_ta, 1, 12, 0), (a[2], v_ta, 2, 8, 0),
      (b[1], v_tb, 1, 25, 20), (b[1], v_tb, 2, 25, 20), (b[1], v_tb, 3, 25, 20),
      (v_esub, v_tb, 1, 10, 10), (v_esub, v_tb, 2, 10, 10)   -- emergency sub, not on B's roster
    ) as l(uid, team, n, k, d)
    join public.profiles p on p.id = l.uid;
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, kills, deaths) values
    (v_match, 1, v_ta, v_guest, 15, 15), (v_match, 2, v_ta, v_guest, 15, 15), (v_match, 3, v_ta, v_guest, 15, 15);
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select v_pre, 1, v_ta, discord_id, id, 50, 1 from public.profiles where id = a[1];
  update public.matches set status = 'confirmed', home_series = 2, away_series = 1, winner_team_id = v_ta where id = v_match;

  -- Recusal: the playing admin can't flag a teammate or themselves; a player can't flag anyone.
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.player_stat_flags (season_id, user_id) values (v_season, a[2]);
    raise exception 'FAIL: admin flagged a teammate';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    insert into public.player_stat_flags (season_id, user_id) values (v_season, a[1]);
    raise exception 'FAIL: admin flagged themselves';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', b[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.player_stat_flags (season_id, user_id) values (v_season, b[1]);
    raise exception 'FAIL: a player flagged stats';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.player_stat_flags (season_id, user_id, note) values (v_season, b[1], 'Map 2 scoreboard was lost');
  reset role;
  v_checks := v_checks + 3;

  -- Read the leaderboard as a logged-out visitor.
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  create temp table lb on commit drop as select * from public.season_leaderboard(v_season);
  reset role;

  -- Only players with caster stats: a1, a2, guest, b1, esub (not a3/a4/b2-b4).
  if (select count(*) from lb where user_id = any (a || b || array[v_esub]) or name = 'Guest Slayer') <> 5 then
    raise exception 'FAIL: expected 5 players with stats, got %', (select json_agg(lb) from lb);
  end if;
  v_checks := v_checks + 1;

  select * into r from lb where user_id = a[1];
  if r.maps_played <> 3 or r.kills <> 60 or r.deaths <> 50 or r.kd <> 1.20 or r.map_wins <> 2 or r.win_pct <> 66.7
     or r.team_tag <> 'LBA' or r.name not like 'lb%#1234567' or r.player_key <> a[1]::text or r.incomplete then
    raise exception 'FAIL: a1 row wrong (extra map or preseason counted?) %', row_to_json(r);
  end if;
  select * into r from lb where user_id = a[2];
  if r.kd <> 20 or r.win_pct <> 50.0 then
    raise exception 'FAIL: zero deaths should give K/D = kills %', row_to_json(r);
  end if;
  v_checks := v_checks + 2;

  select * into r from lb where name = 'Guest Slayer';
  if r.user_id is not null or r.player_key not like 'm:%' or r.team_id <> v_ta or r.kd <> 1.00 or r.maps_played <> 3
     or row_to_json(r)::text like '%' || v_guest || '%' or row_to_json(r)::text like '%guestname%' then
    raise exception 'FAIL: unregistered player row wrong or leaks Discord data %', row_to_json(r);
  end if;
  select * into r from lb where user_id = v_esub;
  if r.team_id <> v_tb or r.maps_played <> 2 or r.win_pct <> 50.0 then
    raise exception 'FAIL: emergency sub should count for the team they played for %', row_to_json(r);
  end if;
  v_checks := v_checks + 2;

  select * into r from lb where user_id = b[1];
  if not r.incomplete or r.incomplete_reason <> 'Map 2 scoreboard was lost' then
    raise exception 'FAIL: flag note not shown %', row_to_json(r);
  end if;
  if (select user_id from lb where user_id = any (a || b || array[v_esub]) or name = 'Guest Slayer'
       order by kd desc, kills desc limit 1) <> a[2] then
    raise exception 'FAIL: leaderboard should sort by K/D';
  end if;
  v_checks := v_checks + 2;

  -- Season line, team stats, match stats (as a visitor).
  set local role anon;
  if not exists (select 1 from public.player_seasons(a[1]) where season_id = v_season and maps_played = 3 and kills = 60 and team_id = v_ta) then
    raise exception 'FAIL: player_seasons wrong';
  end if;
  if not exists (select 1 from public.team_player_stats(v_ta) where name = 'Guest Slayer' and user_id is null)
     or exists (select 1 from public.team_player_stats(v_ta) where user_id = v_esub)
     or not exists (select 1 from public.team_player_stats(v_tb) where user_id = v_esub) then
    raise exception 'FAIL: team_player_stats wrong';
  end if;
  if not exists (select 1 from public.match_caster_stats(v_match) where player_name = 'Guest Slayer' and user_id is null and player_key like 'm:%') then
    raise exception 'FAIL: match_caster_stats should list the unregistered player by name';
  end if;
  if not exists (select 1 from public.player_match_history(a[1]) where match_id = v_match and maps = 3 and kills = 60 and won)
     or exists (select 1 from public.player_match_history(a[1]) where match_id = v_pre) then
    raise exception 'FAIL: player_match_history wrong';
  end if;
  v_bd := public.player_breakdown(a[1], v_season);
  reset role;
  v_checks := v_checks + 4;

  -- Breakdown: a1 played 3 maps (won 2), won the series; a2 had the best K/D with 2+ maps = MVP.
  if (v_bd -> 'career' ->> 'maps')::int <> 3 or (v_bd -> 'career' ->> 'kills')::int <> 60 or (v_bd -> 'career' ->> 'map_wins')::int <> 2
     or (v_bd -> 'career' ->> 'wins')::int <> 1 or (v_bd -> 'career' ->> 'losses')::int <> 0 or (v_bd -> 'career' ->> 'mvps')::int <> 0
     or (v_bd -> 'career') ? 'avg_score' then
    raise exception 'FAIL: breakdown wrong %', v_bd;
  end if;
  if (public.player_breakdown(a[2], v_season) -> 'career' ->> 'mvps')::int <> 1 then
    raise exception 'FAIL: MVP should be the best K/D in the match';
  end if;
  v_checks := v_checks + 2;

  -- Player of the week (bot): 2+ maps, best K/D, the guest with their Discord id for the mention.
  -- (Only this test's match: real players from today's matches can fill the top 10.)
  if (select user_id from public.week_top_players(now() - interval '2 hours 1 second', now() - interval '1 hour 59 minutes 59 seconds', 10) limit 1) <> a[2]
     or not exists (select 1 from public.week_top_players(now() - interval '2 hours 1 second', now() - interval '1 hour 59 minutes 59 seconds', 10) where discord_id = v_guest and name = 'Guest Slayer') then
    raise exception 'FAIL: week_top_players wrong %', (select json_agg(w) from public.week_top_players(now() - interval '1 day', now(), 10) w);
  end if;
  set local role anon;
  begin
    perform 1 from public.week_top_players(now() - interval '1 day', now(), 3);
    raise exception 'FAIL: anon can run week_top_players';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.stat_lines();
    raise exception 'FAIL: anon can run stat_lines';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- Unconfirmed matches don't count.
  update public.matches set status = 'awaiting_reports' where id = v_match;
  if exists (select 1 from public.season_leaderboard(v_season) where user_id = a[1]) then
    raise exception 'FAIL: unconfirmed match counted';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
