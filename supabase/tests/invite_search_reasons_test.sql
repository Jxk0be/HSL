-- Why the invite search leaves a player out (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_tag text := 'zq' || left(replace(gen_random_uuid()::text, '-', ''), 6);
  v_season uuid; v_team uuid; v_checks int := 0; v_got text; i int; v_both int;
begin
  for i in 1..6 loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u[i], 'authenticated', 'authenticated', u[i] || '@test.hal', jsonb_build_object('provider_id', 'd-' || u[i], 'full_name', v_tag || i), now(), now());
  end loop;
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('IS ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  -- 1 captain, 2 Bronze, 3 can be invited, 4 no profile, 5 banned, 6 has a team.
  update public.profiles set cod_rank = 'gold', platform = 'xbox', activision_id = v_tag || array_position(u, id) || '#1234567'
   where id = any (u) and id <> u[4];
  update public.profiles set cod_rank = 'bronze' where id = u[2];
  update public.profiles set banned_until = now() + interval '1 day' where id = u[5];
  insert into public.teams (season_id, name, tag, captain_id)
  values (v_season, 'IS ' || v_tag, 'ISQ', u[6]) returning id into v_team;

  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- The full Activision ID of a Bronze player gives the rank reason.
  select reason into v_got from public.invite_search_blocked(v_tag || '2#1234567');
  if v_got is null or v_got not like 'Their profile rank is Bronze%' then raise exception 'FAIL: Bronze (got %)', v_got; end if;
  v_checks := v_checks + 1;

  if exists (select 1 from public.invite_search_blocked(v_tag || '3')) or not exists (select 1 from public.invitable_players(v_tag || '3')) then
    raise exception 'FAIL: a player who can be invited has no reason';
  end if;
  v_checks := v_checks + 1;

  select reason into v_got from public.invite_search_blocked(v_tag || '4');
  if v_got is null or v_got not like 'Their profile isn''t finished%' then raise exception 'FAIL: unfinished (got %)', v_got; end if;
  select reason into v_got from public.invite_search_blocked(v_tag || '5');
  if v_got is distinct from 'Banned from the league.' then raise exception 'FAIL: banned (got %)', v_got; end if;
  select reason into v_got from public.invite_search_blocked(v_tag || '6');
  if v_got is distinct from format('Already on IS %s this season.', v_tag) then raise exception 'FAIL: on a team (got %)', v_got; end if;
  v_checks := v_checks + 1;

  -- Everyone but the caller is in exactly one of the two lists.
  select count(*) into v_both from (
    select id from public.invite_search_blocked(v_tag, 20) union all select id from public.invitable_players(v_tag, 20)) x;
  if v_both <> 5 or exists (select 1 from public.invite_search_blocked(v_tag, 20) b join public.invitable_players(v_tag, 20) p on p.id = b.id) then
    raise exception 'FAIL: the two lists should split the matches (got %)', v_both;
  end if;
  v_checks := v_checks + 1;
  reset role;

  if has_function_privilege('anon', 'public.invite_search_blocked(text, integer)', 'execute') then
    raise exception 'FAIL: signed-out visitors must not search';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
