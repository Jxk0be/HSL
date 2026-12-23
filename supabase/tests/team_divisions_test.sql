-- Teams and divisions (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Requested division on creation, the rank cap on invites and joins, and the Staff override.
do $test$
declare
  v_hi uuid := gen_random_uuid();   -- Crimson 3 captain
  v_cap uuid := gen_random_uuid();  -- Crimson 1 captain
  v_top uuid := gen_random_uuid();  -- Crimson 3 player
  v_low uuid := gen_random_uuid();  -- Gold player
  v_st uuid := gen_random_uuid();   -- Staff
  v_season uuid;
  v_asc uuid;
  v_gen uuid;
  v_team uuid;
  v_checks int := 0;
  v_ok boolean;
  u uuid;
begin
  -- Season 1 teams never asked for a division.
  if exists (select 1 from public.teams t join public.seasons s on s.id = t.season_id
              where s.name = 'Season 1' and t.requested_division_id is not null) then
    raise exception 'FAIL: Season 1 teams must not have a requested division';
  end if;
  v_checks := v_checks + 1;

  foreach u in array array[v_hi, v_cap, v_top, v_low, v_st] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u, 'authenticated', 'authenticated', u || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'td ' || left(u::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'td' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'crimson_3'
   where id in (v_hi, v_top, v_st);
  update public.profiles set activision_id = 'td' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'crimson_1'
   where id = v_cap;
  update public.profiles set activision_id = 'td' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold'
   where id = v_low;
  insert into public.staff_roles (user_id, role) values (v_st, 'admin');
  update public.profiles set is_player = false where id = v_st;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('TD Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false where id = v_season;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'TD Ascension ' || left(gen_random_uuid()::text, 4), 90, 'crimson_2', 'iridescent') returning id into v_asc;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'TD Genesis ' || left(gen_random_uuid()::text, 4), 91, 'gold', 'crimson_1') returning id into v_gen;

  -- With 2+ divisions a captain must pick one.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    insert into public.teams (season_id, name, tag, captain_id) values (v_season, 'TD ' || left(gen_random_uuid()::text, 6), 'TDA', v_cap);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like 'Pick the division%';
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: creating a team without a division should be refused'; end if;
  v_checks := v_checks + 1;

  -- A Crimson 3 captain can't ask for Genesis.
  perform set_config('request.jwt.claims', json_build_object('sub', v_hi, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    insert into public.teams (season_id, name, tag, captain_id, requested_division_id)
    values (v_season, 'TD ' || left(gen_random_uuid()::text, 6), 'TDB', v_hi, v_gen);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: a captain above Genesis should not create a Genesis team'; end if;
  v_checks := v_checks + 1;

  -- A Crimson 1 captain creates a Genesis team: it starts in Genesis.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.teams (season_id, name, tag, captain_id, requested_division_id)
  values (v_season, 'TD ' || left(gen_random_uuid()::text, 6), 'TDC', v_cap, v_gen) returning id into v_team;
  reset role;
  if not exists (select 1 from public.teams where id = v_team and division_id = v_gen and requested_division_id = v_gen) then
    raise exception 'FAIL: the team should start in the division it asked for';
  end if;
  v_checks := v_checks + 1;

  -- The captain can't move the team themselves.
  set local role authenticated;
  v_ok := false;
  begin
    update public.teams set requested_division_id = v_asc where id = v_team;
  exception when sqlstate '42501' then v_ok := true;
  end;
  begin
    update public.teams set division_id = v_asc where id = v_team;
    v_ok := false;
  exception when sqlstate '42501' then null;
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: a captain should not change the division'; end if;
  v_checks := v_checks + 1;

  -- Inviting a Crimson 3 player to a Genesis team is refused; a Gold player is fine.
  set local role authenticated;
  v_ok := false;
  begin
    perform public.invite_player(v_team, v_top);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  perform public.invite_player(v_team, v_low);
  reset role;
  if not v_ok then raise exception 'FAIL: inviting a player above the division should be refused'; end if;
  if not exists (select 1 from public.team_invites where team_id = v_team and user_id = v_low and status = 'pending') then
    raise exception 'FAIL: a Gold player should be invitable to Genesis';
  end if;
  v_checks := v_checks + 1;

  -- A player who ranked up after the invite can't accept into the roster.
  update public.profiles set cod_rank = 'crimson_2' where id = v_low;
  perform set_config('request.jwt.claims', json_build_object('sub', v_low, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    perform public.respond_to_invite((select id from public.team_invites where team_id = v_team and user_id = v_low and status = 'pending'), true);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: joining above the division should be refused'; end if;
  v_checks := v_checks + 1;

  -- Recruiting: a player above the division can't say they're interested; one who fits can.
  declare
    v_post uuid;
  begin
    update public.profiles set cod_rank = 'gold' where id = v_low;
    insert into public.team_recruit_posts (team_id, season_id, looking_for, created_by) values (v_team, v_season, 'any', v_cap) returning id into v_post;
    v_ok := false;
    begin
      perform public.recruit_interest_as(v_top, v_post);
    exception when sqlstate 'P0001' then v_ok := sqlerrm like '%Crimson 3%is above it. Look for a team in TD Ascension%';
    end;
    if not v_ok then raise exception 'FAIL: interest above the division should be refused'; end if;
    if public.recruit_interest_as(v_low, v_post) <> 'added' then raise exception 'FAIL: a player who fits should be able to show interest'; end if;

    -- The board says so, and only for the player it concerns.
    perform set_config('request.jwt.claims', json_build_object('sub', v_top, 'role', 'authenticated')::text, true);
    if not (select above_division and division_name like 'TD Genesis%' from public.recruit_board() where post_id = v_post) then
      raise exception 'FAIL: the board should flag the player above the division';
    end if;
    perform set_config('request.jwt.claims', json_build_object('sub', v_low, 'role', 'authenticated')::text, true);
    if (select above_division from public.recruit_board() where post_id = v_post) then
      raise exception 'FAIL: the board flagged a player who fits';
    end if;

    -- Old interest from above the division is flagged for the captain, and for nobody else.
    insert into public.team_recruit_interest (post_id, user_id) values (v_post, v_top);
    if exists (select 1 from public.recruit_above_division(v_post)) then raise exception 'FAIL: a player read the captain''s list'; end if;
    perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
    if (select array_agg(x) from public.recruit_above_division(v_post) x) is distinct from array[v_top] then
      raise exception 'FAIL: the captain should see who ranks above the division';
    end if;
    perform set_config('request.jwt.claims', '', true);

    -- Placed there by Staff: fine.
    insert into public.season_division_placements (season_id, user_id, division_id, reason, placed_by) values (v_season, v_top, v_gen, 'test', v_st);
    if public.division_rank_problem(v_team, v_top) is not null or public.recruit_interest_as(v_top, v_post) <> 'already' then
      raise exception 'FAIL: a placed player should be able to show interest';
    end if;
    delete from public.season_division_placements where user_id = v_top;
    delete from public.team_recruit_posts where id = v_post;
    v_checks := v_checks + 7;
  end;

  -- Staff can still add a player above the division by hand.
  perform set_config('request.jwt.claims', json_build_object('sub', v_st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_add_player(v_team, v_top);
  reset role;
  if not exists (select 1 from public.team_members where team_id = v_team and user_id = v_top and left_at is null) then
    raise exception 'FAIL: Staff should be able to add a player above the division';
  end if;
  v_checks := v_checks + 1;

  -- Staff can move the team, and the requested division stays as history.
  set local role authenticated;
  update public.teams set division_id = v_asc where id = v_team;
  reset role;
  if not exists (select 1 from public.teams where id = v_team and division_id = v_asc and requested_division_id = v_gen) then
    raise exception 'FAIL: Staff should move the team and keep the request';
  end if;
  v_checks := v_checks + 1;

  -- A division with no range doesn't cap anyone.
  update public.divisions set max_rank = null, min_rank = null where id = v_asc;
  if public.division_rank_problem(v_team, v_top) is not null then
    raise exception 'FAIL: an open division should not cap ranks';
  end if;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', '', true);
  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
