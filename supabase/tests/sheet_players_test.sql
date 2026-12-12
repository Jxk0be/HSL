-- Players added by name on a stat sheet (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- u1 captain A, u2 captain B, u3 caster, u4 Staff, u5 the player who joins later, u6 someone else
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  d text[];
  v_tag text := left(gen_random_uuid()::text, 6);
  v_season uuid; v_a uuid; v_b uuid; v_m uuid; v_m2 uuid; v_mode uuid; v_map uuid;
  v_sheet jsonb; v_res jsonb;
  v_guest uuid; v_other uuid; v_csv uuid;
  x uuid;
  i int := 0;
  v_checks int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    d := d || ('7' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i);
    if i = 5 then continue; end if; -- joins later
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', d[i], 'full_name', 'sp' || left(x::text, 6)), now(), now());
  end loop;
  insert into public.staff_roles (user_id, role) values (u[3], 'caster'), (u[4], 'admin');
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Sheet ' || v_tag, 'regular') returning id into v_season;
  end if;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SP A ' || v_tag, 'SPA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SP B ' || v_tag, 'SPB', u[2], 'approved') returning id into v_b;
  insert into public.game_modes (name) values ('SP mode ' || v_tag) returning id into v_mode;
  insert into public.maps (name) values ('SP map ' || v_tag) returning id into v_map;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_a, v_b, now() - interval '2 hours', now() - interval '2 hours') returning id into v_m;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_a, v_b, now() - interval '1 hour', now() - interval '1 hour') returning id into v_m2;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id)
  values (v_m, 1, v_mode, v_map, 250, 100, v_a), (v_m, 2, v_mode, v_map, 250, 120, v_a);
  insert into public.imported_players (external_key, name, team_id, role) values ('player:sp-' || v_tag, 'CSV ' || v_tag, v_b, 'sub') returning id into v_csv;

  v_sheet := jsonb_build_object('maps', jsonb_build_array(
    jsonb_build_object('number', 1, 'players', jsonb_build_array(
      jsonb_build_object('key', d[1], 'side', 'home', 'kills', 20, 'deaths', 20),
      jsonb_build_object('key', 'new:a', 'name', '  Ringer   ' || v_tag || ' ', 'side', 'home', 'kills', 30, 'deaths', 10),
      jsonb_build_object('key', d[2], 'side', 'away', 'kills', 18, 'deaths', 31))),
    jsonb_build_object('number', 2, 'players', jsonb_build_array(
      jsonb_build_object('key', 'new:b', 'name', 'RINGER ' || v_tag, 'side', 'home', 'kills', 10, 'deaths', 5),
      jsonb_build_object('key', 'i:' || v_csv, 'side', 'away', 'kills', 5, 'deaths', 9)))));

  -- 1. A player can't; the caster can. One player per name, however it's typed.
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  begin
    perform public.caster_save_stats(v_m, v_sheet);
    raise exception 'FAIL: player added someone by name';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  v_res := public.caster_save_stats(v_m, v_sheet);
  reset role;
  select id into v_guest from public.imported_players where source = 'sheet' and name = 'Ringer ' || v_tag;
  if (v_res ->> 'lines')::int <> 5 or v_guest is null
     or (select count(*) from public.imported_players where name ilike 'ringer ' || v_tag) <> 1
     or (select count(*) from public.imported_map_stats where match_id = v_m and from_sheet) <> 3
     or (select count(*) from public.caster_map_stats where match_id = v_m) <> 2
     or exists (select 1 from public.imported_players where id = v_guest and (team_id is not null or role is not null)) then
    raise exception 'FAIL: first save %', v_res;
  end if;
  if not exists (select 1 from public.audit_log_public where row_id = v_guest::text and summary like 'Caster % added %Ringer%') then
    raise exception 'FAIL: no public audit line for the added player';
  end if;
  v_checks := v_checks + 3;

  -- 2. Bad names, duplicates and made-up ids are refused.
  set local role authenticated;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,1,name}', '" x "'));
    raise exception 'FAIL: 1-letter name accepted';
  exception when raise_exception then if sqlerrm not like '%2 to 40 characters' then raise; end if;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,0}', v_sheet #> '{maps,0,players,1}'));
    raise exception 'FAIL: same name twice on a map accepted';
  exception when raise_exception then if sqlerrm not like '%listed twice' then raise; end if;
  end;
  begin
    perform public.caster_save_stats(v_m, jsonb_set(v_sheet, '{maps,0,players,1,key}', to_jsonb('i:' || gen_random_uuid())));
    raise exception 'FAIL: unknown imported player accepted';
  exception when raise_exception then if sqlerrm not like '%unknown player%' then raise; end if;
  end;
  v_checks := v_checks + 3;

  -- 3. The editor reads them back, saving again changes nothing, and the search finds them.
  if (select count(*) from jsonb_array_elements(public.caster_sheet(v_m) -> 'lines') l where l ->> 'key' = 'i:' || v_guest and l ->> 'side' = 'home') <> 2 then
    raise exception 'FAIL: sheet does not show the added player';
  end if;
  v_sheet := jsonb_set(jsonb_set(v_sheet, '{maps,0,players,1,key}', to_jsonb('i:' || v_guest)), '{maps,1,players,0,key}', to_jsonb('i:' || v_guest));
  perform public.caster_save_stats(v_m, v_sheet);
  perform public.caster_save_stats(v_m, v_sheet);
  if not exists (select 1 from public.stat_player_options(v_m, 'ringer ' || v_tag) where player_key = 'i:' || v_guest and unlinked and not registered and hint = 'SPA')
     or exists (select 1 from public.stat_player_options(v_m, null) where unlinked) then
    raise exception 'FAIL: search';
  end if;
  reset role;
  if (select count(*) from public.imported_map_stats where match_id = v_m) <> 3
     or not exists (select 1 from public.imported_players where id = v_guest) then
    raise exception 'FAIL: saving again is not idempotent';
  end if;
  v_checks := v_checks + 3;

  -- 4. Confirmed: public stats and the leaderboard, under their name and the team they played for.
  set local session_replication_role = replica;
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = v_a, confirmed_at = now() where id = v_m;
  set local session_replication_role = origin;
  set local role anon;
  if (select count(*) from public.match_caster_stats(v_m) where player_key = 'i:' || v_guest and player_name = 'Ringer ' || v_tag and user_id is null) <> 2
     or not exists (select 1 from public.season_leaderboard(v_season) where player_key = 'i:' || v_guest and kills = 40 and deaths = 15 and maps_played = 2 and team_tag = 'SPA') then
    raise exception 'FAIL: public stats';
  end if;
  reset role;
  set local role authenticated;
  if exists (select 1 from public.caster_stats_queue() q where q.match_id = v_m) then
    raise exception 'FAIL: match still needs stats';
  end if;
  v_checks := v_checks + 2;

  -- 5. A typo added to another sheet goes away once nobody lists it.
  perform public.caster_save_stats(v_m2, jsonb_build_object('maps', jsonb_build_array(jsonb_build_object('number', 1, 'players', jsonb_build_array(
    jsonb_build_object('key', 'new:t', 'name', 'Typo ' || v_tag, 'side', 'home', 'kills', 1, 'deaths', 1),
    jsonb_build_object('key', d[2], 'side', 'away', 'kills', 1, 'deaths', 1))))));
  reset role;
  if not exists (select 1 from public.imported_players where name = 'Typo ' || v_tag) then raise exception 'FAIL: typo not saved'; end if;
  set local role authenticated;
  perform public.caster_save_stats(v_m2, '{"maps": []}');
  reset role;
  if exists (select 1 from public.imported_players where name = 'Typo ' || v_tag) or not exists (select 1 from public.imported_players where id = v_csv) then
    raise exception 'FAIL: cleanup';
  end if;
  v_checks := v_checks + 1;

  -- 6. Staff see them, casters can't link; linking to someone with stats on the same map is refused.
  set local role authenticated;
  begin
    perform public.admin_link_imported_player(v_guest, u[6]);
    raise exception 'FAIL: caster linked an account';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  if not exists (select 1 from public.admin_imported_players() p where p.id = v_guest and p.source = 'sheet' and p.played_tag = 'SPA' and p.maps = 2 and not p.recused)
     or not exists (select 1 from public.admin_imported_players() p where p.id = v_csv and p.source = 'import') then
    raise exception 'FAIL: staff list';
  end if;
  begin
    perform public.admin_link_imported_player(v_guest, u[1]);
    raise exception 'FAIL: linked to someone on the same map';
  exception when raise_exception then if sqlerrm not like 'That account already has stats%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- 7. The player joins and Staff link them: the stats are the account's, with no roster spot.
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u[5], 'authenticated', 'authenticated', u[5] || '@test.hal', jsonb_build_object('provider_id', d[5], 'full_name', 'joined'), now(), now());
  set local role authenticated;
  if public.admin_link_imported_player(v_guest, u[5]) <> 'claimed' then raise exception 'FAIL: link'; end if;
  reset role;
  if not exists (select 1 from public.season_leaderboard(v_season) where user_id = u[5] and kills = 40 and maps_played = 2)
     or exists (select 1 from public.season_leaderboard(v_season) where player_key = 'i:' || v_guest)
     or exists (select 1 from public.team_members where user_id = u[5]) then
    raise exception 'FAIL: stats did not move to the account';
  end if;
  v_checks := v_checks + 2;

  -- 8. The sheet now lists them as the account, and saving it keeps the stats, once.
  set local role authenticated;
  if (select count(*) from jsonb_array_elements(public.caster_sheet(v_m) -> 'lines') l where l ->> 'key' = d[5]) <> 2 then
    raise exception 'FAIL: linked player key on the sheet';
  end if;
  perform public.caster_save_stats(v_m, v_sheet); -- an old draft still says i:<id>
  reset role;
  if (select count(*) from public.caster_map_stats where match_id = v_m and user_id = u[5]) <> 2
     or (select count(*) from public.stat_lines() l where l.match_id = v_m and l.user_id = u[5]) <> 2 then
    raise exception 'FAIL: saving after linking';
  end if;
  v_checks := v_checks + 2;

  -- 9. CSV lines on a match are never touched by a sheet.
  insert into public.imported_map_stats (match_id, map_number, team_id, imported_player_id, kills, deaths) values (v_m2, 1, v_b, v_csv, 7, 7);
  set local role authenticated;
  perform public.caster_save_stats(v_m2, '{"maps": []}');
  reset role;
  if not exists (select 1 from public.imported_map_stats where match_id = v_m2 and imported_player_id = v_csv and not from_sheet) then
    raise exception 'FAIL: CSV line removed';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
