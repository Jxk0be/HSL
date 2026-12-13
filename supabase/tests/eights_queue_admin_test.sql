-- 8s queue controls for Admin and Staff (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  staff uuid := gen_random_uuid();
  caster uuid := gen_random_uuid();
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  c uuid := gen_random_uuid();
  x uuid;
  v_match uuid;
  v_n integer;
  v_text text;
  v_checks integer := 0;
begin
  foreach x in array array[staff, caster, a, b, c] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'q8' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'q8' || left(id::text, 6) || '#1234567'
   where id in (staff, caster, a, b, c);
  insert into public.staff_roles (user_id, role) values (staff, 'admin'), (caster, 'caster');
  delete from public.eights_queue where true;
  insert into public.eights_queue (user_id, joined_at)
  values (a, now() - interval '3 minutes'), (b, now() - interval '2 minutes'), (c, now() - interval '3 hours');

  -- Logged out: no access at all.
  if has_function_privilege('anon', 'public.admin_eights_queue()', 'execute')
     or has_function_privilege('anon', 'public.admin_eights_remove_from_queue(uuid)', 'execute')
     or has_function_privilege('anon', 'public.admin_eights_clear_queue()', 'execute') then
    raise exception 'FAIL: anon can run the queue controls';
  end if;
  v_checks := v_checks + 1;

  -- Casters and players are refused.
  foreach x in array array[caster, a] loop
    perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      perform * from public.admin_eights_queue();
      raise exception 'FAIL: non-staff read the queue list';
    exception when insufficient_privilege then null; end;
    begin
      perform public.admin_eights_remove_from_queue(b);
      raise exception 'FAIL: non-staff removed a player';
    exception when insufficient_privilege then null; end;
    begin
      perform public.admin_eights_clear_queue();
      raise exception 'FAIL: non-staff cleared the queue';
    exception when insufficient_privilege then null; end;
    reset role;
    v_checks := v_checks + 1;
  end loop;

  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);

  -- Staff see the queue in join order, without expired spots.
  set local role authenticated;
  select string_agg(q.user_id::text, ',' order by q.joined_at), count(*) into v_text, v_n from public.admin_eights_queue() q;
  reset role;
  if v_n <> 2 or v_text <> a || ',' || b then raise exception 'FAIL: wrong queue list: %', v_text; end if;
  v_checks := v_checks + 1;

  -- Removing one player leaves the rest.
  set local role authenticated;
  perform public.admin_eights_remove_from_queue(a);
  reset role;
  if exists (select 1 from public.eights_queue where user_id = a) or not exists (select 1 from public.eights_queue where user_id = b) then
    raise exception 'FAIL: removed the wrong player';
  end if;
  v_checks := v_checks + 1;

  select l.summary into v_text from public.audit_log_public l where l.table_name = 'eights_queue' and l.row_id = a::text;
  if v_text is null or v_text not like 'Staff % removed q8%#1234567 from the 8s queue' then raise exception 'FAIL: remove summary: %', v_text; end if;
  v_checks := v_checks + 1;

  -- Someone who already left (or whose match started) can't be removed.
  set local role authenticated;
  begin
    perform public.admin_eights_remove_from_queue(a);
    raise exception 'FAIL: removed a player who was not queued' using errcode = 'XX000';
  exception when raise_exception then null; end;
  reset role;
  v_checks := v_checks + 1;

  -- Clearing empties the queue, counts only live spots and leaves a started match alone.
  insert into public.eights_matches (number, status, vote_ends_at)
  overriding system value values (999998, 'voting', now() + interval '1 minute') returning id into v_match;
  insert into public.eights_players (match_id, user_id) values (v_match, a);
  set local role authenticated;
  v_n := public.admin_eights_clear_queue();
  reset role;
  if v_n <> 1 then raise exception 'FAIL: cleared count %', v_n; end if;
  if exists (select 1 from public.eights_queue) then raise exception 'FAIL: queue not empty'; end if;
  v_checks := v_checks + 1;
  if not exists (select 1 from public.eights_matches m join public.eights_players ep on ep.match_id = m.id where m.id = v_match and m.status = 'voting') then
    raise exception 'FAIL: clearing touched a started match';
  end if;
  v_checks := v_checks + 1;
  select l.summary into v_text from public.audit_log_public l where l.table_name = 'eights_queue' and l.row_id = 'all' order by l.id desc limit 1;
  if v_text is null or v_text not like 'Staff % cleared the 8s queue (1 player)' then raise exception 'FAIL: clear summary: %', v_text; end if;
  v_checks := v_checks + 1;

  -- A player can rejoin after being removed from the queue.
  if (public.eights_join(b) ->> 'status') <> 'queued' then raise exception 'FAIL: cannot rejoin'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
