-- Team managers (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Migration team_managers: a manager isn't a player, doesn't use a roster spot, has captain powers,
-- comes from the captain (invite or switch) or Staff, and plays only as their own team's emergency sub.
do $test$
declare
  a uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  b uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  mgr uuid := gen_random_uuid(); mgr2 uuid := gen_random_uuid(); fa uuid := gen_random_uuid();
  st uuid := gen_random_uuid();
  v_season uuid; v_ta uuid; v_tb uuid; v_match uuid; v_inv uuid; v_req uuid; v_checks int := 0; x uuid;
  v_spots record;
begin
  foreach x in array a || b || array[mgr, mgr2, fa, st] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'tm-' || x, 'full_name', 'tm' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'tm' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id = any (a || b || array[mgr, mgr2, fa, st]);
  insert into public.staff_roles (user_id, role) values (st, 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('TM ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, max_roster = 7, max_starters = 4, max_subs = 3 where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TM A ' || left(gen_random_uuid()::text, 4), 'TMA', a[1], 'pending') returning id into v_ta;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TM B ' || left(gen_random_uuid()::text, 4), 'TMB', b[1], 'approved') returning id into v_tb;
  insert into public.team_members (team_id, user_id) values (v_ta, a[2]), (v_ta, a[3]), (v_tb, b[2]), (v_tb, b[3]), (v_tb, b[4]);

  -- 1. The co-captain can't invite a manager; the captain can, with no player spot used.
  perform set_config('hal.internal', 'on', true);
  update public.teams set co_captain_id = a[2] where id = v_ta;
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', a[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.invite_player(v_ta, mgr, 'manager');
    raise exception 'FAIL: co-captain invited a manager';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_inv := public.invite_player(v_ta, mgr, 'manager');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', mgr, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.respond_to_invite(v_inv, true);
  reset role;
  if not exists (select 1 from public.team_members where team_id = v_ta and user_id = mgr and role = 'manager' and left_at is null) then
    raise exception 'FAIL: manager invite not accepted as manager';
  end if;
  select * into v_spots from public.team_open_spots(v_ta);
  if v_spots.open <> 4 or v_spots.starters_open <> 1 or v_spots.subs_open <> 3 then
    raise exception 'FAIL: manager used a roster spot (% / % / %)', v_spots.open, v_spots.starters_open, v_spots.subs_open;
  end if;
  if (select is_free_agent from public.profiles where id = mgr) then raise exception 'FAIL: manager still a free agent'; end if;
  v_checks := v_checks + 3;

  -- 2. The manager has captain powers (is_captain_of) and can invite players, but not another manager.
  perform set_config('request.jwt.claims', json_build_object('sub', mgr, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not public.is_captain_of(v_ta) then raise exception 'FAIL: manager has no captain powers'; end if;
  perform public.invite_player(v_ta, a[4], 'starter');
  begin
    perform public.invite_player(v_ta, mgr2, 'manager');
    raise exception 'FAIL: manager invited a manager';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 3. One manager a team: a second manager is refused (invite and Staff add).
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.invite_player(v_ta, mgr2, 'manager');
    raise exception 'FAIL: second manager invited';
  exception when raise_exception then
    if sqlerrm not like '%already has a manager%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_add_player(v_ta, mgr2, 'manager');
    raise exception 'FAIL: Staff added a second manager';
  exception when raise_exception then
    if sqlerrm not like '%already has a manager%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 4. A full 7-player roster plus a manager: the manager doesn't count.
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id, role) values (v_ta, a[4], 'starter'), (v_ta, a[5], 'sub'), (v_ta, a[6], 'sub'), (v_ta, a[7], 'sub');
  perform set_config('hal.internal', '', true);
  if (select count(*) from public.team_members where team_id = v_ta and left_at is null) <> 8 then
    raise exception 'FAIL: 7 players and a manager not allowed';
  end if;
  v_checks := v_checks + 1;

  -- 5. Approval needs 4 players: a team of 3 players and a manager can't be approved.
  perform set_config('hal.internal', 'on', true);
  update public.team_members set left_at = now() where team_id = v_ta and user_id in (a[4], a[5], a[6], a[7]);
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.teams set status = 'approved' where id = v_ta;
    raise exception 'FAIL: approved with 3 players and a manager';
  exception when raise_exception then
    if sqlerrm not like 'A team needs at least 4 players%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 6. The manager can't be on another team, nor an emergency sub for another team.
  perform set_config('request.jwt.claims', json_build_object('sub', b[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.invite_player(v_tb, mgr);
    raise exception 'FAIL: manager invited to another team';
  exception when raise_exception then
    if sqlerrm not like '%already on a team this season%' then raise; end if;
  end;
  reset role;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id) values (v_ta, a[4]);
  update public.teams set status = 'approved' where id = v_ta;
  perform set_config('hal.internal', '', true);
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_ta, v_tb, now() + interval '1 day', now() + interval '1 day') returning id into v_match;
  perform set_config('request.jwt.claims', json_build_object('sub', b[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.request_emergency_sub(v_match, v_tb, mgr, array[b[4]]);
    raise exception 'FAIL: manager requested as another team''s emergency sub';
  exception when raise_exception then
    if sqlerrm not like 'Emergency subs must be free agents%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 7. Not checked in as a player: the manager isn't offered and can't be one of the 4.
  if exists (select 1 from public.eligible_checkin_players(v_match, v_ta) where user_id = mgr) then
    raise exception 'FAIL: manager offered for check-in';
  end if;
  if public.available_players(v_match, v_ta) <> 4 then raise exception 'FAIL: manager counted as available'; end if;
  begin
    perform set_config('hal.internal', 'on', true);
    insert into public.checkins (match_id, team_id, captain_id, player_ids) values (v_match, v_ta, a[1], array[a[1], a[2], a[3], mgr]);
    raise exception 'FAIL: manager checked in';
  exception when raise_exception then
    if sqlerrm not like 'All 4 players must be on the roster%' then raise; end if;
  end;
  perform set_config('hal.internal', '', true);
  v_checks := v_checks + 3;

  -- 8. Own team's emergency sub: the captain marks a player out and asks for the manager; the manager
  -- accepts, Staff approve, and only then can they be checked in.
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_req := public.request_emergency_sub(v_match, v_ta, mgr, array[a[4]]);
  reset role;
  perform public.respond_emergency_sub_as(mgr, v_req, true);
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.roster_requests set status = 'approved' where id = v_req;
  reset role;
  if not exists (select 1 from public.eligible_checkin_players(v_match, v_ta) where user_id = mgr and is_emergency) then
    raise exception 'FAIL: approved manager not offered for check-in';
  end if;
  perform set_config('hal.internal', 'on', true);
  insert into public.checkins (match_id, team_id, captain_id, player_ids) values (v_match, v_ta, a[1], array[a[1], a[2], a[3], mgr]);
  perform set_config('hal.internal', '', true);
  if not exists (select 1 from public.team_members where team_id = v_ta and user_id = mgr and role = 'manager' and left_at is null) then
    raise exception 'FAIL: manager lost their manager spot';
  end if;
  v_checks := v_checks + 2;

  -- 9. Only the captain switches someone to or from manager; a manager becoming a player needs a spot.
  perform set_config('hal.internal', 'on', true);
  update public.team_members set left_at = now() where team_id = v_ta and user_id = mgr and not is_emergency;
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', a[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.team_members set role = 'manager' where team_id = v_ta and user_id = a[3] and left_at is null;
    raise exception 'FAIL: co-captain made a manager';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- The captain makes themself the manager (as after creating a team "to manage").
  update public.team_members set role = 'manager' where team_id = v_ta and user_id = a[1] and left_at is null and not is_emergency;
  reset role;
  if not exists (select 1 from public.team_members where team_id = v_ta and user_id = a[1] and role = 'manager' and left_at is null)
     or (select captain_id from public.teams where id = v_ta) <> a[1] then
    raise exception 'FAIL: captain could not become the manager';
  end if;
  v_checks := v_checks + 2;

  -- 10. Roster lock: players stay locked, the manager spot doesn't, and nobody switches.
  update public.seasons set roster_lock_at = now() - interval '1 hour' where id = v_season;
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.invite_player(v_ta, fa, 'sub');
    raise exception 'FAIL: player invite after the lock';
  exception when raise_exception then
    if sqlerrm not like 'Rosters are locked%' then raise; end if;
  end;
  begin
    update public.team_members set role = 'starter' where team_id = v_ta and user_id = a[1] and left_at is null and not is_emergency;
    raise exception 'FAIL: manager switched to player after the lock';
  exception when raise_exception then
    if sqlerrm not like 'Rosters are locked, so nobody can switch%' then raise; end if;
  end;
  reset role;
  -- Staff hand the captaincy to a player, then the manager leaves and the captain invites a new one.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.transfer_captaincy(v_ta, a[2]);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.leave_team(v_ta);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_inv := public.invite_player(v_ta, mgr2, 'manager');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', mgr2, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.respond_to_invite(v_inv, true);
  reset role;
  if not exists (select 1 from public.team_members where team_id = v_ta and user_id = mgr2 and role = 'manager' and left_at is null)
     or exists (select 1 from public.team_members where team_id = v_ta and user_id = a[1] and left_at is null and not is_emergency) then
    raise exception 'FAIL: manager spot did not change after the lock';
  end if;
  v_checks := v_checks + 3;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
