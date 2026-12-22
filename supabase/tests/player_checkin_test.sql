-- Players checking in for themselves (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- team A: u1 captain, u2–u4 starters, u5 sub, u6 manager. Team B: u7 captain, u8–u10. u11 Staff on A,
  -- u12 Staff on no team, u13 emergency sub for B, u14 nobody, u15 caster.
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 15));
  d text[];
  v_season uuid; v_a uuid; v_b uuid; v_m uuid; v_old uuid;
  v_at timestamptz := date_trunc('hour', now()) + interval '30 hours';
  v_state jsonb; v_res jsonb;
  v_outbox bigint; v_audit bigint;
  v_n int;
  v_text text;
  x uuid; i int := 0;
  v_checks int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    d := d || ('8' || lpad((floor(random() * 1e14))::bigint::text, 15, '0') || lpad(i::text, 2, '0'));
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', d[i], 'full_name', 'pc' || i || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'pc' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[11], 'admin'), (u[12], 'admin'), (u[15], 'caster');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('PC ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PC A ' || left(gen_random_uuid()::text, 4), 'PCA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PC B ' || left(gen_random_uuid()::text, 4), 'PCB', u[7], 'approved') returning id into v_b;
  insert into public.team_members (team_id, season_id, user_id, role)
  values (v_a, v_season, u[2], 'starter'), (v_a, v_season, u[3], 'starter'), (v_a, v_season, u[4], 'starter'), (v_a, v_season, u[5], 'sub'),
         (v_a, v_season, u[11], 'sub'), (v_a, v_season, u[6], 'manager'),
         (v_b, v_season, u[8], 'starter'), (v_b, v_season, u[9], 'starter'), (v_b, v_season, u[10], 'starter');
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by, schedule_by)
  values (v_season, 1, 'regular', v_a, v_b, now() + interval '4 days', now() + interval '4 days', true, now() + interval '4 days', now() + interval '2 days')
  returning id into v_m;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, v_a, v_b, now() + interval '10 minutes', now() + interval '10 minutes') returning id into v_old;
  perform set_config('hal.internal', '', true);

  -- 1. Opens with the match time, not before; nothing to see until then.
  begin
    perform public.player_check_in_as(u[1], v_m, true);
    raise exception 'FAIL: checked in with no time';
  exception when others then
    if sqlerrm not like 'Check-in opens once%' then raise exception 'FAIL: no time: %', sqlerrm; end if;
  end;
  if public.checkin_state(v_m) is not null or public.checkin_state(v_old) is not null then raise exception 'FAIL: state without player check-in'; end if;
  update public.matches set scheduled_at = v_at, time_tbd = false where id = v_m;
  v_checks := v_checks + 2;

  -- 2. Players check in for themselves, once, and can take it back. Days ahead is fine.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_res := public.player_check_in(v_m, true);
  v_res := public.player_check_in(v_m, true);
  if v_res <> jsonb_build_object('checked_in', true, 'team_id', v_a, 'count', 1) then raise exception 'FAIL: first check-in: %', v_res; end if;
  v_res := public.player_check_in(v_m, false);
  if (v_res ->> 'count')::int <> 0 then raise exception 'FAIL: not taken back: %', v_res; end if;
  perform public.player_check_in(v_m, true);
  -- The captain's old way, a direct write and other functions are closed.
  begin
    perform public.check_in(v_m, array[u[1], u[2], u[3], u[4]]);
    raise exception 'FAIL: the captain checked the team in';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    insert into public.player_checkins (match_id, user_id, team_id) values (v_m, u[2], v_a);
    raise exception 'FAIL: direct insert allowed';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.player_check_in_as(u[2], v_m, true);
    raise exception 'FAIL: checked in someone else';
  exception when insufficient_privilege then null;
  end;
  reset role;
  begin
    insert into public.checkins (match_id, team_id, captain_id, player_ids) values (v_m, v_a, u[1], array[u[1], u[2], u[3], u[4]]);
    raise exception 'FAIL: old check-in row allowed';
  exception when sqlstate 'P0001' then
    if sqlerrm not like 'Every player checks in%' then raise; end if;
  end;
  v_checks := v_checks + 6;

  -- 3. Not the manager, a banned player, one marked out, or someone on neither team.
  foreach x in array array[u[6], u[14]] loop
    begin
      perform public.player_check_in_as(x, v_m, true);
      raise exception 'FAIL: the manager or a stranger checked in';
    exception when others then
      if sqlerrm like 'FAIL%' then raise; end if;
    end;
  end loop;
  perform set_config('hal.internal', 'on', true);
  insert into public.match_absences (match_id, team_id, user_id, created_by) values (v_m, v_a, u[2], u[1]);
  update public.profiles set banned_until = now() + interval '1 day' where id = u[3];
  perform set_config('hal.internal', '', true);
  foreach x in array array[u[2], u[3]] loop
    begin
      perform public.player_check_in_as(x, v_m, true);
      raise exception 'FAIL: a banned or marked out player checked in';
    exception when others then
      if sqlerrm like 'FAIL%' then raise; end if;
    end;
  end loop;
  perform set_config('hal.internal', 'on', true);
  delete from public.match_absences where match_id = v_m;
  update public.profiles set banned_until = null where id = u[3];
  perform set_config('hal.internal', '', true);
  v_checks := v_checks + 4;

  -- 4. Four make a team ready; the whole roster can check in.
  perform public.player_check_in_as(u[k.n], v_m, true, 'discord') from unnest(array[2, 3]) k(n);
  if public.team_checked_in(v_m, v_a) then raise exception 'FAIL: ready with 3'; end if;
  perform public.player_check_in_as(u[k.n], v_m, true, 'discord') from unnest(array[4, 5, 11]) k(n);
  if not public.team_checked_in(v_m, v_a) or public.team_checked_in(v_m, v_b) then raise exception 'FAIL: ready is wrong'; end if;
  if (select status from public.matches where id = v_m) <> 'scheduled' then raise exception 'FAIL: the match status changed'; end if;
  v_checks := v_checks + 3;

  -- 5. An approved emergency sub counts without doing anything.
  perform public.player_check_in_as(u[k.n], v_m, true) from unnest(array[7, 8, 9]) k(n);
  perform set_config('hal.internal', 'on', true);
  insert into public.match_absences (match_id, team_id, user_id, created_by) values (v_m, v_b, u[10], u[7]);
  insert into public.roster_requests (type, team_id, user_id, match_id, requested_by) values ('emergency_sub', v_b, u[13], v_m, u[7]) returning id into x;
  perform public.respond_emergency_sub_as(u[13], x, true);
  if public.team_checked_in(v_m, v_b) then raise exception 'FAIL: counted before approval'; end if;
  perform set_config('hal.internal', 'on', true);
  update public.roster_requests set status = 'approved' where id = x;
  perform set_config('hal.internal', '', true);
  if not public.team_checked_in(v_m, v_b) then raise exception 'FAIL: the emergency sub does not count'; end if;
  v_checks := v_checks + 2;

  -- 6. Who can read it: the two teams, casters, Staff.
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_state := public.match_checkin_state(v_m);
  select count(*) into v_n from public.player_checkins where match_id = v_m;
  if v_n <> 9 or not (v_state ->> 'open')::boolean or jsonb_array_length(v_state -> 'may_play') <> 10
     or (select count(*) from jsonb_array_elements(v_state -> 'people') p where (p ->> 'checked_in')::boolean) <> 10 then
    raise exception 'FAIL: state for a player: % rows, %', v_n, v_state;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  if public.match_checkin_state(v_m) is null then raise exception 'FAIL: a caster can''t read it'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[14], 'role', 'authenticated')::text, true);
  select count(*) into v_n from public.player_checkins where match_id = v_m;
  if v_n <> 0 then raise exception 'FAIL: a stranger reads check-ins'; end if;
  begin
    perform public.match_checkin_state(v_m);
    raise exception 'FAIL: a stranger reads the state';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_checks := v_checks + 4;

  -- 7. A new time clears every check-in and starts the reminders over. The approved emergency sub stays in.
  insert into public.bot_events (match_id, team_id, kind) values (v_m, v_a, 'reminder_24h');
  update public.matches set scheduled_at = v_at + interval '1 hour' where id = v_m;
  if exists (select 1 from public.player_checkins where match_id = v_m) or exists (select 1 from public.bot_events where match_id = v_m)
     or (select count(*) from public.match_checked_in(v_m)) <> 1 then
    raise exception 'FAIL: check-ins or reminders survived a new time';
  end if;
  v_checks := v_checks + 1;

  -- 8. Closed at the start: players can't, Staff can with a reason (recused from their own team's match).
  perform set_config('hal.internal', 'on', true);
  update public.matches set scheduled_at = now() - interval '1 minute' where id = v_m;
  insert into public.player_checkins (match_id, user_id, team_id)
  select v_m, u[k.n], case when k.n < 7 then v_a else v_b end from unnest(array[1, 2, 3, 7, 8, 9]) k(n);
  perform set_config('hal.internal', '', true);
  begin
    perform public.player_check_in_as(u[4], v_m, true);
    raise exception 'FAIL: checked in after the start';
  exception when others then
    if sqlerrm not like 'Check-in closed when%' then raise exception 'FAIL: after the start: %', sqlerrm; end if;
  end;
  begin
    perform public.player_check_in_as(u[1], v_m, false);
    raise exception 'FAIL: taken back after the start';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_checkin(v_m, u[4], true, 'late');
    raise exception 'FAIL: recused Staff added a player';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  begin
    perform public.admin_set_checkin(v_m, u[4], true, 'late');
    raise exception 'FAIL: a captain added a player';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[12], 'role', 'authenticated')::text, true);
  begin
    perform public.admin_set_checkin(v_m, u[4], true, ' ');
    raise exception 'FAIL: no reason needed';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  foreach x in array array[u[6], u[14], u[1]] loop
    begin
      perform public.admin_set_checkin(v_m, x, true, 'late');
      raise exception 'FAIL: added the manager, a stranger or someone already in';
    exception when sqlstate 'P0001' then
      if sqlerrm like 'FAIL%' then raise; end if;
    end;
  end loop;
  perform public.admin_set_checkin(v_m, u[4], true, 'Discord was down');
  reset role;
  if not public.team_checked_in(v_m, v_a) then raise exception 'FAIL: the added player does not count'; end if;
  select string_agg(public.audit_summary(a.actor_role::text, 'jo', a.action, a.table_name, a.row_id, a.old_data, a.new_data), ' | ') into v_text
    from public.audit_log a where a.id > v_audit;
  if v_text is null or v_text not like 'Staff jo checked in pc%#1234567 (PCA) for %. Reason: Discord was down' then raise exception 'FAIL: audit line: %', v_text; end if;
  v_checks := v_checks + 10;

  -- 9. The stat sheet names who wasn't checked in, and Staff hear about it until it's settled.
  update public.matches set broadcast_by = u[15] where id = v_m;
  select coalesce(max(id), 0) into v_outbox from public.notifications_outbox;
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_res := public.caster_save_stats(v_m, jsonb_build_object('maps', jsonb_build_array(
    jsonb_build_object('number', 1, 'players', jsonb_build_array(
      jsonb_build_object('key', d[1], 'side', 'home', 'kills', 1, 'deaths', 1), jsonb_build_object('key', d[2], 'side', 'home', 'kills', 1, 'deaths', 1),
      jsonb_build_object('key', d[3], 'side', 'home', 'kills', 1, 'deaths', 1), jsonb_build_object('key', d[5], 'side', 'home', 'kills', 1, 'deaths', 1),
      jsonb_build_object('key', d[7], 'side', 'away', 'kills', 1, 'deaths', 1), jsonb_build_object('key', d[8], 'side', 'away', 'kills', 1, 'deaths', 1),
      jsonb_build_object('key', d[13], 'side', 'away', 'kills', 1, 'deaths', 1),
      jsonb_build_object('key', 'new:walk in', 'name', 'Walk In', 'side', 'away', 'kills', 1, 'deaths', 1))))));
  reset role;
  if jsonb_array_length(v_res -> 'warnings') <> 2 or v_res ->> 'warnings' not like '%Walk In [PCB] wasn''t checked in (map 1)%' then
    raise exception 'FAIL: warnings: %', v_res;
  end if;
  if (select count(*) from public.sheet_unchecked_players(v_m)) <> 2
     or (select count(*) from public.notifications_outbox where id > v_outbox and type = 'sheet_unchecked') <> 1 then
    raise exception 'FAIL: Staff were not told';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[12], 'role', 'authenticated')::text, true);
  perform public.admin_set_checkin(v_m, u[5], true, 'Was there, forgot the button');
  if (select count(*) from public.sheet_unchecked_players(v_m)) <> 1
     or (select count(*) from public.notifications_outbox where id > v_outbox and type = 'sheet_unchecked') <> 2 then
    raise exception 'FAIL: adding the player did not settle it';
  end if;
  v_checks := v_checks + 3;

  -- 10. Older matches keep the captain's check-in.
  begin
    perform public.player_check_in_as(u[1], v_old, true);
    raise exception 'FAIL: player check-in on an older match';
  exception when others then
    if sqlerrm not like '%your captain checks in%' then raise exception 'FAIL: older match: %', sqlerrm; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  perform public.check_in_as(u[1], v_old, array[u[1], u[2], u[3], u[4]]);
  if not public.team_checked_in(v_old, v_a) or public.team_checked_in(v_old, v_b) then raise exception 'FAIL: older check-in'; end if;
  v_checks := v_checks + 2;

  -- 11. The veto waits for the last 15 minutes, then for both teams, then for nobody.
  delete from public.map_vetoes;
  perform set_config('hal.internal', 'on', true);
  delete from public.match_maps where match_id = v_m;
  update public.seasons set map_veto_enabled = true where id = v_season;
  if public.veto_problem(v_m) is null then
    update public.matches set scheduled_at = now() + interval '1 day', status = 'scheduled' where id = v_m;
    perform public.player_check_in_as(u[k.n], v_m, true) from unnest(array[1, 2, 3, 4, 7, 8, 9]) k(n);
    perform public.veto_tick();
    if exists (select 1 from public.map_vetoes where match_id = v_m) then raise exception 'FAIL: the veto started a day early'; end if;
    update public.matches set scheduled_at = now() + interval '10 minutes' where id = v_m;
    perform public.player_check_in_as(u[k.n], v_m, true) from unnest(array[1, 2, 3, 4, 7, 8]) k(n);
    perform public.veto_tick();
    if exists (select 1 from public.map_vetoes where match_id = v_m) then raise exception 'FAIL: the veto started without team B'; end if;
    perform public.player_check_in_as(u[9], v_m, true);
    perform public.veto_tick();
    if not exists (select 1 from public.map_vetoes where match_id = v_m) then raise exception 'FAIL: the veto did not start'; end if;
    v_checks := v_checks + 3;
  end if;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
