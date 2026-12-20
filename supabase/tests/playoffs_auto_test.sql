-- The bracket builds itself (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Nothing until every regular-season match is settled; then the top 8 of the standings are seeded
-- and the quarterfinals are set for the playoff night (default: the Saturday after the regular
-- season, 8:30 PM ET, by 10 PM). Only Admins move the night, and moving it moves the quarterfinals.
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 11));  -- 1..9 captains, 10 staff, 11 owner
  t uuid[] := '{}';
  v_season uuid;
  v_checks integer := 0;
  v_x uuid;
  v_last uuid;
  v_seeds uuid[];
  v_start timestamptz := '2026-12-19 20:30 America/New_York'::timestamptz;
  i integer;
begin
  foreach v_x in array u loop
    i := coalesce(i, 0) + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_x, 'authenticated', 'authenticated', v_x || '@test.hal',
            jsonb_build_object('provider_id', '76' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'pa' || left(v_x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'pa' || left(id::text, 6) || '#1234567', platform = 'xbox' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[10], 'admin'), (u[11], 'owner');

  -- A fresh running season of its own (the real one steps aside inside this rolled-back block).
  update public.seasons set status = 'draft' where status in ('signups', 'regular', 'playoffs');
  insert into public.seasons (name, status, starts_on, regular_weeks)
  values ('PA ' || gen_random_uuid(), 'signups', '2026-11-16', 4) returning id into v_season;
  for i in 1 .. 9 loop
    insert into public.teams (season_id, name, tag, captain_id, status)
    values (v_season, 'PA Team ' || i || ' ' || left(gen_random_uuid()::text, 4), 'PA' || i, u[i], 'approved')
    returning id into v_x;
    t := t || v_x;
  end loop;
  update public.seasons set status = 'regular' where id = v_season;
  -- Team i plays team i+1 (and 9 plays 1).
  for i in 1 .. 9 loop
    insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
    values (v_season, 1 + (i % 4), 'regular', t[i], t[1 + (i % 9)], now() - interval '1 day', now() - interval '1 day')
    returning id into v_last;
  end loop;

  -- 1. The default playoff night: Saturday after the 4 regular weeks, 8:30 PM ET, by 10 PM.
  if (public.playoff_night(v_season) ->> 'start')::timestamptz <> v_start
     or (public.playoff_night(v_season) ->> 'start_by')::timestamptz <> v_start + interval '90 minutes' then
    raise exception 'FAIL: default playoff night %', public.playoff_night(v_season);
  end if;
  v_checks := v_checks + 1;

  -- 2. Settling all but one match builds nothing.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and stage = 'regular' and id <> v_last;
  if public.regular_matches_left(v_season) <> 1 then raise exception 'FAIL: matches left %', public.regular_matches_left(v_season); end if;
  if exists (select 1 from public.playoff_brackets where season_id = v_season) then raise exception 'FAIL: bracket before the season was settled'; end if;
  v_checks := v_checks + 2;

  -- 3. The last one settles as a forfeit: the bracket appears with the standings' top 8.
  update public.matches set status = 'forfeit', forfeit_team_id = away_team_id, winner_team_id = home_team_id where id = v_last;
  perform set_config('hal.internal', '', true);
  select seeds into v_seeds from public.playoff_brackets where season_id = v_season;
  if v_seeds is null then raise exception 'FAIL: no bracket after the last match settled'; end if;
  if v_seeds <> (select array_agg(team_id order by rank) from (select team_id, rank from public.division_standings(v_season) order by rank limit 8) x) then
    raise exception 'FAIL: seeds are not the standings top 8';
  end if;
  if (select count(*) from public.matches where season_id = v_season and bracket_slot like 'QF%' and scheduled_at = v_start and not time_tbd) <> 4 then
    raise exception 'FAIL: quarterfinals not at the playoff night';
  end if;
  if not exists (select 1 from public.audit_log where table_name = 'playoff_brackets' and row_id = (select id::text from public.playoff_brackets where season_id = v_season) and actor_role = 'system') then
    raise exception 'FAIL: no system audit row for the bracket';
  end if;
  v_checks := v_checks + 4;

  -- 4. Only Admins move the night; it moves the quarterfinals with it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_playoff_night(v_season, v_start + interval '1 day', v_start + interval '1 day 1 hour');
    raise exception 'FAIL: Staff moved the playoff night';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_playoff_night(v_season, v_start, v_start - interval '1 minute');
    raise exception 'FAIL: start-by before the start was accepted';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform public.admin_set_playoff_night(v_season, v_start + interval '1 day', v_start + interval '1 day 1 hour');
  reset role;
  if (select count(*) from public.matches where season_id = v_season and bracket_slot like 'QF%' and scheduled_at = v_start + interval '1 day') <> 4
     or ((select deadlines from public.playoff_brackets where season_id = v_season) ->> 'start_by')::timestamptz <> v_start + interval '1 day 1 hour' then
    raise exception 'FAIL: the night did not move the quarterfinals';
  end if;
  v_checks := v_checks + 3;

  -- 5. A later change to a regular-season result doesn't rebuild the bracket.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 0, away_series = 2, winner_team_id = away_team_id, forfeit_team_id = null where id = v_last;
  perform set_config('hal.internal', '', true);
  if (select seeds from public.playoff_brackets where season_id = v_season) <> v_seeds then raise exception 'FAIL: bracket rebuilt'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
