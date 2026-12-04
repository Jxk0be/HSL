-- division_standings(season, null) is the whole league (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Teams in a division show up both in league-wide standings and in their division's standings.
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  v_season uuid; v_div uuid; v_ta uuid; v_tb uuid;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array array[a, b] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'sl' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'sl' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now()
   where id in (a, b);

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('SL ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.divisions (season_id, name, tier) values (v_season, 'SL Div ' || left(gen_random_uuid()::text, 4), 9) returning id into v_div;
  insert into public.teams (season_id, division_id, name, tag, captain_id, status)
  values (v_season, v_div, 'SL A ' || left(gen_random_uuid()::text, 4), 'SLA', a, 'approved') returning id into v_ta;
  insert into public.teams (season_id, division_id, name, tag, captain_id, status)
  values (v_season, v_div, 'SL B ' || left(gen_random_uuid()::text, 4), 'SLB', b, 'approved') returning id into v_tb;

  -- 1. League-wide (no division) includes teams that are in a division.
  if (select count(*) from public.division_standings(v_season) where team_id in (v_ta, v_tb)) <> 2 then
    raise exception 'FAIL: league-wide standings left out teams in a division';
  end if;
  v_checks := v_checks + 1;
  -- 2. The division's own table still works and only has its teams.
  if (select count(*) from public.division_standings(v_season, v_div)) <> 2 then
    raise exception 'FAIL: division standings wrong';
  end if;
  v_checks := v_checks + 1;
  -- 3. Anonymous visitors get the same league table.
  set local role anon;
  if (select count(*) from public.division_standings(v_season) where team_id in (v_ta, v_tb)) <> 2 then
    raise exception 'FAIL: anon league-wide standings';
  end if;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
