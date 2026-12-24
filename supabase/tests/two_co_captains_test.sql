-- Two co-captains (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- 1 captain, 2 3 co-captains, 4 player, 5 Staff, 6 not on the team
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_season uuid; v_team uuid; t public.teams; v_checks int := 0; i int; v_ok boolean;
begin
  for i in 1..6 loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u[i], 'authenticated', 'authenticated', u[i] || '@test.hal', jsonb_build_object('provider_id', 'd-' || u[i], 'full_name', 'cc' || i), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', platform = 'xbox', activision_id = 'cc' || left(id::text, 6) || '#1234567' where id = any (u);
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('CC ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.staff_roles (user_id, role) values (u[5], 'admin');
  insert into public.teams (season_id, name, tag, captain_id) values (v_season, 'CC ' || left(gen_random_uuid()::text, 6), 'CCQ', u[1]) returning id into v_team;
  insert into public.team_members (team_id, user_id) values (v_team, u[2]), (v_team, u[3]), (v_team, u[4]);

  -- 1. The captain picks two; a third, the captain and someone off the roster are refused.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.set_co_captain(v_team, u[2], true);
  foreach i in array array[6, 1] loop
    begin
      perform public.set_co_captain(v_team, u[i], true); v_ok := true;
    exception when others then v_ok := false; end;
    if v_ok then raise exception 'FAIL: % became a co-captain', i; end if;
  end loop;
  perform public.set_co_captain(v_team, u[3], true);
  perform public.set_co_captain(v_team, u[3], true); -- again: nothing happens
  begin
    perform public.set_co_captain(v_team, u[4], true); v_ok := true;
  exception when others then v_ok := false; end;
  if v_ok then raise exception 'FAIL: a third co-captain'; end if;
  reset role;
  select * into t from public.teams where id = v_team;
  if t.co_captain_id is distinct from u[2] or t.co_captain_2_id is distinct from u[3] then raise exception 'FAIL: two co-captains'; end if;
  v_checks := v_checks + 1;

  -- 2. The second has the same powers everywhere, but can't choose co-captains; nor can a player.
  if not public.is_captain_of_for(u[3], v_team) or public.captain_team_for(u[3]) is distinct from v_team
     or (select count(*) from public.notice_team_captains(v_team)) <> 3 or public.is_captain_of_for(u[4], v_team) then
    raise exception 'FAIL: captain powers';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not public.is_captain_of(v_team) then raise exception 'FAIL: is_captain_of'; end if;
  if not (select d.is_co_captain from public.player_directory(null, u[3]) d) then raise exception 'FAIL: directory'; end if;
  update public.teams set description = 'by the second co-captain' where id = v_team;
  if (select description from public.teams where id = v_team) is distinct from 'by the second co-captain' then raise exception 'FAIL: edit the team'; end if;
  begin
    perform public.set_co_captain(v_team, u[2], false); v_ok := true;
  exception when others then v_ok := false; end;
  if v_ok then raise exception 'FAIL: a co-captain changed the co-captains'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.set_co_captain(v_team, u[4], true); v_ok := true;
  exception when others then v_ok := false; end;
  if v_ok then raise exception 'FAIL: a player made themselves co-captain'; end if;
  reset role;
  v_checks := v_checks + 1;

  -- 3. Taking the first away moves the second up.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.set_co_captain(v_team, u[2], false);
  reset role;
  select * into t from public.teams where id = v_team;
  if t.co_captain_id is distinct from u[3] or t.co_captain_2_id is not null then raise exception 'FAIL: moving up'; end if;
  v_checks := v_checks + 1;

  -- 4. The second leaves on their own: only their spot empties.
  set local role authenticated;
  perform public.set_co_captain(v_team, u[2], true);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.leave_team(v_team);
  reset role;
  select * into t from public.teams where id = v_team;
  if t.co_captain_id is distinct from u[3] or t.co_captain_2_id is not null then raise exception 'FAIL: the second left'; end if;
  v_checks := v_checks + 1;

  -- 5. Handing the team to the second keeps the first. (4 is the second now.)
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.set_co_captain(v_team, u[4], true);
  perform public.transfer_captaincy(v_team, u[4]);
  reset role;
  select * into t from public.teams where id = v_team;
  if t.captain_id <> u[4] or t.co_captain_id is distinct from u[3] or t.co_captain_2_id is not null then raise exception 'FAIL: transfer to the second'; end if;
  v_checks := v_checks + 1;

  -- 6. Staff can set them too, and removing the captain promotes the first and keeps the second.
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.set_co_captain(v_team, u[1], true);
  perform public.remove_player(v_team, u[4]);
  reset role;
  select * into t from public.teams where id = v_team;
  if t.captain_id is distinct from u[3] or t.co_captain_id is distinct from u[1] or t.co_captain_2_id is not null then raise exception 'FAIL: captain removed'; end if;
  v_checks := v_checks + 1;

  -- 7. Clearing a team out leaves no co-captain behind.
  perform set_config('request.jwt.claims', '', true);
  insert into public.team_members (team_id, user_id) values (v_team, u[6]);
  update public.teams set co_captain_2_id = u[6] where id = v_team;
  update public.teams set captain_id = null, co_captain_id = null where id = v_team;
  select * into t from public.teams where id = v_team;
  if t.co_captain_id is not null or t.co_captain_2_id is not null then raise exception 'FAIL: cleared team'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
