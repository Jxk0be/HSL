-- Map veto tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 9));
  v_season uuid;
  v_a uuid; v_b uuid;
  v_hp uuid; v_hj uuid; v_sd uuid;
  v_m uuid; v_m2 uuid; v_m3 uuid; v_m4 uuid; v_f uuid;
  v public.map_vetoes;
  v_cap uuid;
  v_opts text[];
  v_choice text;
  v_text text;
  v_maps jsonb;
  v_n int;
  x uuid;
  i int;
  v_checks int := 0;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'mv' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'mv' || left(id::text, 6) || '#1234567' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[9], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Veto ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  -- Whatever the league has set by now: the default timer, and no real bracket in the way.
  update public.veto_templates set seconds = 60;
  update public.matches set bracket_slot = null where season_id = v_season and bracket_slot is not null;
  update public.seasons set status = 'signups', map_veto_enabled = true where id = v_season;

  -- Our own modes and maps: 6 Hardpoint, 3 Hijack, 6 Search & Destroy.
  update public.game_modes set series_slot = null where series_slot is not null;
  insert into public.game_modes (name, series_slot) values ('T HP ' || left(u[1]::text, 5), 1) returning id into v_hp;
  insert into public.game_modes (name, series_slot) values ('T HJ ' || left(u[1]::text, 5), 2) returning id into v_hj;
  insert into public.game_modes (name, series_slot) values ('T SD ' || left(u[1]::text, 5), 3) returning id into v_sd;
  for i in 1 .. 6 loop
    insert into public.maps (name) values (format('T%s %s', i, left(u[1]::text, 5))) returning id into x;
    insert into public.map_modes (map_id, mode_id) select x, g from unnest(array[v_hp, v_sd]) g;
    if i <= 3 then insert into public.map_modes (map_id, mode_id) values (x, v_hj); end if;
  end loop;

  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Va ' || left(u[1]::text, 5), 'VTA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Vb ' || left(u[1]::text, 5), 'VTB', u[5], 'approved') returning id into v_b;
  insert into public.team_members (team_id, user_id, role)
  select v_a, u[g], 'starter'::public.member_role from generate_series(2, 4) g union all select v_b, u[g], 'starter'::public.member_role from generate_series(6, 8) g;

  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_a, v_b, now() + interval '10 minutes', now() + interval '10 minutes') returning id into v_m;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, v_a, v_b, now() - interval '1 minute', now() - interval '1 minute') returning id into v_m2;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 3, v_a, v_b, now() - interval '2 minutes', now() - interval '2 minutes') returning id into v_m3;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 4, v_a, v_b, now() + interval '5 minutes', now() + interval '5 minutes') returning id into v_m4;
  insert into public.matches (season_id, week, stage, playoff_round, bracket_slot, best_of, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 9, 'playoff', 3, 'F', 7, v_a, v_b, now() - interval '3 minutes', now() - interval '3 minutes') returning id into v_f;

  -- 1. Every default order is valid.
  if exists (select 1 from public.veto_templates where public.veto_template_problem(key, steps) is not null) then
    raise exception 'FAIL: default order: %', (select string_agg(key || ': ' || public.veto_template_problem(key, steps), '; ') from public.veto_templates);
  end if;
  v_checks := v_checks + 1;
  -- 2. Broken ones aren't: no side, a side by the picker, a map picked twice, too small a pool.
  if public.veto_template_problem('bo3_regular', '[{"team":"A","action":"pick","map":1}]') is null
     or public.veto_template_problem('bo3_regular', (select steps || '[{"team":"A","action":"pick","map":1}]' from public.veto_templates where key = 'bo3_regular')) is null
     or public.veto_template_problem('bo3_regular', '[{"team":"A","action":"pick","map":1},{"team":"A","action":"side","map":1}]') not like '%chooses the side'
     or public.veto_template_problem('bo7', (select '[{"team":"A","action":"ban","slot":2},{"team":"B","action":"ban","slot":2}]'::jsonb || steps from public.veto_templates where key = 'bo7')) not like '%needs 4 maps%has 3' then
    raise exception 'FAIL: a broken order passed';
  end if;
  v_checks := v_checks + 1;

  -- 3. One check-in doesn't start it, the second does, with a coin flip.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  perform public.check_in(v_m, u[1:4]);
  if exists (select 1 from public.map_vetoes where match_id = v_m) then raise exception 'FAIL: started after one check-in'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  perform public.check_in(v_m, u[5:8]);
  select * into v from public.map_vetoes where match_id = v_m;
  if v.status is distinct from 'running' or v.position <> 0 or not v.coin_flip or v.step_ends_at is null or jsonb_array_length(v.steps) <> 11
     or jsonb_array_length(v.pool) <> 15 then
    raise exception 'FAIL: veto did not start right: %', to_jsonb(v);
  end if;
  v_checks := v_checks + 1;

  -- 4. Wrong team, a stale turn, a player and direct writes are refused.
  v_cap := case when v.chooser_team_id = v_a then u[5] else u[1] end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.veto_act(v_m, 0, 'A'); raise exception 'FAIL: the other team chose'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  v_cap := case when v.chooser_team_id = v_a then u[1] else u[5] end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  begin perform public.veto_act(v_m, 3, 'A'); raise exception 'FAIL: played another turn'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin perform public.veto_act(v_m, 0, '1'); raise exception 'FAIL: bad choice taken'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  begin perform public.veto_act(v_m, 0, 'A'); raise exception 'FAIL: a player chose'; exception when insufficient_privilege then null; end;
  begin update public.map_vetoes set team_a_id = v_a; raise exception 'FAIL: direct write'; exception when insufficient_privilege then null; end;
  begin perform acted_by from public.map_veto_steps; raise exception 'FAIL: who pressed is readable'; exception when insufficient_privilege then null; end;
  begin perform public.veto_start(v_m); raise exception 'FAIL: player started a veto'; exception when insufficient_privilege then null; end;
  reset role;
  v_checks := v_checks + 1;

  -- 5. Play it through as the two captains, always the first option left.
  for i in 0 .. 11 loop
    select * into v from public.map_vetoes where match_id = v_m;
    if v.position <> i then raise exception 'FAIL: turn % expected, % found', i, v.position; end if;
    v_cap := case when public.veto_turn_team(v) = v_a then u[1] else u[5] end;
    if i = 0 then v_choice := 'B';
    elsif v.steps -> (i - 1) ->> 'action' = 'side' then v_choice := '2';
    else
      select min(p ->> 'map_id') into v_choice from jsonb_array_elements(v.pool) p
       where p ->> 'mode_id' = v.steps -> (i - 1) ->> 'mode_id'
         and not exists (select 1 from public.map_veto_steps d where d.match_id = v_m and d.mode_id::text = p ->> 'mode_id' and d.map_id::text = p ->> 'map_id');
    end if;
    perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
    perform public.veto_act(v_m, i, v_choice);
  end loop;
  select * into v from public.map_vetoes where match_id = v_m;
  if v.status <> 'done' or v.step_ends_at is not null or jsonb_array_length(v.lineup) <> 3 or v.team_a_id = v.chooser_team_id
     or exists (select 1 from jsonb_array_elements(v.lineup) l where l ->> 'team1_id' is distinct from l ->> 'picked_by')
     or (v.lineup -> 0 ->> 'picked_by')::uuid <> v.team_a_id or (v.lineup -> 0 ->> 'mode_id')::uuid <> v_hp
     or (v.lineup -> 2 ->> 'mode_id')::uuid <> v_sd
     or exists (select 1 from public.map_veto_steps where match_id = v_m and auto) then
    raise exception 'FAIL: lineup wrong: %', to_jsonb(v);
  end if;
  v_checks := v_checks + 1;

  -- 6. Reports have to use the lineup.
  update public.matches set scheduled_at = now() - interval '1 minute', default_at = now() - interval '1 minute' where id = v_m;
  select jsonb_agg(jsonb_build_object('mode_id', l -> 'mode_id', 'map_id', l -> 'map_id', 'home_score', 250, 'away_score', 100) order by l ->> 'number')
    into v_maps from jsonb_array_elements(v.lineup) l where (l ->> 'number')::int <= 2;
  begin
    perform public.submit_report_as(u[1], v_m, jsonb_build_object('maps', jsonb_set(v_maps, '{0,map_id}',
      (select to_jsonb(map_id) from public.map_modes where mode_id = v_hp and map_id::text <> v_maps -> 0 ->> 'map_id' limit 1))));
    raise exception 'FAIL: another map was reported';
  exception when sqlstate 'P0001' then if sqlerrm not like 'Map 1 is%' then raise; end if; end;
  perform public.submit_report_as(u[1], v_m, jsonb_build_object('maps', v_maps));
  v_checks := v_checks + 1;

  -- 7. Staff change a map: the lineup and the report that's already in both follow, with an audit line.
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  select map_id::text into v_choice from public.map_modes mm where mode_id = v_hp
     and not exists (select 1 from public.map_veto_steps d where d.match_id = v_m and d.mode_id = v_hp and d.map_id = mm.map_id) limit 1;
  begin perform public.admin_veto(v_m, 'reset', 'test'); raise exception 'FAIL: reset after a report'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin perform public.admin_veto(v_m, 'override', ' ', '{}'); raise exception 'FAIL: no reason'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_veto(v_m, 'override', 'Lobby bug', jsonb_build_object('position', 3, 'choice', v_choice));
  if (select lineup -> 0 ->> 'map_id' from public.map_vetoes where match_id = v_m) <> v_choice
     or (select maps -> 0 ->> 'map_id' from public.report_submissions where match_id = v_m) <> v_choice then
    raise exception 'FAIL: override did not carry over';
  end if;
  select public.audit_summary('admin', 'sam', action, table_name, row_id, old_data, new_data) into v_text
    from public.audit_log where row_id = v_m::text and action = 'veto_override';
  if v_text is null or v_text not like 'Staff sam changed the map veto of match VTA vs VTB (week 1): map 1, %→%. Reason: Lobby bug' then
    raise exception 'FAIL: audit line: %', v_text;
  end if;
  perform public.submit_report_as(u[5], v_m, jsonb_build_object('maps', jsonb_set(v_maps, '{0,map_id}', to_jsonb(v_choice))));
  if (select status from public.matches where id = v_m) <> 'confirmed' then raise exception 'FAIL: matching reports did not confirm'; end if;
  v_checks := v_checks + 1;

  -- 8. Match time with nobody checked in: everything at random. The final (staff call it) doesn't start by itself.
  perform set_config('request.jwt.claims', '', true);
  perform public.veto_tick();
  if (select count(*) from public.map_vetoes where match_id in (v_m2, v_m3) and status = 'done') <> 2
     or exists (select 1 from public.map_veto_steps where match_id = v_m2 and not auto)
     or (select count(distinct l ->> 'map_id') from public.map_vetoes, jsonb_array_elements(lineup) l where match_id = v_m2 and l ->> 'mode_id' = v_hp::text) <> 1 then
    raise exception 'FAIL: the match-time veto is wrong';
  end if;
  if exists (select 1 from public.map_vetoes where match_id in (v_f, v_m4)) then raise exception 'FAIL: started too early'; end if;
  v_checks := v_checks + 1;

  -- 9. One team there: it gets its turns, the other's are random until it checks in.
  delete from public.map_vetoes where match_id = v_m3;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  perform public.check_in(v_m3, u[1:4]);
  perform set_config('request.jwt.claims', '', true);
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m3;
  if v.status <> 'running' or public.veto_turn_team(v) <> v_a or exists (select 1 from public.map_veto_steps where match_id = v_m3 and team_id = v_a) then
    raise exception 'FAIL: the team that checked in is not on the clock: %', to_jsonb(v);
  end if;
  v_n := v.position;
  -- Not out of time yet: a touch does nothing. Out of time: random, then back to Team A's turn.
  if public.veto_touch(v_m3) is null or (select position from public.map_vetoes where match_id = v_m3) <> v_n then raise exception 'FAIL: played early'; end if;
  update public.map_vetoes set step_ends_at = now() - interval '1 second' where match_id = v_m3;
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m3;
  if v.position <= v_n or not (select auto from public.map_veto_steps where match_id = v_m3 and position = v_n) or public.veto_turn_team(v) <> v_a then
    raise exception 'FAIL: a timeout was not played: %', to_jsonb(v);
  end if;
  v_checks := v_checks + 1;

  -- 10. Pause stops the clock, resume restarts it, complete fills in the rest with the given choices.
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  perform public.admin_veto(v_m3, 'pause', 'test');
  perform public.veto_tick();
  begin perform public.veto_act_as(u[1], v_m3, v.position, '1'); raise exception 'FAIL: played while paused'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  if (select paused_seconds from public.map_vetoes where match_id = v_m3) not between 50 and 60 then raise exception 'FAIL: pause lost the clock'; end if;
  perform public.admin_veto(v_m3, 'resume', 'test');
  if (select step_ends_at from public.map_vetoes where match_id = v_m3) < now() + interval '15 seconds' then raise exception 'FAIL: resume'; end if;
  perform public.admin_veto(v_m3, 'complete', 'test', '{"choices": {"11": "1"}}');
  if (select status from public.map_vetoes where match_id = v_m3) <> 'done'
     or (select value || auto::text || by_staff::text from public.map_veto_steps where match_id = v_m3 and position = 11) <> '1falsetrue' then
    raise exception 'FAIL: complete';
  end if;
  v_checks := v_checks + 1;

  -- 11. Staff start the final: the higher seed (home) chooses, both teams get turns, 18 of them.
  perform public.admin_veto(v_f, 'start', 'Called on stream');
  select * into v from public.map_vetoes where match_id = v_f;
  if v.status <> 'running' or v.position <> 0 or v.chooser_team_id <> v_a or v.coin_flip or jsonb_array_length(v.steps) <> 18 then
    raise exception 'FAIL: the final''s veto: %', to_jsonb(v);
  end if;
  perform public.admin_veto(v_f, 'complete', 'test');
  select * into v from public.map_vetoes where match_id = v_f;
  if jsonb_array_length(v.lineup) <> 7
     or (select count(distinct (l ->> 'mode_id') || (l ->> 'map_id')) from jsonb_array_elements(v.lineup) l) <> 7 then
    raise exception 'FAIL: the final''s lineup: %', v.lineup;
  end if;
  v_n := v.version;
  perform public.admin_veto(v_f, 'reset', 'test');
  if (select position || status from public.map_vetoes where match_id = v_f) <> '0running'
     or (select version from public.map_vetoes where match_id = v_f) <= v_n then raise exception 'FAIL: reset'; end if;
  v_checks := v_checks + 1;

  -- 12. Moving the match stops a running veto; new teams drop it.
  update public.matches set scheduled_at = now() + interval '1 day' where id = v_f;
  if exists (select 1 from public.map_vetoes where match_id = v_f) then raise exception 'FAIL: a moved match kept its veto'; end if;
  update public.matches set home_team_id = v_b, away_team_id = v_a where id = v_m2;
  if exists (select 1 from public.map_vetoes where match_id = v_m2) then raise exception 'FAIL: a re-paired match kept its veto'; end if;
  v_checks := v_checks + 1;

  -- 13. Staff on a team are recused.
  insert into public.staff_roles (user_id, role) values (u[2], 'admin');
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  begin perform public.admin_veto(v_m4, 'start', 'test'); raise exception 'FAIL: not recused'; exception when insufficient_privilege then null; end;
  v_checks := v_checks + 1;

  -- 14. A season with the veto off (Season 1), or a pool that's too small, changes nothing about check-in.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  update public.map_modes set in_veto_pool = false where mode_id = v_hj;
  perform public.check_in(v_m4, u[1:4]);
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  perform public.check_in(v_m4, u[5:8]);
  if exists (select 1 from public.map_vetoes where match_id = v_m4) or public.veto_problem(v_m4) not like '%needs 2 maps%has 0' then
    raise exception 'FAIL: small pool: %', public.veto_problem(v_m4);
  end if;
  update public.map_modes set in_veto_pool = true where mode_id = v_hj;
  update public.seasons set map_veto_enabled = false where id = v_season;
  update public.matches set scheduled_at = now() - interval '1 minute' where id = v_m4;
  perform public.veto_tick();
  if exists (select 1 from public.map_vetoes where match_id = v_m4) then raise exception 'FAIL: ran with the veto off'; end if;
  v_checks := v_checks + 1;

  -- 15. Saving an order: Staff only, checked, audited.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  begin perform public.admin_save_veto_template('bo5', 45, (select steps from public.veto_templates where key = 'bo5')); raise exception 'FAIL: a captain saved an order'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  begin perform public.admin_save_veto_template('bo5', 45, '[]'); raise exception 'FAIL: saved an empty order'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_save_veto_template('bo5', 45, (select steps from public.veto_templates where key = 'bo5'));
  select public.audit_summary('admin', 'sam', action, table_name, row_id, old_data, new_data) into v_text
    from public.audit_log where action = 'veto_order_saved' order by id desc limit 1;
  if v_text not like 'Staff sam changed the map veto for best-of-5 matches (time per turn: % → 45 seconds)' then raise exception 'FAIL: audit: %', v_text; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
