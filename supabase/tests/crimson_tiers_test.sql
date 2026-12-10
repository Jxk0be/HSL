-- Crimson tiers tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid := gen_random_uuid();
  v_season uuid;
  v_new uuid;
  v_checks int := 0;
  v_msg text;
begin
  -- Enum order: the tiers sit between the old Crimson and Iridescent.
  if not ('crimson'::public.cod_rank < 'crimson_1' and 'crimson_1'::public.cod_rank < 'crimson_2'
          and 'crimson_2'::public.cod_rank < 'crimson_3' and 'crimson_3'::public.cod_rank < 'iridescent') then
    raise exception 'FAIL: Crimson tiers are in the wrong order';
  end if;
  v_checks := v_checks + 1;

  -- Season 1 (and every season that existed before the change) doesn't need tiers.
  if exists (select 1 from public.seasons where name = 'Season 1' and crimson_tiers_required) then
    raise exception 'FAIL: Season 1 must not require Crimson tiers';
  end if;
  v_checks := v_checks + 1;

  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u, 'authenticated', 'authenticated', u || '@test.hal', jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'ct' || left(u::text, 6)), now(), now());
  update public.profiles set activision_id = 'ct' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'crimson'
   where id = u;

  -- An active season that doesn't require tiers: the old Crimson still plays.
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status, crimson_tiers_required) values ('CT Test ' || gen_random_uuid(), 'signups', false)
    returning id into v_season;
  end if;
  update public.seasons set crimson_tiers_required = false where id = v_season;
  if not public.is_profile_complete(u) or public.rank_block_reason(u) is not null then
    raise exception 'FAIL: old Crimson should still play while the season does not require tiers';
  end if;
  v_checks := v_checks + 1;

  -- Requiring tiers: the old Crimson is unfinished, with a clear reason.
  update public.seasons set crimson_tiers_required = true where id = v_season;
  if public.is_profile_complete(u) then raise exception 'FAIL: old Crimson should be blocked once tiers are required'; end if;
  if public.rank_block_reason(u) not like 'Choose your Crimson tier%' then
    raise exception 'FAIL: wrong reason: %', public.rank_block_reason(u);
  end if;
  if not public.crimson_tier_required() then raise exception 'FAIL: crimson_tier_required() should be true'; end if;
  v_checks := v_checks + 1;

  -- Crimson 1, 2 and 3 all play.
  update public.profiles set cod_rank = 'crimson_1' where id = u;
  if not public.is_profile_complete(u) then raise exception 'FAIL: Crimson 1 should play'; end if;
  update public.profiles set cod_rank = 'crimson_3' where id = u;
  if not public.is_profile_complete(u) then raise exception 'FAIL: Crimson 3 should play'; end if;
  v_checks := v_checks + 1;

  -- Gold is still the minimum, Top 250 still can't play.
  update public.profiles set cod_rank = 'silver' where id = u;
  if public.is_profile_complete(u) then raise exception 'FAIL: Silver should not play'; end if;
  update public.profiles set cod_rank = 'top250' where id = u;
  if public.is_profile_complete(u) then raise exception 'FAIL: Top 250 should not play'; end if;
  v_checks := v_checks + 1;

  -- A player can't pick the old Crimson, but one who has it can still save other fields.
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.profiles set cod_rank = 'crimson' where id = u;
    v_msg := null;
  exception when others then
    v_msg := sqlerrm;
  end;
  reset role;
  if v_msg is distinct from 'Choose Crimson 1, 2 or 3.' then
    raise exception 'FAIL: picking the old Crimson should be refused (got %)', coalesce(v_msg, 'no error');
  end if;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', '', true);
  update public.profiles set cod_rank = 'crimson' where id = u; -- internal write (no user), like old data
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set platform = 'pc' where id = u;
  reset role;
  if (select platform from public.profiles where id = u) <> 'pc' then
    raise exception 'FAIL: a player on the old Crimson should still be able to save their profile';
  end if;
  v_checks := v_checks + 1;
  perform set_config('request.jwt.claims', '', true);

  -- New seasons require tiers by default.
  insert into public.seasons (name, status) values ('CT New ' || gen_random_uuid(), 'draft') returning id into v_new;
  if not (select crimson_tiers_required from public.seasons where id = v_new) then
    raise exception 'FAIL: a new season should require Crimson tiers';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
