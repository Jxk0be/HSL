-- Comment likes and dislikes (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); x uuid; i int := 0;
  v_checks int := 0; v_m uuid; c1 uuid; v_r record; v_notices int;
begin
  foreach x in array array[a, b, c] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '80' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'cv' || left(x::text, 6)), now(), now());
  end loop;
  select id into v_m from public.matches order by created_at desc limit 1;

  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  c1 := public.post_match_comment(v_m, 'Vote on this ' || gen_random_uuid());
  -- 1. Not on your own comment.
  begin
    perform public.vote_match_comment(c1, 1);
    raise exception 'FAIL: voted on own comment';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  select count(*) into v_notices from public.notifications;
  -- 2. Like, switch to dislike, clear; counts and my_vote follow; one vote per person.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.vote_match_comment(c1, 1);
  perform public.vote_match_comment(c1, 1);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select * into v_r from public.vote_match_comment(c1, 1);
  if v_r.likes <> 2 or v_r.dislikes <> 0 or v_r.my_vote <> 1 then raise exception 'FAIL: likes %', v_r; end if;
  select * into v_r from public.vote_match_comment(c1, -1);
  if v_r.likes <> 1 or v_r.dislikes <> 1 or v_r.my_vote <> -1 then raise exception 'FAIL: switch %', v_r; end if;
  select t.likes, t.dislikes, t.my_vote into v_r from public.match_comment_thread(v_m) t where t.id = c1;
  if v_r.likes <> 1 or v_r.dislikes <> 1 or v_r.my_vote <> -1 then raise exception 'FAIL: thread %', v_r; end if;
  select * into v_r from public.vote_match_comment(c1, 0);
  if v_r.dislikes <> 0 or v_r.my_vote <> 0 then raise exception 'FAIL: clear %', v_r; end if;
  begin
    perform public.vote_match_comment(c1, 5);
    raise exception 'FAIL: odd value';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 3. Nobody is notified; signed-out readers see counts, no vote; no direct table access.
  if (select count(*) from public.notifications) <> v_notices then raise exception 'FAIL: votes notified someone'; end if;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  select t.likes, t.my_vote into v_r from public.match_comment_thread(v_m) t where t.id = c1;
  if v_r.likes <> 1 or v_r.my_vote <> 0 then raise exception 'FAIL: anon thread %', v_r; end if;
  begin
    perform 1 from public.match_comment_votes;
    raise exception 'FAIL: read votes table';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.vote_match_comment(c1, 1);
    raise exception 'FAIL: anon voted';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 4. Deleted comments: no voting, counts hidden.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.delete_match_comment(c1);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.vote_match_comment(c1, 1);
    raise exception 'FAIL: voted on deleted';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
