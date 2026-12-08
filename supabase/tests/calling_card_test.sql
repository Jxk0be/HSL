-- Calling cards (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Players equip and clear their own card; not someone else's; only known ids (retired built-ins refused); visitors can read it.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid()];
  v_checks int := 0;
  x uuid;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'cc' || left(x::text, 6)), now(), now());
  end loop;

  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set calling_card = 'the-order' where id = u[1];
  update public.profiles set calling_card = 'zeroed-in' where id = u[2]; -- RLS: no row for someone else
  begin
    update public.profiles set calling_card = 'not-a-card' where id = u[1];
    raise exception 'FAIL: unknown card accepted';
  exception when check_violation then null;
  end;
  begin
    update public.profiles set calling_card = 'night-shift' where id = u[1];
    raise exception 'FAIL: retired card accepted';
  exception when check_violation then null;
  end;
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'the-order' then raise exception 'FAIL: could not equip'; end if;
  if (select calling_card from public.profiles where id = u[2]) is not null then raise exception 'FAIL: equipped someone else''s card'; end if;
  v_checks := v_checks + 4;

  set local role authenticated;
  update public.profiles set calling_card = null where id = u[1];
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is not null then raise exception 'FAIL: could not clear'; end if;
  update public.profiles set calling_card = 'contour' where id = u[1];
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'contour' then raise exception 'FAIL: visitors cannot read it'; end if;
  reset role;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
