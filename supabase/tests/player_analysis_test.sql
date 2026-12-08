-- Control center → Analysis (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- admin_player_analysis / admin_player_career: Admin + Staff only (players and casters refused),
-- totals from summed lines (never averaged), preseason and not-counted matches left out, series
-- record, MVPs, championships, season filter, hidden players still listed (marked), server
-- members and imported players listed, stats follow the account when an imported player is
-- claimed, career page rows and leaderboard placement.
do $test$
declare
  a1 uuid := gen_random_uuid(); a2 uuid := gen_random_uuid(); b1 uuid := gen_random_uuid();
  st uuid := gen_random_uuid(); cs uuid := gen_random_uuid(); i_user uuid := gen_random_uuid();
  v_guest text := '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0');
  v_season uuid; v_ta uuid; v_tb uuid; v_mode uuid; v_map uuid; v_match uuid; v_pre uuid; v_unc uuid; v_imp uuid;
  v_gkey text;
  v_checks int := 0;
  r record;
  j jsonb;
  x uuid;
  i int := 0;
begin
  foreach x in array array[a1, a2, b1, st, cs] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'pa' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'pa' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id in (a1, a2, b1, st, cs);
  insert into public.staff_roles (user_id, role) values (st, 'admin'), (cs, 'caster');
  perform public.server_members_upsert(jsonb_build_array(jsonb_build_object('id', v_guest, 'username', 'paguest', 'display_name', 'PA Guest')));
  select 'm:' || public_id::text into v_gkey from public.server_members where discord_id = v_guest;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('PA ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PA A ' || left(gen_random_uuid()::text, 4), 'PAA', a1, 'approved') returning id into v_ta;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PA B ' || left(gen_random_uuid()::text, 4), 'PAB', b1, 'approved') returning id into v_tb;
  insert into public.team_members (team_id, user_id) values (v_ta, a2);

  insert into public.game_modes (name) values ('PA HP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('PA Map ' || gen_random_uuid()) returning id into v_map;

  -- The counted match: A beats B 2–0. a1 goes 30–10 then 10–30 (summed K/D 1.00; the average of
  -- map K/Ds would be 1.67), a2 20–5 twice (the MVP), b1 10–20 twice, the guest 12–12 twice, and an
  -- imported player (no account yet) 15–15 twice.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_ta, v_tb, now() - interval '3 hours', now() - interval '3 hours') returning id into v_match;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_match, 1, v_mode, v_map, 250, 200, v_ta), (v_match, 2, v_mode, v_map, 250, 180, v_ta);
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select v_match, l.n, l.team, coalesce(p.discord_id, v_guest), p.id, l.k, l.d
    from (values (a1, v_ta, 1, 30, 10), (a1, v_ta, 2, 10, 30), (a2, v_ta, 1, 20, 5), (a2, v_ta, 2, 20, 5),
                 (b1, v_tb, 1, 10, 20), (b1, v_tb, 2, 10, 20), (null::uuid, v_tb, 1, 12, 12), (null::uuid, v_tb, 2, 12, 12)) as l(uid, team, n, k, d)
    left join public.profiles p on p.id = l.uid;
  insert into public.imported_players (external_key, name, team_id, role) values ('player:pa-' || gen_random_uuid(), 'PA Imported', v_tb, 'sub') returning id into v_imp;
  insert into public.imported_map_stats (match_id, map_number, team_id, imported_player_id, kills, deaths) values
    (v_match, 1, v_tb, v_imp, 15, 15), (v_match, 2, v_tb, v_imp, 15, 15);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = v_ta, confirmed_at = now() where id = v_match;

  -- A preseason match and a not-counted match where a1 goes 50–0: neither may count.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 0, 'preseason', v_ta, v_tb, now() - interval '5 days', now() - interval '5 days') returning id into v_pre;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, v_ta, v_tb, now() - interval '2 hours', now() - interval '2 hours') returning id into v_unc;
  foreach x in array array[v_pre, v_unc] loop
    insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
      (x, 1, v_mode, v_map, 250, 0, v_ta), (x, 2, v_mode, v_map, 250, 0, v_ta);
    insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
    select x, n, v_ta, p.discord_id, a1, 50, 0 from generate_series(1, 2) n, public.profiles p where p.id = a1;
    update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = v_ta, confirmed_at = now() where id = x;
  end loop;
  update public.matches set counted = false where id = v_unc;

  -- 1. Players and casters can't read either function.
  foreach x in array array[b1, cs] loop
    perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      perform 1 from public.admin_player_analysis(null);
      raise exception 'FAIL: a non-staff account read the analysis table';
    exception when insufficient_privilege then null;
    end;
    begin
      perform public.admin_player_career(a1::text);
      raise exception 'FAIL: a non-staff account read a career';
    exception when insufficient_privilege then null;
    end;
    reset role;
  end loop;
  v_checks := v_checks + 1;

  -- Hide b1 from the leaderboards; a team A championship for the season.
  insert into public.leaderboard_hidden (player_key, name, user_id, reason) values (b1::text, 'b1', b1, 'Left the league');
  update public.seasons set champion_team_id = v_ta where id = v_season;

  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- 2. Totals come from summed lines; preseason and not-counted maps are left out.
  select * into r from public.admin_player_analysis(null) a where a.player_key = a1::text;
  if r.maps <> 2 or r.kills <> 40 or r.deaths <> 40 or r.kd <> 1.00 or r.map_wins <> 2 or r.win_pct <> 100.0 then
    raise exception 'FAIL: a1 totals (maps %, kills %, deaths %, kd %)', r.maps, r.kills, r.deaths, r.kd;
  end if;
  v_checks := v_checks + 2;

  -- 3. Series record, MVP, championships, team, recent form, kind.
  if r.matches <> 1 or r.series_wins <> 1 or r.series_losses <> 0 or r.championships <> 1 or r.mvps <> 0
     or r.team_id <> v_ta or r.recent_maps <> 2 or r.kind <> 'player' or r.seasons <> 1 then
    raise exception 'FAIL: a1 record (matches %, W %, L %, champs %, mvps %)', r.matches, r.series_wins, r.series_losses, r.championships, r.mvps;
  end if;
  select * into r from public.admin_player_analysis(null) a where a.player_key = a2::text;
  if r.mvps <> 1 or r.championships <> 1 then
    raise exception 'FAIL: a2 should be the MVP and a champion';
  end if;
  select * into r from public.admin_player_analysis(null) a where a.player_key = b1::text;
  if r.series_wins <> 0 or r.series_losses <> 1 or r.championships <> 0 or not r.hidden or r.hidden_reason <> 'Left the league' then
    raise exception 'FAIL: b1 (hidden players stay listed, marked)';
  end if;
  v_checks := v_checks + 3;

  -- 4. Server members and imported players are listed under their keys.
  if not exists (select 1 from public.admin_player_analysis(null) a where a.player_key = v_gkey and a.kind = 'member' and a.maps = 2 and 'PA Guest' = any (a.aliases))
     or not exists (select 1 from public.admin_player_analysis(null) a where a.player_key = 'i:' || v_imp and a.kind = 'imported' and a.kills = 30) then
    raise exception 'FAIL: server member / imported player rows';
  end if;
  v_checks := v_checks + 1;

  -- 5. Season filter.
  if (select count(*) from public.admin_player_analysis(v_season) a where a.player_key in (a1::text, a2::text, b1::text, v_gkey, 'i:' || v_imp)) <> 5
     or exists (select 1 from public.admin_player_analysis(gen_random_uuid())) then
    raise exception 'FAIL: season filter';
  end if;
  v_checks := v_checks + 1;

  -- 6. Career page: lines, matches, roster, season with champion and leaderboard placement.
  j := public.admin_player_career(a1::text);
  if jsonb_array_length(j -> 'lines') <> 2 or jsonb_array_length(j -> 'matches') <> 1
     or (j -> 'matches' -> 0 ->> 'team_series')::int <> 2 or not (j -> 'matches' -> 0 ->> 'won')::boolean
     or (j -> 'seasons' -> 0 ->> 'champion')::boolean is not true
     -- placed on the board only once they have the season's minimum maps (real data may set it above 2)
     or ((j -> 'seasons' -> 0 ->> 'min_maps')::int <= 2) <> ((j -> 'seasons' -> 0 ->> 'rank') is not null)
     or not exists (select 1 from jsonb_array_elements(j -> 'roster') e where (e ->> 'team_id')::uuid = v_ta and (e ->> 'is_captain')::boolean) then
    raise exception 'FAIL: a1 career %', j;
  end if;
  j := public.admin_player_career(a2::text);
  if not (j -> 'matches' -> 0 ->> 'mvp')::boolean then
    raise exception 'FAIL: a2 career MVP';
  end if;
  j := public.admin_player_career(b1::text);
  if (j -> 'seasons' -> 0 ->> 'rank') is not null or j -> 'player' ->> 'hidden_reason' <> 'Left the league' then
    raise exception 'FAIL: hidden b1 has no leaderboard placement';
  end if;
  if public.admin_player_career('i:' || v_imp) -> 'roster' -> 0 ->> 'source' <> 'import'
     or public.admin_player_career('nobody') is not null then
    raise exception 'FAIL: imported career / unknown key';
  end if;
  v_checks := v_checks + 3;
  reset role;

  -- 7. Stats follow the account: once the imported player is claimed, their key is the profile id.
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (i_user, 'authenticated', 'authenticated', i_user || '@test.hal',
          jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'pai'), now(), now());
  update public.profiles set activision_id = 'pai' || left(i_user::text, 5) || '#7654321' where id = i_user;
  perform public.import_claim_player(v_imp, i_user);
  set local role authenticated;
  if exists (select 1 from public.admin_player_analysis(null) a where a.player_key = 'i:' || v_imp)
     or not exists (select 1 from public.admin_player_analysis(null) a
                     where a.player_key = i_user::text and a.kills = 30 and a.kind = 'player' and 'PA Imported' = any (a.aliases)) then
    raise exception 'FAIL: stats did not follow the claimed account';
  end if;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
