-- Staff placing players in a division by hand (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  v_hi uuid := gen_random_uuid();   -- Crimson 3 player, placed in Genesis
  v_cap uuid := gen_random_uuid();  -- Crimson 1 captain
  v_pl uuid := gen_random_uuid();   -- player Staff place
  v_st uuid := gen_random_uuid();   -- Staff
  v_season uuid;
  v_asc uuid;
  v_gen uuid;
  v_team uuid;
  v_team2 uuid;
  v_checks int := 0;
  v_ok boolean;
  v_line text;
  u uuid;
begin
  foreach u in array array[v_hi, v_cap, v_pl, v_st] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u, 'authenticated', 'authenticated', u || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'dp ' || left(u::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'dp' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'crimson_3'
   where id in (v_hi, v_pl, v_st);
  update public.profiles set activision_id = 'dp' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'crimson_1'
   where id = v_cap;
  insert into public.staff_roles (user_id, role) values (v_st, 'admin');
  update public.profiles set is_player = false where id = v_st;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('DP Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false where id = v_season;

  -- With one division (Season 1) Staff can't place anyone.
  if (select count(*) from public.divisions where season_id = v_season) < 2 then
    perform set_config('request.jwt.claims', json_build_object('sub', v_st, 'role', 'authenticated')::text, true);
    set local role authenticated;
    v_ok := false;
    begin
      perform public.admin_place_player(v_pl, gen_random_uuid(), 'test');
    exception when sqlstate 'P0001' then v_ok := sqlerrm like '%two or more divisions%';
    end;
    reset role;
    if not v_ok then raise exception 'FAIL: placing should be refused with fewer than 2 divisions'; end if;
  end if;
  v_checks := v_checks + 1;

  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'DP Ascension ' || left(gen_random_uuid()::text, 4), 90, 'crimson_2', 'iridescent') returning id into v_asc;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'DP Genesis ' || left(gen_random_uuid()::text, 4), 91, 'gold', 'crimson_1') returning id into v_gen;

  -- Players can't place themselves, and nobody writes the table directly.
  perform set_config('request.jwt.claims', json_build_object('sub', v_pl, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    perform public.admin_place_player(v_pl, v_gen, 'me');
  exception when sqlstate '42501' then v_ok := true;
  end;
  begin
    insert into public.season_division_placements (season_id, user_id, division_id, reason) values (v_season, v_pl, v_gen, 'x');
    v_ok := false;
  exception when sqlstate '42501' then null;
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: players must not place themselves'; end if;
  v_checks := v_checks + 1;

  -- Staff place a Crimson 3 player in Genesis: a reason is required, then the tag follows the placement.
  perform set_config('request.jwt.claims', json_build_object('sub', v_st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    perform public.admin_place_player(v_hi, v_gen, '  ');
  exception when sqlstate 'P0001' then v_ok := sqlerrm like 'Give a reason%';
  end;
  perform public.admin_place_player(v_hi, v_gen, 'Plays below their rank');
  reset role;
  if not v_ok then raise exception 'FAIL: a placement needs a reason'; end if;
  if public.player_division(v_hi) is distinct from v_gen then
    raise exception 'FAIL: the placement should win over the rank';
  end if;
  v_checks := v_checks + 1;

  -- One readable audit row.
  select public.audit_summary(a.actor_role, 'tester', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.action = 'division_placed' and a.row_id = v_hi::text order by a.id desc limit 1;
  if v_line is null or v_line not like '% placed dp% in DP Genesis%. Reason: Plays below their rank' then
    raise exception 'FAIL: audit line was %', v_line;
  end if;
  v_checks := v_checks + 1;

  -- The placed player may be invited to and join a Genesis team.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.teams (season_id, name, tag, captain_id, requested_division_id)
  values (v_season, 'DP ' || left(gen_random_uuid()::text, 6), 'DPA', v_cap, v_gen) returning id into v_team;
  perform public.invite_player(v_team, v_hi);
  v_ok := false;
  begin
    perform public.invite_player(v_team, v_pl);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', v_hi, 'role', 'authenticated')::text, true);
  perform public.respond_to_invite((select id from public.team_invites where team_id = v_team and user_id = v_hi and status = 'pending'), true);
  reset role;
  if not v_ok then raise exception 'FAIL: an unplaced Crimson 3 player should still be refused'; end if;
  if not exists (select 1 from public.team_members where team_id = v_team and user_id = v_hi and left_at is null) then
    raise exception 'FAIL: a player placed in Genesis should join a Genesis team';
  end if;
  v_checks := v_checks + 1;

  -- A placed captain may create a team in that division.
  perform set_config('request.jwt.claims', json_build_object('sub', v_st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_place_player(v_pl, v_gen, 'Agreed with Staff');
  perform set_config('request.jwt.claims', json_build_object('sub', v_pl, 'role', 'authenticated')::text, true);
  insert into public.teams (season_id, name, tag, captain_id, requested_division_id)
  values (v_season, 'DP ' || left(gen_random_uuid()::text, 6), 'DPB', v_pl, v_gen) returning id into v_team2;
  -- The player reads their own placement, not anyone else's.
  if (select count(*) from public.season_division_placements) <> 1 then
    raise exception 'FAIL: a player should see only their own placement';
  end if;
  reset role;
  if v_team2 is null then raise exception 'FAIL: a placed captain should create a team there'; end if;
  v_checks := v_checks + 1;

  -- Removing a placement brings the rank back, and the Staff list shows the rest.
  perform set_config('request.jwt.claims', json_build_object('sub', v_st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_place_player(v_pl, null);
  if exists (select 1 from public.admin_division_placements() where user_id = v_pl)
     or not exists (select 1 from public.admin_division_placements() where user_id = v_hi and division_id = v_gen) then
    raise exception 'FAIL: the Staff list should show current placements only';
  end if;
  reset role;
  if public.player_division(v_pl) is distinct from v_asc then
    raise exception 'FAIL: without a placement the rank decides again';
  end if;
  if not exists (select 1 from public.audit_log where action = 'division_unplaced' and row_id = v_pl::text) then
    raise exception 'FAIL: removing a placement should be audited';
  end if;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', '', true);
  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
