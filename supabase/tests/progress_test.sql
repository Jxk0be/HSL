-- XP and level tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- XP follows the record: it is recalculated by a scheduled job, never by triggers on league tables.
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 7));
  -- u1 plays for A, u2 for B, u3 plays 8s, u4 casts, u5 links an imported player, u6 is removed, u7 owner
  v_season uuid; v_a uuid; v_b uuid; v_mode uuid; v_map uuid;
  v_m uuid; v_pre uuid; v_ip uuid; v_8 uuid;
  v_audit bigint;
  c record;
  x uuid;
  i int;
  v_checks int := 0;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'xp' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', platform = 'pc', activision_id = 'xp' || left(id::text, 6) || '#1234567' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[4], 'admin'), (u[7], 'owner');

  -- No achievement XP in these sums (achievements_test covers it).
  update public.achievements set active = false;

  ---------------------------------------------------------------- Level curve
  if (select array_agg(public.xp_for_level(n) order by n) from unnest(array[1, 2, 3, 5, 10, 20, 30, 40, 50]) n)
     <> array[0, 200, 450, 1100, 3600, 12350, 26100, 44850, 68600] then raise exception 'FAIL: level costs'; end if;
  if public.level_for_xp(0) <> 1 or public.level_for_xp(199) <> 1 or public.level_for_xp(200) <> 2 or public.level_for_xp(449) <> 2
     or public.level_for_xp(450) <> 3 or public.level_for_xp(68599) <> 49 or public.level_for_xp(68600) <> 50
     or public.level_for_xp(9999999) <> 50 or public.level_for_xp(null) <> 1 then raise exception 'FAIL: level boundaries'; end if;
  v_checks := v_checks + 2;

  ---------------------------------------------------------------- A confirmed league match
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('XP ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'XP A ' || left(gen_random_uuid()::text, 4), 'XPA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'XP B ' || left(gen_random_uuid()::text, 4), 'XPB', u[2], 'approved') returning id into v_b;
  insert into public.game_modes (name) values ('XP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('XP ' || gen_random_uuid()) returning id into v_map;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id,
                              broadcast_by, broadcast_started_at)
  values (v_season, 1, v_a, v_b, now() - interval '3 days', now() - interval '3 days', 'confirmed', 2, 1, v_a, u[4], now() - interval '3 days')
  returning id into v_m;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values
    (v_m, 1, v_mode, v_map, 250, 200, v_a), (v_m, 2, v_mode, v_map, 100, 250, v_b), (v_m, 3, v_mode, v_map, 250, 240, v_a);
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select v_m, n, case when id = u[1] then v_a else v_b end, discord_id, id, case when id = u[1] then 30 else 20 end, 25
    from public.profiles cross join generate_series(1, 2) n where id in (u[1], u[2]);
  insert into public.caster_stat_sheets (match_id, entered_by) values (v_m, u[4]);

  perform public.progress_refresh();
  -- u1: profile 100, 2 maps 100, 1 map win 50, match win 100, MVP 100. u2: profile 100, 2 maps 100, 1 map win 50.
  if (select (xp, level) from public.player_progress where user_id = u[1]) <> (450, 3::smallint) then
    raise exception 'FAIL: u1 %', (select to_jsonb(p) from public.player_progress p where user_id = u[1]); end if;
  if (select (xp, level) from public.player_progress where user_id = u[2]) <> (250, 2::smallint) then
    raise exception 'FAIL: u2 %', (select to_jsonb(p) from public.player_progress p where user_id = u[2]); end if;
  if (select xp from public.player_progress where user_id = u[4]) <> 300 then
    raise exception 'FAIL: caster should have profile 100 + cast 150 + sheet 50, got %', (select to_jsonb(p) from public.player_progress p where user_id = u[4]); end if;
  v_checks := v_checks + 3;

  ---------------------------------------------------------------- Running it again changes nothing
  if public.progress_refresh() <> 0 then raise exception 'FAIL: a second pass changed rows'; end if;
  if public.progress_tick() is distinct from 0 then raise exception 'FAIL: the scheduled pass changed rows'; end if;
  v_checks := v_checks + 2;

  ---------------------------------------------------------------- Corrections
  update public.matches set status = 'disputed' where id = v_m;
  perform public.progress_refresh(u);
  if (select array_agg(xp order by user_id = u[2], user_id = u[4]) from public.player_progress where user_id in (u[1], u[2], u[4])) <> array[100, 100, 100] then
    raise exception 'FAIL: an unsettled match still gives XP'; end if;
  update public.matches set status = 'confirmed' where id = v_m;
  -- A corrected sheet moves the MVP to u2.
  update public.caster_map_stats set kills = 90 where match_id = v_m and user_id = u[2];
  perform public.progress_refresh(u);
  if (select xp from public.player_progress where user_id = u[1]) <> 350 or (select xp from public.player_progress where user_id = u[2]) <> 350 then
    raise exception 'FAIL: MVP XP did not move'; end if;
  if (public.player_breakdown(u[2]) -> 'career' ->> 'mvps')::int <> 1 or (public.player_breakdown(u[1]) -> 'career' ->> 'mvps')::int <> 0 then
    raise exception 'FAIL: player_breakdown MVPs differ from the XP ones'; end if;
  update public.matches set counted = false where id = v_m;
  perform public.progress_refresh(u);
  if (select max(xp) from public.player_progress where user_id in (u[1], u[2], u[4])) <> 100 then raise exception 'FAIL: a not-counted match gives XP'; end if;
  update public.matches set counted = true where id = v_m;
  v_checks := v_checks + 4;

  -- Preseason gives nothing, for players or the caster.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id, broadcast_by, broadcast_started_at)
  values (v_season, 0, 'preseason', v_a, v_b, now() - interval '9 days', now() - interval '9 days', 'confirmed', 2, 0, v_a, u[4], now() - interval '9 days') returning id into v_pre;
  insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id) values (v_pre, 1, v_mode, v_map, 250, 200, v_a);
  insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
  select v_pre, 1, v_a, discord_id, id, 30, 20 from public.profiles where id = u[1];
  perform public.progress_refresh(u);
  if (select xp from public.player_progress where user_id = u[1]) <> 350 or (select xp from public.player_progress where user_id = u[4]) <> 300 then
    raise exception 'FAIL: preseason gave XP'; end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Imported stats count once they're linked
  insert into public.imported_players (external_key, name) values ('xp:' || gen_random_uuid(), 'XP Import ' || left(gen_random_uuid()::text, 6)) returning id into v_ip;
  insert into public.imported_map_stats (match_id, map_number, team_id, imported_player_id, kills, deaths) values (v_m, 3, v_a, v_ip, 20, 20);
  perform public.progress_refresh(u);
  if (select xp from public.player_progress where user_id = u[5]) <> 100 then raise exception 'FAIL: unlinked import gave XP'; end if;
  update public.imported_players set user_id = u[5] where id = v_ip;
  perform public.progress_refresh(u);
  if (select xp from public.player_progress where user_id = u[5]) <> 300 then
    raise exception 'FAIL: linking should give map 50 + map win 50 + match win 100, got %', (select to_jsonb(p) from public.player_progress p where user_id = u[5]); end if;
  v_checks := v_checks + 2;

  ---------------------------------------------------------------- 8s: 10 a day, by the Eastern day
  for i in 1..13 loop
    insert into public.eights_matches (number, status, winner, mode_name, map_name, resolved_at) overriding system value
    values (999800 + i, case when i = 13 then 'cancelled' else 'confirmed' end, case when i < 13 then 'a' end, 'Hardpoint', 'Test Map', now()) returning id into v_8;
    insert into public.eights_players (match_id, user_id, team) values (v_8, u[3], 'a');
    -- 1–10 in the afternoon, 11 at 10 PM ET the same day (already the 11th in UTC), 12 the next afternoon.
    update public.eights_matches set rated_at = case when i <= 10 then timestamptz '2026-11-10 18:00Z' + i * interval '1 minute'
                                                     when i = 11 then timestamptz '2026-11-11 03:00Z' else timestamptz '2026-11-11 18:00Z' end
     where id = v_8 and status = 'confirmed';
  end loop;
  perform public.progress_refresh(u);
  select sources -> 'eights_game' as g, sources -> 'eights_win' as w, xp into c from public.player_progress where user_id = u[3];
  if (c.g ->> 'count')::int <> 11 or (c.w ->> 'count')::int <> 11 or c.xp <> 100 + 11 * 80 then raise exception 'FAIL: 8s daily cap: %', to_jsonb(c); end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Championship, on the winning roster only
  update public.seasons set champion_team_id = v_a where id = v_season;
  perform public.progress_refresh(u);
  if (select xp from public.player_progress where user_id = u[1]) <> 1350 or (select xp from public.player_progress where user_id = u[2]) <> 350 then
    raise exception 'FAIL: championship XP'; end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Reading and permissions
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  select * into c from public.player_xp(u[1]);
  if not exists (select 1 from public.player_progress where user_id = u[1]) or (select count(*) from public.xp_rules) < 14 then
    raise exception 'FAIL: anon can''t read levels'; end if;
  reset role;
  if c.xp <> 1350 or c.level <> 5 or c.level_xp <> 250 or c.level_needs <> 400 or c.sources -> 0 ->> 'key' <> 'profile_complete' then
    raise exception 'FAIL: player_xp %', to_jsonb(c); end if;
  if exists (select 1 from public.player_xp(gen_random_uuid())) then raise exception 'FAIL: XP for nobody'; end if;
  v_checks := v_checks + 2;

  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  for i in 1..6 loop
    begin
      set local role authenticated;
      case i
        when 1 then update public.player_progress set xp = 99999 where user_id = u[2];
        when 2 then insert into public.player_progress (user_id, xp) values (u[2], 5);
        when 3 then update public.xp_rules set points = 9999;
        when 4 then perform public.progress_refresh(array[u[2]]);
        when 5 then perform 1 from public.player_xp_lines(null);
        when 6 then perform public.admin_set_xp_rule('league_map', 60);
      end case;
      raise exception 'FAIL: a player could do write %', i;
    exception when insufficient_privilege then null;
    end;
    reset role;
  end loop;
  v_checks := v_checks + 6;

  ---------------------------------------------------------------- Admins tune values; Staff can't
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  begin
    set local role authenticated;
    perform public.admin_set_xp_rule('league_map', 60);
    raise exception 'FAIL: Staff changed an XP value';
  exception when insufficient_privilege then null;
  end;
  reset role;
  select points into i from public.xp_rules where key = 'league_map';
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  perform set_config('request.jwt.claims', json_build_object('sub', u[7], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_set_xp_rule('league_map', i + 10);
  reset role;
  if (select xp from public.player_progress where user_id = u[2]) <> 370 then raise exception 'FAIL: new value not applied to everyone'; end if;
  select count(*), min(public.audit_summary(a.actor_role, 'jake', a.action, a.table_name, a.row_id, a.old_data, a.new_data)) as line
    into c from public.audit_log a where a.id > v_audit;
  if c.count <> 1 or c.line <> format('Admin jake changed XP value "Play a league map": points %s → %s', i, i + 10) then
    raise exception 'FAIL: audit: %', to_jsonb(c); end if;
  v_checks := v_checks + 3;

  ---------------------------------------------------------------- Removing an account still works
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  if not exists (select 1 from public.player_progress where user_id = u[6]) then raise exception 'FAIL: u6 has no progress row'; end if;
  perform public.admin_remove_account(u[6]);
  if exists (select 1 from public.player_progress where user_id = u[6]) then raise exception 'FAIL: progress outlived the account'; end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- The job exists, and no trigger runs any of this
  if not exists (select 1 from cron.job where jobname = 'hsl-progress' and active) then raise exception 'FAIL: no scheduled job'; end if;
  if exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
              where not t.tgisinternal and p.prosrc ~ 'progress_(refresh|tick)|player_xp_lines') then
    raise exception 'FAIL: a trigger recalculates XP (owner decision: scheduled job only)'; end if;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
