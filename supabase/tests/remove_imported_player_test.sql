-- Staff removing an unclaimed imported player from a roster (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  cap uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); staff uuid := gen_random_uuid();
  mate uuid := gen_random_uuid(); fa uuid := gen_random_uuid(); late uuid := gen_random_uuid();
  v_season uuid; v_team uuid; v_ids uuid[] := '{}'; v_id uuid; v_checks int := 0; x uuid; i int := 0;
begin
  foreach x in array array[cap, s2, staff, mate, fa, late] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '75' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'ri' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'ri' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id in (cap, s2, staff, mate, fa, late);
  insert into public.staff_roles (user_id, role) values (staff, 'admin'), (mate, 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('RI ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular', roster_lock_at = null, max_starters = 4, max_subs = 3, max_roster = 7 where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status)
  values (v_season, 'RI A ' || left(gen_random_uuid()::text, 4), 'RIA', cap, 'approved') returning id into v_team;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id, role) values (v_team, mate, 'starter');
  perform set_config('hal.internal', '', true);
  -- 2 rostered + 5 held (2 starters, 3 subs) = full.
  for i in 1..5 loop
    insert into public.imported_players (external_key, name, team_id, role)
    values ('ri-' || i || '-' || gen_random_uuid(), 'RI Ghost ' || i, v_team, case when i <= 2 then 'starter' else 'sub' end::public.member_role)
    returning id into v_id;
    v_ids := v_ids || v_id;
  end loop;

  -- 1. Players, the captain and Staff on the team can't do it.
  perform set_config('request.jwt.claims', json_build_object('sub', cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_imported_player(v_ids[5]);
    raise exception 'FAIL: a captain removed an imported player';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', mate, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_imported_player(v_ids[5]);
    raise exception 'FAIL: recused Staff removed an imported player';
  exception when insufficient_privilege then
    if sqlerrm not like 'Recused%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 2. The roster is full until Staff removes one, then exactly that spot opens and can be filled.
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_add_player(v_team, fa);
    raise exception 'FAIL: added to a full roster';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform public.admin_remove_imported_player(v_ids[5]);
  if (select row(open, starters_open, subs_open)::text from public.team_open_spots(v_team)) <> '(1,0,1)' then
    raise exception 'FAIL: open spots %', (select row(open, starters_open, subs_open)::text from public.team_open_spots(v_team));
  end if;
  if public.admin_add_player(v_team, fa) <> 'sub' then
    raise exception 'FAIL: add into the freed spot';
  end if;
  -- 3. Not twice.
  begin
    perform public.admin_remove_imported_player(v_ids[5]);
    raise exception 'FAIL: removed twice';
  exception when raise_exception then
    if sqlerrm not like 'This player isn''t on a roster%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 4;

  -- 4. The row stays, off the public waiting list, with one readable public audit line.
  if not exists (select 1 from public.imported_players where id = v_ids[5] and team_id is null and role is null and note like 'Removed from the roster of RI A%')
     or (select count(*) from public.team_imported_players(v_team)) <> 4
     or (select count(*) from public.audit_log_public where row_id = v_ids[5]::text and summary like 'Staff % removed imported player RI Ghost 5 from the roster of RI A%') <> 1 then
    raise exception 'FAIL: row, waiting list or audit line';
  end if;
  v_checks := v_checks + 3;

  -- 5. Linking them later gives the account the row but no roster spot; a linked player can't be removed here.
  if public.import_claim_player(v_ids[5], late) <> 'claimed'
     or exists (select 1 from public.team_members where user_id = late) then
    raise exception 'FAIL: late link';
  end if;
  update public.imported_players set user_id = s2 where id = v_ids[4];
  set local role authenticated;
  begin
    perform public.admin_remove_imported_player(v_ids[4]);
    raise exception 'FAIL: removed a linked player';
  exception when raise_exception then
    if sqlerrm not like 'This player is linked%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
