-- The map veto that opens with the match time (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 9)); -- u1-u4 team A, u5-u8 team B, u9 Staff
  v_season uuid; v_a uuid; v_b uuid; v_m uuid; v_m2 uuid; v_m3 uuid; v_m4 uuid; v_fixed uuid; v_past uuid;
  v_hp uuid; v_hj uuid; v_sd uuid;
  v public.map_vetoes;
  w public.map_vetoes;
  v_cap uuid; v_other uuid; v_choice text; v_n int; v_steps jsonb; v_text text;
  c timestamptz; r timestamptz;
  x uuid; i int := 0;
  v_checks int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e14))::bigint::text, 15, '0') || lpad(i::text, 2, '0'), 'full_name', 'ev' || i || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'ev' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[9], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('EV ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null, map_veto_enabled = true where id = v_season;

  -- Our own modes and maps: 6 Hardpoint, 3 Hijack, 6 Search & Destroy.
  update public.game_modes set series_slot = null where series_slot is not null;
  insert into public.game_modes (name, series_slot) values ('E HP ' || left(u[1]::text, 5), 1) returning id into v_hp;
  insert into public.game_modes (name, series_slot) values ('E HJ ' || left(u[1]::text, 5), 2) returning id into v_hj;
  insert into public.game_modes (name, series_slot) values ('E SD ' || left(u[1]::text, 5), 3) returning id into v_sd;
  for i in 1 .. 6 loop
    insert into public.maps (name) values (format('E%s %s', i, left(u[1]::text, 5))) returning id into x;
    insert into public.map_modes (map_id, mode_id) select x, g from unnest(array[v_hp, v_sd]) g;
    if i <= 3 then insert into public.map_modes (map_id, mode_id) values (x, v_hj); end if;
  end loop;

  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'EV A ' || left(gen_random_uuid()::text, 4), 'EVA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'EV B ' || left(gen_random_uuid()::text, 4), 'EVB', u[5], 'approved') returning id into v_b;
  insert into public.team_members (team_id, season_id, user_id, role)
  select v_a, v_season, u[g], 'starter'::public.member_role from generate_series(2, 4) g union all select v_b, v_season, u[g], 'starter'::public.member_role from generate_series(6, 8) g;
  insert into public.matches (season_id, week, stage, best_of, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by, schedule_by)
  values (v_season, 1, 'regular', 5, v_a, v_b, now() + interval '5 days', now() + interval '5 days', true, now() + interval '5 days', now() + interval '2 days') returning id into v_m;
  insert into public.matches (season_id, week, stage, best_of, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, 'regular', 5, v_a, v_b, now() + interval '2 days', now() + interval '2 days') returning id into v_fixed;

  -- 1. The deadlines: 8 hours and 30 minutes before; halfway when that's later.
  select * into c, r from public.veto_deadlines('2027-01-10 20:00Z', '2027-01-08 20:00Z');
  if c <> '2027-01-10 12:00Z' or r <> '2027-01-10 19:30Z' then raise exception 'FAIL: deadlines: % %', c, r; end if;
  select * into c, r from public.veto_deadlines('2027-01-10 20:00Z', '2027-01-10 10:00Z');
  if c <> '2027-01-10 15:00Z' or r <> '2027-01-10 19:30Z' then raise exception 'FAIL: short deadlines: % %', c, r; end if;
  select * into c, r from public.veto_deadlines('2027-01-10 20:00Z', '2027-01-10 19:20Z');
  if c <> '2027-01-10 19:40Z' or r <> c then raise exception 'FAIL: last-minute deadlines: % %', c, r; end if;
  v_checks := v_checks + 1;

  -- 2. The order: the last Hijack map is set by itself, which needs exactly 3 maps and nothing after it.
  select steps into v_steps from public.veto_templates where key = 'bo5_regular';
  if public.veto_template_problem('bo5_regular', v_steps) is not null then raise exception 'FAIL: order: %', public.veto_template_problem('bo5_regular', v_steps); end if;
  if public.veto_template_problem('bo5_regular', v_steps || '[{"team":"A","action":"ban","slot":2}]') not like '%already set' then raise exception 'FAIL: a ban after the last map'; end if;
  insert into public.map_modes (map_id, mode_id) select map_id, v_hj from public.map_modes where mode_id = v_hp and map_id not in (select map_id from public.map_modes where mode_id = v_hj) limit 1 returning map_id into x;
  if public.veto_template_problem('bo5_regular', v_steps) not like '%needs exactly 3 maps%has 4%' then raise exception 'FAIL: 4 Hijack maps passed'; end if;
  delete from public.map_modes where map_id = x and mode_id = v_hj;
  v_checks := v_checks + 1;

  -- 3. No time, no veto. With a time it opens days ahead, with nobody checked in. A fixed-time match waits.
  perform public.veto_tick();
  if exists (select 1 from public.map_vetoes where match_id in (v_m, v_fixed)) then raise exception 'FAIL: opened without a time'; end if;
  update public.matches set scheduled_at = now() + interval '3 days', time_tbd = false where id = v_m;
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m;
  if v.status is distinct from 'running' or v.position <> 0 or not v.coin_flip or v.template <> 'bo5_regular' or jsonb_array_length(v.steps) <> 16
     or v.cutoff_at <> now() + interval '64 hours' or v.random_at <> now() + interval '71 hours 30 minutes' or v.step_ends_at <> v.cutoff_at
     or v.turn_started_at <> now() then
    raise exception 'FAIL: opened wrong: %', to_jsonb(v);
  end if;
  if exists (select 1 from public.map_vetoes where match_id = v_fixed) then raise exception 'FAIL: a fixed-time match opened early'; end if;
  v_checks := v_checks + 1;

  -- 4. Turns: only the team on turn, its time is counted, the deadline doesn't move.
  v_cap := case when v.chooser_team_id = v_a then u[1] else u[5] end;
  v_other := case when v.chooser_team_id = v_a then u[5] else u[1] end;
  begin perform public.veto_act_as(v_other, v_m, 0, 'A'); raise exception 'FAIL: the other team chose'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  update public.map_vetoes set turn_started_at = now() - interval '2 hours' where match_id = v_m;
  perform public.veto_act_as(v_cap, v_m, 0, 'A');
  select * into v from public.map_vetoes where match_id = v_m;
  if v.position <> 1 or v.team_a_id <> v.chooser_team_id or v.turn_started_at <> now() or v.step_ends_at <> v.cutoff_at
     or (case when v.chooser_team_id = v_a then v.home_seconds else v.away_seconds end) <> 7200
     or (case when v.chooser_team_id = v_a then v.away_seconds else v.home_seconds end) <> 0 then
    raise exception 'FAIL: turn time: %', to_jsonb(v);
  end if;
  v_checks := v_checks + 1;

  -- 5. Moving the match keeps it; the deadlines follow. Under 16 hours: halfway.
  update public.matches set scheduled_at = now() + interval '10 hours' where id = v_m;
  select * into v from public.map_vetoes where match_id = v_m;
  if v.position is distinct from 1 or v.cutoff_at <> now() + interval '5 hours' or v.step_ends_at <> v.cutoff_at or v.random_at <> now() + interval '9 hours 30 minutes' then
    raise exception 'FAIL: the moved veto: %', to_jsonb(v);
  end if;
  v_checks := v_checks + 1;

  -- 6. Played through: 5 maps, the third set by itself and picked by nobody, sides right.
  while v.status = 'running' loop
    v_cap := case when public.veto_turn_team(v) = v_a then u[1] else u[5] end;
    if v.steps -> (v.position - 1) ->> 'action' = 'side' then v_choice := '2';
    else select min(p ->> 'map_id') into v_choice from jsonb_array_elements(v.pool) p
          where p ->> 'mode_id' = v.steps -> (v.position - 1) ->> 'mode_id'
            and not exists (select 1 from public.map_veto_steps d where d.match_id = v_m and d.mode_id::text = p ->> 'mode_id' and d.map_id::text = p ->> 'map_id');
    end if;
    perform public.veto_act_as(v_cap, v_m, v.position, v_choice);
    select * into v from public.map_vetoes where match_id = v_m;
  end loop;
  if jsonb_array_length(v.lineup) <> 5 or v.lineup -> 2 ->> 'picked_by' is not null or (v.lineup -> 2 ->> 'mode_id')::uuid <> v_hj
     or (v.lineup -> 2 ->> 'team1_id')::uuid <> v.team_a_id -- Team B took Team 2 there
     or (v.lineup -> 0 ->> 'team1_id') <> (v.lineup -> 0 ->> 'picked_by')
     or v.turn_started_at is not null or v.control_team_id is not null
     or exists (select 1 from public.map_veto_steps where match_id = v_m and (auto or (team_id is null) <> (action = 'last'))) then
    raise exception 'FAIL: lineup: % %', to_jsonb(v), (select jsonb_agg(to_jsonb(s)) from public.map_veto_steps s where match_id = v_m);
  end if;
  update public.matches set scheduled_at = now() + interval '1 day' where id = v_m;
  if (select version from public.map_vetoes where match_id = v_m) is distinct from v.version then raise exception 'FAIL: a move touched a finished veto'; end if;
  v_checks := v_checks + 1;

  -- 7. Once both teams have played, the better one chooses.
  insert into public.matches (season_id, week, stage, best_of, home_team_id, away_team_id, default_at, scheduled_at, status, forfeit_team_id, winner_team_id)
  values (v_season, 1, 'regular', 5, v_a, v_b, now() - interval '7 days', now() - interval '7 days', 'forfeit', v_a, v_b) returning id into v_past;
  insert into public.matches (season_id, week, stage, best_of, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by, schedule_by)
  values (v_season, 3, 'regular', 5, v_a, v_b, now() + interval '2 days', now() + interval '2 days', false, now() + interval '5 days', now() + interval '2 days') returning id into v_m2;
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m2;
  if v.coin_flip is distinct from false or v.chooser_team_id <> v_b then raise exception 'FAIL: the higher seed does not choose: %', to_jsonb(v); end if;
  v_checks := v_checks + 1;

  -- 8. The cutoff on turn 8 (Team A bans S&D): B used more time in all, so A chooses the rest and no ban is left.
  perform public.veto_act_as(u[5], v_m2, 0, 'B'); -- A is Team A
  for i in 1 .. 7 loop
    select * into v from public.map_vetoes where match_id = v_m2;
    select case when v.steps -> (i - 1) ->> 'action' = 'side' then '1' else (select min(p ->> 'map_id') from jsonb_array_elements(v.pool) p
          where p ->> 'mode_id' = v.steps -> (i - 1) ->> 'mode_id'
            and not exists (select 1 from public.map_veto_steps d where d.match_id = v_m2 and d.mode_id::text = p ->> 'mode_id' and d.map_id::text = p ->> 'map_id')) end into v_choice;
    perform public.veto_act_as(case when public.veto_turn_team(v) = v_a then u[1] else u[5] end, v_m2, i, v_choice);
  end loop;
  update public.map_vetoes set home_seconds = 100, away_seconds = 9000, turn_started_at = now() - interval '1 hour',
         cutoff_at = now(), step_ends_at = now() where match_id = v_m2;
  begin perform public.veto_act_as(u[1], v_m2, 8, 'x'); raise exception 'FAIL: played after the cutoff'; exception when sqlstate 'P0001' then if sqlerrm not like 'That turn%' then raise; end if; end;
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m2;
  if v.control_team_id is distinct from v_a or v.position <> 9 or v.step_ends_at <> v.random_at or v.home_seconds <> 3700 or v.away_seconds <> 9000
     or exists (select 1 from jsonb_array_elements(v.steps) with ordinality t(e, n) where n > 8 and e ->> 'action' in ('ban', 'last'))
     or jsonb_array_length(v.steps) <> 14
     or (select action || team_id from public.map_veto_steps where match_id = v_m2 and position = 8) <> 'control' || v_a then
    raise exception 'FAIL: the cutoff: %', to_jsonb(v);
  end if;
  begin perform public.veto_act_as(u[5], v_m2, 9, '1'); raise exception 'FAIL: the stalling team played on'; exception when sqlstate 'P0001' then if sqlerrm not like 'It''s the other%' then raise; end if; end;
  -- Moving it now changes only when the rest becomes random.
  update public.matches set scheduled_at = now() + interval '3 days' where id = v_m2;
  select * into w from public.map_vetoes where match_id = v_m2;
  if w.control_team_id <> v_a or w.cutoff_at <> v.cutoff_at or w.random_at <> now() + interval '71 hours 30 minutes' or w.step_ends_at <> w.random_at then
    raise exception 'FAIL: moved after the cutoff: %', to_jsonb(w);
  end if;
  -- A used map can't come back; A picks everything, sides too.
  select map_id::text into v_choice from public.map_veto_steps where match_id = v_m2 and action = 'ban' and mode_id = v_sd;
  begin perform public.veto_act_as(u[1], v_m2, 9, v_choice); raise exception 'FAIL: a banned map was picked'; exception when sqlstate 'P0001' then if sqlerrm not like 'That map%' then raise; end if; end;
  v := w;
  while v.status = 'running' loop
    select case when v.steps -> (v.position - 1) ->> 'action' = 'side' then '2' else (select min(p ->> 'map_id') from jsonb_array_elements(v.pool) p
          where p ->> 'mode_id' = v.steps -> (v.position - 1) ->> 'mode_id'
            and not exists (select 1 from public.map_veto_steps d where d.match_id = v_m2 and d.mode_id::text = p ->> 'mode_id' and d.map_id::text = p ->> 'map_id')) end into v_choice;
    perform public.veto_act_as(u[1], v_m2, v.position, v_choice);
    select * into v from public.map_vetoes where match_id = v_m2;
  end loop;
  if jsonb_array_length(v.lineup) <> 5 or v.home_seconds <> 3700
     or (select count(*) from jsonb_array_elements(v.lineup) l where l ->> 'number' in ('2', '3', '5') and (l ->> 'picked_by')::uuid = v_a and (l ->> 'team1_id')::uuid = v_b) <> 3
     or (select count(distinct (l ->> 'mode_id') || (l ->> 'map_id')) from jsonb_array_elements(v.lineup) l) <> 5 then
    raise exception 'FAIL: the lineup after the cutoff: %', v.lineup;
  end if;
  v_checks := v_checks + 3;

  -- 9. A tie goes against the team on turn, also when it never chose Team A or B.
  insert into public.matches (season_id, week, stage, best_of, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by, schedule_by)
  values (v_season, 4, 'regular', 5, v_a, v_b, now() + interval '4 days', now() + interval '4 days', false, now() + interval '5 days', now() + interval '2 days') returning id into v_m3;
  perform public.veto_tick();
  update public.map_vetoes set step_ends_at = now(), cutoff_at = now() where match_id = v_m3;
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m3;
  if v.control_team_id is distinct from v_a or v.team_a_id <> v_a or v.position <> 1 or jsonb_array_length(v.steps) <> 10 then raise exception 'FAIL: the tie: %', to_jsonb(v); end if;
  -- 30 minutes before the match everything left is random.
  update public.map_vetoes set step_ends_at = now(), random_at = now() where match_id = v_m3;
  perform public.veto_tick();
  select * into v from public.map_vetoes where match_id = v_m3;
  if v.status <> 'done' or jsonb_array_length(v.lineup) <> 5 or (select count(*) from public.map_veto_steps where match_id = v_m3 and auto) <> 10 then raise exception 'FAIL: the random rest: %', to_jsonb(v); end if;
  v_checks := v_checks + 2;

  -- 10. New teams start over. A settled match stops a running veto.
  update public.matches set home_team_id = v_b, away_team_id = v_a where id = v_m3;
  if exists (select 1 from public.map_vetoes where match_id = v_m3) then raise exception 'FAIL: new teams kept the veto'; end if;
  perform public.veto_tick();
  if not exists (select 1 from public.map_vetoes where match_id = v_m3 and status = 'running') then raise exception 'FAIL: no veto for the new teams'; end if;
  v_checks := v_checks + 1;

  -- 11. Staff: a pause stops both teams' time and is given back; a reset opens a new early veto.
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  update public.map_vetoes set turn_started_at = now() - interval '10 minutes' where match_id = v_m3;
  select * into v from public.map_vetoes where match_id = v_m3;
  perform public.admin_veto(v_m3, 'pause', 'test');
  select * into w from public.map_vetoes where match_id = v_m3;
  if w.home_seconds + w.away_seconds <> 600 or w.turn_started_at is not null or w.step_ends_at is not null then raise exception 'FAIL: pause: %', to_jsonb(w); end if;
  update public.map_vetoes set paused_at = now() - interval '3 hours' where match_id = v_m3;
  perform public.admin_veto(v_m3, 'resume', 'test');
  select * into w from public.map_vetoes where match_id = v_m3;
  if w.paused_at is not null or w.turn_started_at <> now() or w.cutoff_at <> v.cutoff_at + interval '3 hours' or w.step_ends_at <> w.cutoff_at then raise exception 'FAIL: resume: %', to_jsonb(w); end if;
  perform public.admin_veto(v_m3, 'complete', 'test', '{}');
  if (select status from public.map_vetoes where match_id = v_m3) <> 'done'
     or (select by_staff or auto from public.map_veto_steps where match_id = v_m3 and action = 'last') then raise exception 'FAIL: complete'; end if;
  -- The last map can be changed like a pick.
  select position into v_n from public.map_veto_steps where match_id = v_m3 and action = 'last';
  begin perform public.admin_veto(v_m3, 'override', 'test', jsonb_build_object('position', v_n, 'choice', gen_random_uuid())); raise exception 'FAIL: unknown map'; exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  select map_id::text into v_choice from public.map_veto_steps where match_id = v_m3 and action = 'ban' and mode_id = v_hj limit 1;
  perform public.admin_veto(v_m3, 'override', 'test', jsonb_build_object('position', v_n, 'choice', v_choice));
  if (select lineup -> 2 ->> 'map_id' from public.map_vetoes where match_id = v_m3) <> v_choice then raise exception 'FAIL: override of the last map'; end if;
  perform public.admin_veto(v_m3, 'reset', 'test');
  if (select cutoff_at from public.map_vetoes where match_id = v_m3) is null then raise exception 'FAIL: the reset is not early'; end if;
  -- In the last hour a reset is played now, with a clock per turn.
  update public.matches set scheduled_at = now() + interval '20 minutes' where id = v_m3;
  perform public.admin_veto(v_m3, 'reset', 'test');
  select * into v from public.map_vetoes where match_id = v_m3;
  if v.cutoff_at is not null or v.step_ends_at > now() + interval '5 minutes' then raise exception 'FAIL: the late reset: %', to_jsonb(v); end if;
  update public.matches set status = 'forfeit', forfeit_team_id = v_a, winner_team_id = v_b where id = v_m3;
  if exists (select 1 from public.map_vetoes where match_id = v_m3) then raise exception 'FAIL: a settled match kept a running veto'; end if;
  v_checks := v_checks + 4;

  -- 12. The engine isn't callable, and who pressed stays private.
  set local role authenticated;
  begin perform public.veto_pass_control(v_m2); raise exception 'FAIL: a user passed control'; exception when insufficient_privilege then null; end;
  begin perform public.veto_deadlines(now(), now()); raise exception 'FAIL: deadlines callable'; exception when insufficient_privilege then null; end;
  perform home_seconds, away_seconds, cutoff_at, control_team_id from public.map_vetoes where match_id = v_m2;
  reset role;
  perform public.admin_save_veto_template('bo5_regular', 45, v_steps);
  select public.audit_summary('admin', 'sam', action, table_name, row_id, old_data, new_data) into v_text from public.audit_log where action = 'veto_order_saved' order by id desc limit 1;
  if v_text not like '%best-of-5 regular season matches%' then raise exception 'FAIL: audit: %', v_text; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
