-- Starter/sub switches vs spots held for imported players (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- A captain can switch a rostered player to starter even when unclaimed imported starters hold spots;
-- the 4-starter cap still applies to rostered players; an imported starter who signs in after the
-- starter spots filled joins as a sub.
do $test$
declare
  cap uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); sub1 uuid := gen_random_uuid();
  s4 uuid := gen_random_uuid(); sub2 uuid := gen_random_uuid(); late uuid := gen_random_uuid();
  v_season uuid; v_team uuid; v_ip1 uuid; v_ip2 uuid; v_member uuid; v_result text; v_checks int := 0; x uuid; i int := 0;
begin
  foreach x in array array[cap, s2, sub1, s4, sub2, late] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '74' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'rs' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'rs' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id in (cap, s2, sub1, s4, sub2, late);

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('RS ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular', roster_lock_at = null, max_starters = 4, max_subs = 3, max_roster = 7 where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status)
  values (v_season, 'RS A ' || left(gen_random_uuid()::text, 4), 'RSA', cap, 'approved') returning id into v_team;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id, role) values (v_team, s2, 'starter'), (v_team, sub1, 'sub');
  perform set_config('hal.internal', '', true);
  -- Two unclaimed imported starters hold spots: 2 rostered + 2 held = the old "full".
  insert into public.imported_players (external_key, name, team_id, role) values ('rs-ip1-' || gen_random_uuid(), 'RS Ghost 1', v_team, 'starter') returning id into v_ip1;
  insert into public.imported_players (external_key, name, team_id, role) values ('rs-ip2-' || gen_random_uuid(), 'RS Ghost 2', v_team, 'starter') returning id into v_ip2;

  -- 1. The captain switches a sub to starter although held spots would fill the cap.
  perform set_config('request.jwt.claims', json_build_object('sub', cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select id into v_member from public.team_members where team_id = v_team and user_id = sub1 and left_at is null;
  update public.team_members set role = 'starter' where id = v_member;
  reset role;
  if (select role from public.team_members where id = v_member) <> 'starter' then
    raise exception 'FAIL: sub to starter blocked by held spots';
  end if;
  v_checks := v_checks + 1;

  -- 2. The cap still counts rostered starters: a 4th is fine, a 5th is refused.
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id, role) values (v_team, s4, 'sub'), (v_team, sub2, 'sub');
  perform set_config('hal.internal', '', true);
  set local role authenticated;
  update public.team_members set role = 'starter' where team_id = v_team and user_id = s4 and left_at is null;
  begin
    update public.team_members set role = 'starter' where team_id = v_team and user_id = sub2 and left_at is null;
    raise exception 'FAIL: a 5th starter';
  exception when raise_exception then
    if sqlerrm not like 'Starter spots are full%' then raise; end if;
  end;
  reset role;
  if (select count(*) from public.team_members where team_id = v_team and left_at is null and role = 'starter') <> 4 then
    raise exception 'FAIL: starter count';
  end if;
  v_checks := v_checks + 2;

  -- 3. An imported starter signing in now joins as a sub.
  v_result := public.import_claim_player(v_ip1, late);
  if v_result <> 'claimed'
     or (select role from public.team_members where team_id = v_team and user_id = late and left_at is null) is distinct from 'sub' then
    raise exception 'FAIL: late claim (%), role %', v_result,
      (select role from public.team_members where team_id = v_team and user_id = late and left_at is null);
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
