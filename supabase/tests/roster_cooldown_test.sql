-- Rule 3.11 tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- A player who leaves a team waits 1 day before joining another team in the same division;
-- leaves before the Nov 30 2026 reset don't count; other divisions are never blocked.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_season uuid;
  v_div uuid; v_div2 uuid;
  v_a uuid; v_b uuid; v_c uuid;
  v_checks int := 0;
  x uuid;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'rc' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'rc' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now(), cod_rank = 'gold'
   where id = any (u);

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Cooldown ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.divisions (season_id, name, tier) values (v_season, 'RC One ' || left(gen_random_uuid()::text, 4), 90) returning id into v_div;
  insert into public.divisions (season_id, name, tier) values (v_season, 'RC Two ' || left(gen_random_uuid()::text, 4), 91) returning id into v_div2;

  insert into public.teams (season_id, division_id, name, tag, captain_id, status) values (v_season, v_div, 'RC A ' || left(gen_random_uuid()::text, 4), 'RCA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, division_id, name, tag, captain_id, status) values (v_season, v_div, 'RC B ' || left(gen_random_uuid()::text, 4), 'RCB', u[2], 'approved') returning id into v_b;
  insert into public.teams (season_id, division_id, name, tag, captain_id, status) values (v_season, v_div2, 'RC C ' || left(gen_random_uuid()::text, 4), 'RCC', u[3], 'approved') returning id into v_c;
  insert into public.team_members (team_id, user_id, role) values (v_a, u[4], 'sub');

  -- Leave team A just now (internal write, as the leave RPCs do).
  perform set_config('hal.internal', 'on', true);
  update public.team_members set left_at = now() where team_id = v_a and user_id = u[4];
  perform set_config('hal.internal', '', true);

  -- Same division within a day: refused with the 24-hour message.
  begin
    insert into public.team_members (team_id, user_id, role) values (v_b, u[4], 'sub');
    raise exception 'FAIL: joined a same-division team right after leaving';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%24 hours%' then raise exception 'FAIL: unexpected error: %', sqlerrm; end if;
  end;
  v_checks := v_checks + 1;

  -- Another division: allowed right away.
  insert into public.team_members (team_id, user_id, role) values (v_c, u[4], 'sub');
  perform set_config('hal.internal', 'on', true);
  -- (Leaving division 2 doesn't block division 1.)
  update public.team_members set left_at = now() where team_id = v_c and user_id = u[4];
  perform set_config('hal.internal', '', true);
  v_checks := v_checks + 1;

  -- More than a day after leaving: allowed.
  perform set_config('hal.internal', 'on', true);
  update public.team_members set left_at = now() - interval '25 hours' where team_id = v_a and user_id = u[4];
  perform set_config('hal.internal', '', true);
  insert into public.team_members (team_id, user_id, role) values (v_b, u[4], 'sub');
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
