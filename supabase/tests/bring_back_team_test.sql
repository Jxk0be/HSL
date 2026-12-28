-- Bring your team back (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  v_cap uuid := gen_random_uuid();
  v_co uuid := gen_random_uuid();
  v_p1 uuid := gen_random_uuid();   -- starter
  v_p2 uuid := gen_random_uuid();   -- sub
  v_ban uuid := gen_random_uuid();  -- starter, banned since
  v_out uuid := gen_random_uuid();  -- never on the team
  v_old_season uuid;
  v_new_season uuid;
  v_old uuid;
  v_new uuid;
  v_res jsonb;
  v_name text := 'BB ' || left(gen_random_uuid()::text, 8);
  v_checks int := 0;
  v_ok boolean;
  u uuid;
begin
  foreach u in array array[v_cap, v_co, v_p1, v_p2, v_ban, v_out] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u, 'authenticated', 'authenticated', u || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'bb ' || left(u::text, 8)), now(), now());
    update public.profiles set activision_id = 'bb' || left(u::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = u;
  end loop;

  -- The running season (or a new one) becomes "last season", then a new one opens signups.
  select id into v_old_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_old_season is null then
    insert into public.seasons (name, status) values ('BB Old ' || gen_random_uuid(), 'signups') returning id into v_old_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_old_season;
  insert into public.teams (season_id, name, tag, captain_id, description, status)
  values (v_old_season, v_name, 'BBXQ', v_cap, 'We are back', 'pending') returning id into v_old;
  insert into public.team_members (team_id, season_id, user_id, role) values
    (v_old, v_old_season, v_co, 'starter'), (v_old, v_old_season, v_p1, 'starter'),
    (v_old, v_old_season, v_ban, 'starter'), (v_old, v_old_season, v_p2, 'sub');
  update public.teams set co_captain_id = v_co, status = 'approved', role_color = '#4d9dff' where id = v_old;

  -- Nothing is offered while that season is still the one in signups.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.my_returning_team() is not null then raise exception 'FAIL: nothing to bring back yet'; end if;
  reset role;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', '', true);
  update public.seasons set status = 'complete', ended_at = now() where id = v_old_season;
  insert into public.seasons (name, status, crimson_tiers_required) values ('BB New ' || gen_random_uuid(), 'signups', false) returning id into v_new_season;
  if (select signups_started_at from public.seasons where id = v_new_season) is null then
    raise exception 'FAIL: opening signups should be stamped';
  end if;
  v_checks := v_checks + 1;
  update public.profiles set banned_until = now() + interval '30 days' where id = v_ban;

  -- The captain is offered the team, with a reason on the banned player and not on the others.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_res := public.my_returning_team();
  reset role;
  if v_res ->> 'id' is distinct from v_old::text or jsonb_array_length(v_res -> 'players') <> 4 or v_res ->> 'wait_until' is not null then
    raise exception 'FAIL: captain offer %', v_res;
  end if;
  if (select count(*) from jsonb_array_elements(v_res -> 'players') x where x ->> 'problem' is not null) <> 1
     or not exists (select 1 from jsonb_array_elements(v_res -> 'players') x where x ->> 'id' = v_ban::text and x ->> 'problem' like 'Banned%') then
    raise exception 'FAIL: only the banned player should have a problem %', v_res;
  end if;
  v_checks := v_checks + 1;

  -- Someone else is offered nothing, and can't bring it back.
  perform set_config('request.jwt.claims', json_build_object('sub', v_out, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.my_returning_team() is not null then raise exception 'FAIL: outsider offer'; end if;
  v_ok := false;
  begin perform public.bring_back_team(v_old);
  exception when sqlstate '42501' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: an outsider brought the team back'; end if;
  v_checks := v_checks + 1;

  -- The old name and the old tag are held, ignoring case.
  v_ok := false;
  begin insert into public.teams (season_id, name, tag, captain_id) values (v_new_season, upper(v_name), 'ZZQ1', v_out);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%held for its captain%'; end;
  if not v_ok then raise exception 'FAIL: the old name should be held'; end if;
  v_ok := false;
  begin insert into public.teams (season_id, name, tag, captain_id) values (v_new_season, 'BB Other name', 'bbxq', v_out);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%held for its captain%'; end;
  if not v_ok then raise exception 'FAIL: the old tag should be held'; end if;
  -- Nobody can claim the link by hand.
  v_ok := false;
  begin insert into public.teams (season_id, name, tag, captain_id, previous_team_id) values (v_new_season, 'BB Fake', 'ZZQ2', v_out, v_old);
  exception when sqlstate '42501' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: previous_team_id set by hand'; end if;
  reset role;
  v_checks := v_checks + 3;

  -- The co-captain sees it but has to wait.
  perform set_config('request.jwt.claims', json_build_object('sub', v_co, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.my_returning_team() ->> 'wait_until' is null then raise exception 'FAIL: the co-captain should wait'; end if;
  v_ok := false;
  begin perform public.bring_back_team(v_old);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like 'Your captain has until%'; end;
  reset role;
  if not v_ok then raise exception 'FAIL: the co-captain should be refused during the hold'; end if;
  v_checks := v_checks + 1;

  -- Two divisions: one has to be picked, as for any new team; a failed try leaves nothing behind.
  insert into public.divisions (season_id, name, tier, min_rank, max_rank) values
    (v_new_season, 'BB High', 1, 'crimson_2', 'iridescent'), (v_new_season, 'BB Low', 2, 'gold', 'crimson_1');
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin perform public.bring_back_team(v_old);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like 'Pick the division%'; end;
  if not v_ok then raise exception 'FAIL: a division should be asked for'; end if;
  v_checks := v_checks + 1;

  -- Back: pending, linked, same identity, the captain on it; the good invites went out, the banned one is reported.
  v_res := public.bring_back_team(v_old, p_division_id => (select id from public.divisions where season_id = v_new_season and name = 'BB Low'),
                                  p_invites => array[v_p1, v_p2, v_ban, v_out]);
  reset role;
  v_new := (v_res ->> 'team_id')::uuid;
  if not exists (select 1 from public.teams t where t.id = v_new and t.season_id = v_new_season and t.status = 'pending' and t.name = v_name
                   and t.tag = 'BBXQ' and t.description = 'We are back' and t.captain_id = v_cap and t.previous_team_id = v_old and t.division_id is not null
                   and t.forfeit_count = 0 and t.role_color = '#4d9dff') then
    raise exception 'FAIL: the new team is wrong';
  end if;
  if (v_res ->> 'invited')::int <> 2 or jsonb_array_length(v_res -> 'failed') <> 1 then raise exception 'FAIL: invites %', v_res; end if;
  if exists (select 1 from public.team_invites where team_id = v_new and user_id in (v_out, v_ban)) then raise exception 'FAIL: wrong people invited'; end if;
  if (select role from public.team_invites where team_id = v_new and user_id = v_p2) is distinct from 'sub' then raise exception 'FAIL: a sub is invited as a sub'; end if;
  v_checks := v_checks + 3;

  -- Last season's team is untouched.
  if not exists (select 1 from public.teams where id = v_old and status = 'approved' and captain_id = v_cap)
     or (select count(*) from public.team_members where team_id = v_old and left_at is null) <> 5 then
    raise exception 'FAIL: the old team changed';
  end if;
  v_checks := v_checks + 1;

  -- Only once, and no more offers.
  set local role authenticated;
  v_ok := false;
  begin perform public.bring_back_team(v_old);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%already back%'; end;
  if not v_ok or public.my_returning_team() is not null then raise exception 'FAIL: brought back twice'; end if;
  reset role;
  v_checks := v_checks + 1;

  -- A player accepts and joins.
  perform set_config('request.jwt.claims', json_build_object('sub', v_p1, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.respond_to_invite((select id from public.team_invites where team_id = v_new and user_id = v_p1), true);
  reset role;
  if not exists (select 1 from public.team_members where team_id = v_new and user_id = v_p1 and left_at is null and role = 'starter') then
    raise exception 'FAIL: the invited player could not join';
  end if;
  v_checks := v_checks + 1;

  -- Disbanded again: after 7 days the co-captain can, as manager, under another name.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.disband_team(v_new);
  reset role;
  update public.seasons set signups_started_at = now() - interval '8 days' where id = v_new_season;
  perform set_config('request.jwt.claims', json_build_object('sub', v_co, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_res := public.bring_back_team(v_old, v_name || ' II', 'BBX2', (select id from public.divisions where season_id = v_new_season and name = 'BB Low'), true, '{}');
  reset role;
  if not exists (select 1 from public.teams t join public.team_members m on m.team_id = t.id and m.user_id = v_co and m.role = 'manager'
                  where t.id = (v_res ->> 'team_id')::uuid and t.name = v_name || ' II' and t.captain_id = v_co) then
    raise exception 'FAIL: the co-captain should bring it back as manager';
  end if;
  v_checks := v_checks + 1;

  -- A banned team can't come back.
  perform set_config('request.jwt.claims', '', true);
  delete from public.teams where id = (v_res ->> 'team_id')::uuid;
  update public.teams set banned_at = now(), banned_reason = 'test' where id = v_old;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin perform public.bring_back_team(v_old);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%can''t be brought back%'; end;
  if not v_ok or public.my_returning_team() is not null then raise exception 'FAIL: a banned team came back'; end if;
  reset role;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', '', true);
  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
