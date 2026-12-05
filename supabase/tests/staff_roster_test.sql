-- Staff roster control (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Approved teams can't disband; Staff add players (no invite), remove the captain
-- (co-captain takes over, else no captain), refill a captainless team; recusal; players can't.
do $test$
declare
  cap uuid := gen_random_uuid(); co uuid := gen_random_uuid(); p3 uuid := gen_random_uuid();
  fa uuid := gen_random_uuid(); fa2 uuid := gen_random_uuid(); st uuid := gen_random_uuid(); own uuid := gen_random_uuid();
  v_season uuid; v_team uuid; v_pending uuid; v_used int; v_checks int := 0; x uuid; i int := 0;
begin
  foreach x in array array[cap, co, p3, fa, fa2, st, own] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '73' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'sr' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'sr' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now()
   where id in (cap, co, p3, fa, fa2, st, own);
  insert into public.staff_roles (user_id, role) values (st, 'admin'), (own, 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('SR ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular', roster_lock_at = null, max_roster_changes = 3 where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SR A ' || left(gen_random_uuid()::text, 4), 'SRA', cap, 'approved') returning id into v_team;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SR P ' || left(gen_random_uuid()::text, 4), 'SRP', fa2, 'pending') returning id into v_pending;
  perform set_config('hal.internal', 'on', true);
  -- The owner is on the team too (for the recusal check). Then use up all roster changes.
  insert into public.team_members (team_id, user_id) values (v_team, co), (v_team, p3);
  insert into public.team_members (team_id, user_id, role) values (v_team, own, 'sub');
  update public.teams set co_captain_id = co, roster_changes_used = 3 where id = v_team;
  perform set_config('hal.internal', '', true);

  -- 1. The captain can't disband an approved team, but can disband a pending one.
  perform set_config('request.jwt.claims', json_build_object('sub', cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.disband_team(v_team);
    raise exception 'FAIL: disbanded an approved team';
  exception when raise_exception then
    if sqlerrm not like 'Approved teams can''t be disbanded%' then raise; end if;
  end;
  -- 2. A player can't use admin_add_player.
  begin
    perform public.admin_add_player(v_team, fa);
    raise exception 'FAIL: a captain used admin_add_player';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', fa2, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.disband_team(v_pending);
  reset role;
  v_checks := v_checks + 3;

  -- 3. Staff add a free agent; the old roster-change counter isn't touched.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_add_player(v_team, fa);
  reset role;
  select roster_changes_used into v_used from public.teams where id = v_team;
  if v_used <> 3 or not exists (select 1 from public.team_members where team_id = v_team and user_id = fa and left_at is null) then
    raise exception 'FAIL: staff add (changes used %)', v_used;
  end if;
  v_checks := v_checks + 1;

  -- 4. Staff remove the captain: the co-captain becomes captain.
  set local role authenticated;
  perform public.remove_player(v_team, cap);
  reset role;
  if (select captain_id from public.teams where id = v_team) <> co or (select co_captain_id from public.teams where id = v_team) is not null then
    raise exception 'FAIL: co-captain did not take over';
  end if;
  -- 5. Remove the new captain too (no co-captain now): the team has no captain.
  set local role authenticated;
  perform public.remove_player(v_team, co);
  reset role;
  if (select captain_id from public.teams where id = v_team) is not null
     or (select roster_changes_used from public.teams where id = v_team) <> 3 then
    raise exception 'FAIL: captainless team';
  end if;
  -- 6. Staff pick a captain from the roster.
  set local role authenticated;
  perform public.admin_set_team_captain(v_team, p3);
  reset role;
  if (select captain_id from public.teams where id = v_team) <> p3 then raise exception 'FAIL: set captain'; end if;
  v_checks := v_checks + 3;

  -- 7. Recusal: Staff on this team can't add or remove players on it. The Admin on it can
  -- (Admins are never recused, owner decision Dec 5, 2026).
  perform set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not public.can_staff_team(v_team) then raise exception 'FAIL: Admin on the team is recused'; end if;
  reset role;
  insert into public.team_members (team_id, user_id, role) values (v_team, st, 'sub');
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_add_player(v_team, cap);
    raise exception 'FAIL: recused add';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.remove_player(v_team, p3);
    raise exception 'FAIL: recused remove';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 8. No roster-change limit (owner decision, Dec 5, 2026): the captain drops a player even with
  -- the old counter at its old max, and nothing is counted.
  perform set_config('request.jwt.claims', json_build_object('sub', p3, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.remove_player(v_team, fa);
  reset role;
  if exists (select 1 from public.team_members where team_id = v_team and user_id = fa and left_at is null)
     or (select roster_changes_used from public.teams where id = v_team) <> 3 then
    raise exception 'FAIL: captain drop with no limit';
  end if;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
