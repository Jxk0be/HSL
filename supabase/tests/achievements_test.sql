-- Achievement tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Only this test's achievements are active, so counts and XP don't depend on the real list.
create function pg_temp.ach(p_metric text, p_target numeric, p_rarity text default 'common', p_mode uuid default null, p_season uuid default null)
returns uuid language sql as $$
  insert into public.achievements (name, description, metric, target, rarity, mode_id, season_id)
  values (left(p_metric || ' ' || gen_random_uuid(), 40), 'Test goal', p_metric, p_target, p_rarity, p_mode, p_season) returning id;
$$;
create function pg_temp.val(p_user uuid, p_ach uuid) returns numeric language sql as $$
  select progress from public.player_achievements where user_id = p_user and achievement_id = p_ach;
$$;
create function pg_temp.has(p_user uuid, p_ach uuid) returns boolean language sql as $$
  select exists (select 1 from public.player_achievements where user_id = p_user and achievement_id = p_ach and unlocked_at is not null);
$$;

do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 6));
  -- u1 plays for A, u2 for B, u3 plays 8s, u4 Staff and caster, u5 plain player, u6 Admin
  v_season uuid; v_a uuid; v_b uuid; v_hp uuid; v_sd uuid; v_map uuid;
  v_m uuid[] := '{}';
  x uuid; i int; n int;
  a_maps uuid; a_mapwins uuid; a_wins uuid; a_kills uuid; a_mvps uuid; a_sweeps uuid; a_seasons uuid; a_champ uuid;
  a_hp uuid; a_sd uuid; a_kd uuid; a_streak uuid; a_eg uuid; a_ew uuid; a_es uuid; a_elo uuid; a_cast uuid; a_sheet uuid; a_hand uuid;
  v_xp int; v_audit bigint; v_msg text;
  c record;
  v_checks int := 0;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'ac' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', platform = 'pc', activision_id = 'ac' || left(id::text, 6) || '#1234567' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[4], 'admin'), (u[6], 'owner');
  update public.achievements set active = false;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('AC ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'AC A ' || left(gen_random_uuid()::text, 4), 'ACA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'AC B ' || left(gen_random_uuid()::text, 4), 'ACB', u[2], 'approved') returning id into v_b;
  insert into public.game_modes (name) values ('AC HP ' || gen_random_uuid()) returning id into v_hp;
  insert into public.game_modes (name) values ('AC SD ' || gen_random_uuid()) returning id into v_sd;
  insert into public.maps (name) values ('AC ' || gen_random_uuid()) returning id into v_map;

  a_maps := pg_temp.ach('maps_played', 8); a_mapwins := pg_temp.ach('map_wins', 5000); a_wins := pg_temp.ach('match_wins', 3);
  a_kills := pg_temp.ach('kills', 100); a_mvps := pg_temp.ach('mvps', 3); a_sweeps := pg_temp.ach('sweeps', 2);
  a_seasons := pg_temp.ach('seasons_played', 1); a_champ := pg_temp.ach('championships', 1, 'legendary', null, v_season);
  a_hp := pg_temp.ach('kills_in_map', 30, 'rare', v_hp); a_sd := pg_temp.ach('kills_in_map', 10, 'epic', v_sd);
  a_kd := pg_temp.ach('kd_in_map', 2); a_streak := pg_temp.ach('match_win_streak', 2);
  a_eg := pg_temp.ach('eights_games', 11); a_ew := pg_temp.ach('eights_wins', 9); a_es := pg_temp.ach('eights_win_streak', 6);
  a_elo := pg_temp.ach('eights_peak_elo', 1100);
  a_cast := pg_temp.ach('matches_cast', 1); a_sheet := pg_temp.ach('stat_sheets', 1); a_hand := pg_temp.ach('manual', 1, 'rare');

  -- Four matches, A home. A wins 2–0, wins 2–1, loses 0–2, wins 2–0: streak 2, 2 sweeps, 3 wins.
  for i in 1..4 loop
    insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id, broadcast_by, broadcast_started_at)
    values (v_season, 1, v_a, v_b, now() - (10 - i) * interval '1 day', now() - (10 - i) * interval '1 day', 'confirmed',
            (array[2, 2, 0, 2])[i], (array[0, 1, 2, 0])[i], case when i = 3 then v_b else v_a end,
            case when i = 1 then u[4] end, case when i = 1 then now() end) returning id into x;
    v_m := v_m || x;
    for n in 1..2 loop
      insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id)
      values (x, n, case n when 1 then v_hp else v_sd end, v_map, case when i = 3 then 1 else 6 end, case when i = 3 then 6 else 1 end, case when i = 3 then v_b else v_a end);
      -- u1: 29 then 9 kills each match on 15 deaths a map; u2: 5 and 5 on 20.
      insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
      select x, n, case when id = u[1] then v_a else v_b end, discord_id, id,
             case when id = u[2] then 5 when n = 1 then 29 else 9 end, case when id = u[2] then 20 else 15 end
        from public.profiles where id in (u[1], u[2]);
    end loop;
  end loop;
  insert into public.caster_stat_sheets (match_id, entered_by) values (v_m[1], u[4]);
  -- 8s for u3: WWWWWW L WWW L W. Elo peaks at 1150 and ends lower.
  for i in 1..12 loop
    insert into public.eights_matches (number, status, winner, mode_name, map_name, resolved_at) overriding system value
    values (999700 + i, 'confirmed', case when i in (7, 11) then 'b' else 'a' end, 'Hardpoint', 'Test Map', now()) returning id into x;
    insert into public.eights_players (match_id, user_id, team) values (x, u[3], 'a');
    update public.eights_matches set rated_at = now() - (20 - i) * interval '1 hour' where id = x;
    update public.eights_players set rating_before = 1000, rating_change = case i when 6 then 150 else 20 end where match_id = x;
  end loop;

  perform public.progress_refresh();

  ---------------------------------------------------------------- Every metric
  if (pg_temp.val(u[1], a_maps), pg_temp.val(u[1], a_mapwins), pg_temp.val(u[1], a_wins), pg_temp.val(u[1], a_kills)) is distinct from (8::numeric, 6::numeric, 3::numeric, 152::numeric) then
    raise exception 'FAIL: totals % % % %', pg_temp.val(u[1], a_maps), pg_temp.val(u[1], a_mapwins), pg_temp.val(u[1], a_wins), pg_temp.val(u[1], a_kills); end if;
  if (pg_temp.val(u[1], a_mvps), pg_temp.val(u[1], a_sweeps), pg_temp.val(u[1], a_seasons), pg_temp.val(u[1], a_streak)) is distinct from (4::numeric, 2::numeric, 1::numeric, 2::numeric) then
    raise exception 'FAIL: mvps/sweeps/seasons/streak % % % %', pg_temp.val(u[1], a_mvps), pg_temp.val(u[1], a_sweeps), pg_temp.val(u[1], a_seasons), pg_temp.val(u[1], a_streak); end if;
  -- The mode filter: 29 in "HP", 9 in "SD". K/D: 29/15 = 1.93; the 9-kill maps are too small to count.
  if (pg_temp.val(u[1], a_hp), pg_temp.val(u[1], a_sd), pg_temp.val(u[1], a_kd)) is distinct from (29::numeric, 9::numeric, 1.93) then
    raise exception 'FAIL: bests % % %', pg_temp.val(u[1], a_hp), pg_temp.val(u[1], a_sd), pg_temp.val(u[1], a_kd); end if;
  if pg_temp.val(u[2], a_kd) is not null then raise exception 'FAIL: K/D counted under 10 kills'; end if;
  if (pg_temp.val(u[3], a_eg), pg_temp.val(u[3], a_ew), pg_temp.val(u[3], a_es), pg_temp.val(u[3], a_elo)) is distinct from (12::numeric, 10::numeric, 6::numeric, 1150::numeric) then
    raise exception 'FAIL: 8s % % % %', pg_temp.val(u[3], a_eg), pg_temp.val(u[3], a_ew), pg_temp.val(u[3], a_es), pg_temp.val(u[3], a_elo); end if;
  if (pg_temp.val(u[4], a_cast), pg_temp.val(u[4], a_sheet)) is distinct from (1::numeric, 1::numeric) then raise exception 'FAIL: caster counts'; end if;
  if pg_temp.val(u[1], a_champ) is not null then raise exception 'FAIL: champion too early'; end if;
  v_checks := v_checks + 7;

  ---------------------------------------------------------------- Unlocks and their XP
  if not pg_temp.has(u[1], a_maps) or pg_temp.has(u[1], a_mapwins) or pg_temp.has(u[1], a_hp) or pg_temp.has(u[1], a_kd) or not pg_temp.has(u[1], a_streak) then
    raise exception 'FAIL: unlocked the wrong ones'; end if;
  -- u1 holds 7 Common: maps, wins, kills, mvps, sweeps, seasons, streak.
  select sources -> 'achievement_common' as s, xp into c from public.player_progress where user_id = u[1];
  if (c.s ->> 'count')::int is distinct from 7 or (c.s ->> 'points')::int <> 7 * (select points from public.xp_rules where key = 'achievement_common') then
    raise exception 'FAIL: achievement XP %', to_jsonb(c); end if;
  -- First pass: already seen, so nobody gets a pile of messages.
  if exists (select 1 from public.player_achievements where user_id = any (u) and unlocked_at is not null and seen_at is null) then
    raise exception 'FAIL: the first pass left unseen unlocks'; end if;
  if public.progress_refresh() <> 0 then raise exception 'FAIL: a second pass changed something'; end if;
  v_checks := v_checks + 4;

  -- Earned later: not seen yet. Then the record is corrected and it locks again, with its XP and pin.
  update public.caster_map_stats set kills = 31 where match_id = v_m[4] and map_number = 1 and user_id = u[1];
  perform public.progress_refresh();
  if not pg_temp.has(u[1], a_hp) or not pg_temp.has(u[1], a_kd) then raise exception 'FAIL: 31 kills (2.06 K/D) should unlock both'; end if;
  if (select seen_at from public.player_achievements where user_id = u[1] and achievement_id = a_hp) is not null then raise exception 'FAIL: a new unlock is marked seen'; end if;
  select xp into v_xp from public.player_progress where user_id = u[1];
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.set_pinned_achievements(array[a_hp, a_maps]);
  perform public.take_unlock_news();
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.caster_map_stats set kills = 29 where match_id = v_m[4] and map_number = 1 and user_id = u[1];
  perform public.progress_refresh();
  select unlocked_at, pinned_position, seen_at, progress into c from public.player_achievements where user_id = u[1] and achievement_id = a_hp;
  if c.unlocked_at is not null or c.pinned_position is not null or c.progress <> 29 or c.seen_at is null then raise exception 'FAIL: relock %', to_jsonb(c); end if;
  if v_xp - (select xp from public.player_progress where user_id = u[1]) <> (select sum(points) from public.xp_rules where key in ('achievement_rare', 'achievement_common')) then
    raise exception 'FAIL: relocking should take its XP back'; end if;
  v_checks := v_checks + 4;

  -- Not counting a whole match takes the win and the cast back too.
  update public.matches set counted = false where id = v_m[1];
  perform public.progress_refresh();
  if pg_temp.has(u[1], a_wins) or pg_temp.has(u[1], a_maps) or pg_temp.val(u[1], a_streak) <> 1 or pg_temp.has(u[4], a_cast) or pg_temp.val(u[4], a_cast) <> 0 then
    raise exception 'FAIL: a not-counted match still counts'; end if;
  update public.matches set counted = true where id = v_m[1];
  perform public.progress_refresh();
  if not pg_temp.has(u[1], a_wins) then raise exception 'FAIL: counting it again should unlock again'; end if;
  v_checks := v_checks + 2;

  update public.seasons set champion_team_id = v_a where id = v_season;
  perform public.progress_refresh();
  if not pg_temp.has(u[1], a_champ) or pg_temp.has(u[2], a_champ) then raise exception 'FAIL: champion'; end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Retiring
  update public.achievements set active = false where id = a_wins;
  update public.matches set counted = false where id = v_m[1];
  perform public.progress_refresh();
  if not pg_temp.has(u[1], a_wins) then raise exception 'FAIL: a retired achievement was taken away'; end if;
  if not exists (select 1 from public.achievements_for(u[1]) where id = a_wins) or exists (select 1 from public.achievements_for(u[2]) where id = a_wins) then
    raise exception 'FAIL: retired ones show only to holders'; end if;
  update public.matches set counted = true where id = v_m[1];
  perform public.progress_refresh();
  v_checks := v_checks + 2;

  ---------------------------------------------------------------- Editing rules, as Staff
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.achievements set name = 'Renamed ' || left(gen_random_uuid()::text, 8), description = 'New words', backfilled_at = null where id = a_maps;
  if not found or (select backfilled_at from public.achievements where id = a_maps) is null then raise exception 'FAIL: Staff edit of the text'; end if;
  for i in 1..5 loop
    begin
      case i
        when 1 then update public.achievements set target = 9 where id = a_maps;
        when 2 then update public.achievements set metric = 'map_wins' where id = a_maps;
        when 3 then update public.achievements set mode_id = v_hp where id = a_maps;
        when 4 then update public.achievements set season_id = v_season where id = a_maps;
        when 5 then delete from public.achievements where id = a_maps;
      end case;
      raise exception 'FAIL: edit % allowed on a held achievement', i;
    exception when raise_exception then
      get stacked diagnostics v_msg = message_text;
      if v_msg not like 'Players already have%' then raise; end if;
    end;
  end loop;
  -- Nobody holds these (5,000 is out of reach for real players too): a goal can change, and one can go.
  update public.achievements set target = 6 where id = a_mapwins;
  if (select backfilled_at from public.achievements where id = a_mapwins) is not null then raise exception 'FAIL: a new goal needs a new first pass'; end if;
  reset role;
  perform public.progress_refresh();
  if (select seen_at from public.player_achievements where user_id = u[1] and achievement_id = a_mapwins and unlocked_at is not null) is null then
    raise exception 'FAIL: unlocked by a goal change, so it should count as seen'; end if;
  set local role authenticated;
  delete from public.achievements where id = a_sd;
  if not found then raise exception 'FAIL: deleting an unheld achievement'; end if;
  reset role;
  v_checks := v_checks + 8;

  -- Filters that make no sense, and images from elsewhere, are refused.
  for i in 1..4 loop
    begin
      case i
        when 1 then perform pg_temp.ach('eights_wins', 1, 'common', v_hp);
        when 2 then perform pg_temp.ach('eights_wins', 1, 'common', null, v_season);
        when 3 then perform pg_temp.ach('manual', 5);
        when 4 then update public.achievements set image_url = 'https://example.com/a.webp' where id = a_maps;
      end case;
      raise exception 'FAIL: bad achievement % allowed', i;
    exception when check_violation then null;
    end;
  end loop;
  v_checks := v_checks + 4;

  ---------------------------------------------------------------- Pins, as the player
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.set_pinned_achievements(array[a_streak, a_maps, a_kills, a_mvps, a_sweeps]);
  perform public.set_pinned_achievements(array[a_maps, a_streak]);
  if (select array_agg(id order by pinned_position) from public.achievements_for(u[1]) where pinned_position is not null) is distinct from array[a_maps, a_streak] then
    raise exception 'FAIL: pins or their order'; end if;
  for i in 1..3 loop
    begin
      perform public.set_pinned_achievements(case i when 1 then array[a_streak, a_maps, a_kills, a_mvps, a_sweeps, a_seasons]
                                                    when 2 then array[a_hp] else array[a_maps, a_maps] end);
      raise exception 'FAIL: bad pins % allowed', i;
    exception when raise_exception then
      get stacked diagnostics v_msg = message_text;
      if v_msg like 'FAIL%' then raise; end if;
    end;
  end loop;
  perform public.set_pinned_achievements('{}');
  if exists (select 1 from public.player_achievements where user_id = u[1] and pinned_position is not null) then raise exception 'FAIL: clearing pins'; end if;
  v_checks := v_checks + 5;

  -- A player can't write achievements, unlock anything or use the Staff tools.
  for i in 1..6 loop
    begin
      case i
        when 1 then insert into public.achievements (name, description, metric) values ('Mine', 'Mine', 'manual');
        when 2 then update public.player_achievements set unlocked_at = now() where user_id = u[1];
        when 3 then perform public.admin_grant_achievement(u[1], a_hand, 'me');
        when 4 then perform public.achievements_refresh(null);
        when 5 then perform public.achievement_by_hand(u[1], a_hand, 'me', true);
        when 6 then perform grant_reason from public.player_achievements limit 1;
      end case;
      raise exception 'FAIL: a player could do %', i;
    exception when insufficient_privilege then null;
    end;
  end loop;
  reset role;
  v_checks := v_checks + 6;

  ---------------------------------------------------------------- Preview (Staff only, leaves nothing behind)
  begin
    set local role authenticated;
    perform public.admin_preview_achievement('kills', 1);
    raise exception 'FAIL: a player could preview';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  select count(*) into n from public.achievements;
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  set local role authenticated;
  -- The same goals as a_hp (this test's own mode) and a_kills, counted the same way.
  if public.admin_preview_achievement('kills_in_map', 30, v_hp) is distinct from (select count(*)::int from public.player_achievements where achievement_id = a_hp and unlocked_at is not null)
     or public.admin_preview_achievement('kills', 100) is distinct from (select count(*)::int from public.player_achievements where achievement_id = a_kills and unlocked_at is not null)
     or public.admin_preview_achievement('kills', 100) < 1
     or public.admin_preview_achievement('kills', 9999999) <> 0 or public.admin_preview_achievement('manual', 1) <> 0 then
    raise exception 'FAIL: preview counts'; end if;
  begin
    perform public.admin_preview_achievement('eights_wins', 1, v_hp);
    raise exception 'FAIL: preview of a goal that can''t be saved';
  exception when check_violation then null;
  end;
  reset role;
  if (select count(*) from public.achievements) <> n or exists (select 1 from public.audit_log where id > v_audit and table_name = 'achievements') then
    raise exception 'FAIL: the preview left something behind'; end if;
  v_checks := v_checks + 7;

  ---------------------------------------------------------------- By-hand achievements
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  select xp into v_xp from public.player_progress where user_id = u[5];
  set local role authenticated;
  perform public.admin_grant_achievement(u[5], a_hand, 'Won the launch event (secret note)');
  reset role;
  if not pg_temp.has(u[5], a_hand) or (select xp from public.player_progress where user_id = u[5]) - v_xp <> (select points from public.xp_rules where key = 'achievement_rare') then
    raise exception 'FAIL: grant'; end if;
  if exists (select 1 from public.player_achievements where user_id = u[5] and achievement_id = a_hand and seen_at is not null) then raise exception 'FAIL: a gift should be news'; end if;
  perform public.progress_refresh();
  if not pg_temp.has(u[5], a_hand) then raise exception 'FAIL: the job took a by-hand achievement away'; end if;
  for i in 1..5 loop
    begin
      set local role authenticated;
      case i
        when 1 then perform public.admin_grant_achievement(u[4], a_hand, 'myself');      -- Staff to themselves
        when 2 then perform public.admin_grant_achievement(u[5], a_hand, 'again');       -- already has it
        when 3 then perform public.admin_grant_achievement(u[2], a_hand, '  ');          -- no reason
        when 4 then perform public.admin_grant_achievement(u[2], a_kills, 'not by hand');
        when 5 then perform public.admin_revoke_achievement(u[2], a_hand, 'never had it');
      end case;
      raise exception 'FAIL: bad grant % allowed', i;
    exception when raise_exception or insufficient_privilege then
      get stacked diagnostics v_msg = message_text;
      if v_msg like 'FAIL%' then raise; end if;
    end;
    reset role;
  end loop;
  set local role authenticated;
  perform public.admin_revoke_achievement(u[5], a_hand, 'Wrong player');
  reset role;
  if pg_temp.has(u[5], a_hand) or (select xp from public.player_progress where user_id = u[5]) <> v_xp then raise exception 'FAIL: taking it back'; end if;
  select array_agg(public.audit_summary(a.actor_role, 'jake', a.action, a.table_name, a.row_id, a.old_data, a.new_data) order by a.id) as lines,
         string_agg(coalesce(a.new_data::text, ''), '') as raw into c from public.audit_log a where a.id > v_audit;
  if cardinality(c.lines) is distinct from 2 or c.lines[1] not like 'Staff jake gave the achievement "manual%" to ac%' or c.lines[2] not like 'Staff jake took back the achievement "manual%" from ac%' then
    raise exception 'FAIL: audit lines %', c.lines; end if;
  if c.raw like '%secret%' then raise exception 'FAIL: the reason is in the public log'; end if;
  -- An Admin may give one to themselves (Admins aren't recused).
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_grant_achievement(u[6], a_hand, 'Season 1 original');
  reset role;
  v_checks := v_checks + 12;

  ---------------------------------------------------------------- Logged-out visitors
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  select * into c from public.achievements_for(u[1]) where id = a_kills;
  if c.progress is distinct from 152 or c.unlocked_at is null or c.holders < 1 or c.xp is null then raise exception 'FAIL: anon view %', to_jsonb(c); end if;
  if not exists (select 1 from public.player_achievements where user_id = u[1]) then raise exception 'FAIL: anon can''t read unlocks'; end if;
  for i in 1..3 loop
    begin
      case i when 1 then perform grant_reason from public.player_achievements limit 1;
             when 2 then perform granted_by from public.player_achievements limit 1;
             else perform public.set_pinned_achievements('{}'); end case;
      raise exception 'FAIL: anon could do %', i;
    exception when insufficient_privilege then null;
    end;
  end loop;
  reset role;
  v_checks := v_checks + 5;

  ---------------------------------------------------------------- Still no triggers on league tables
  if exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
              where not t.tgisinternal and p.prosrc ~ 'achievement' and t.tgrelid <> 'public.achievements'::regclass) then
    raise exception 'FAIL: a trigger outside the achievements table touches achievements'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
