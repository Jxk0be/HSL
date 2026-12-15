-- Division rank ranges and per-season rank snapshots (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid := gen_random_uuid();
  v_season uuid;
  v_asc uuid;
  v_gen uuid;
  v_open uuid;
  v_checks int := 0;
  v_rank public.cod_rank;
  v_ok boolean;
begin
  -- Season 1's divisions have no range, so nothing about Season 1 changes.
  if exists (select 1 from public.divisions d join public.seasons s on s.id = d.season_id
              where s.name = 'Season 1' and (d.min_rank is not null or d.max_rank is not null)) then
    raise exception 'FAIL: Season 1 divisions must not have a rank range';
  end if;
  v_checks := v_checks + 1;

  insert into public.seasons (name, status) values ('DR Test ' || gen_random_uuid(), 'draft') returning id into v_season;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'Ascension', 1, 'crimson_2', 'iridescent') returning id into v_asc;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'Genesis', 2, 'gold', 'crimson_1') returning id into v_gen;

  -- Ranks land in the right division.
  if public.division_for_rank(v_season, 'gold') is distinct from v_gen
     or public.division_for_rank(v_season, 'crimson_1') is distinct from v_gen
     or public.division_for_rank(v_season, 'crimson_2') is distinct from v_asc
     or public.division_for_rank(v_season, 'iridescent') is distinct from v_asc then
    raise exception 'FAIL: ranks are placed in the wrong division';
  end if;
  v_checks := v_checks + 1;

  -- Ranks outside every range and the old Crimson have no division.
  if public.division_for_rank(v_season, 'silver') is not null
     or public.division_for_rank(v_season, 'top250') is not null
     or public.division_for_rank(v_season, 'crimson') is not null
     or public.division_for_rank(v_season, null) is not null then
    raise exception 'FAIL: silver / top250 / old crimson / null should have no division';
  end if;
  v_checks := v_checks + 1;

  -- An overlapping range is refused.
  v_ok := false;
  begin
    insert into public.divisions (season_id, name, tier, min_rank, max_rank) values (v_season, 'Clash', 3, 'crimson_1', 'crimson_3');
  exception when sqlstate 'P0001' then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: overlapping ranges should be refused'; end if;
  v_ok := false;
  begin
    update public.divisions set max_rank = 'crimson_2' where id = v_gen;
  exception when sqlstate 'P0001' then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: widening into another range should be refused'; end if;
  v_checks := v_checks + 1;

  -- min above max and the old Crimson as a bound are refused.
  v_ok := false;
  begin
    update public.divisions set min_rank = 'iridescent', max_rank = 'crimson_2' where id = v_asc;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: min above max should be refused'; end if;
  v_ok := false;
  begin
    update public.divisions set min_rank = 'crimson' where id = v_asc;
  exception when check_violation then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: the old Crimson as a bound should be refused'; end if;
  v_checks := v_checks + 1;

  -- A division without a range doesn't clash, and a ranged one wins over it; it catches the rest.
  insert into public.divisions (season_id, name, tier) values (v_season, 'Open', 3) returning id into v_open;
  if public.division_for_rank(v_season, 'gold') is distinct from v_gen
     or public.division_for_rank(v_season, 'silver') is distinct from v_open
     or public.division_for_rank(v_season, 'crimson') is distinct from v_open then
    raise exception 'FAIL: an open division should only catch what no range takes';
  end if;
  v_checks := v_checks + 1;

  -- Snapshots: recorded when posting as a free agent.
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u, 'authenticated', 'authenticated', u || '@test.hal', jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'dr' || left(u::text, 6)), now(), now());
  update public.profiles set activision_id = 'dr' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'crimson_1'
   where id = u;
  insert into public.free_agent_posts (user_id, season_id, platform, availability) values (u, v_season, 'xbox', 'Evenings');
  select rank into v_rank from public.season_player_ranks where season_id = v_season and user_id = u;
  if v_rank is distinct from 'crimson_1' then raise exception 'FAIL: posting should record the rank (got %)', v_rank; end if;
  v_checks := v_checks + 1;

  -- Before the season plays, a later post refreshes it.
  update public.profiles set cod_rank = 'crimson_3' where id = u;
  update public.free_agent_posts set availability = 'Weekends' where user_id = u and season_id = v_season;
  select rank into v_rank from public.season_player_ranks where season_id = v_season and user_id = u;
  if v_rank is distinct from 'crimson_3' then raise exception 'FAIL: the snapshot should refresh during signups (got %)', v_rank; end if;
  v_checks := v_checks + 1;

  -- Editing the rank alone changes nothing.
  update public.profiles set cod_rank = 'gold' where id = u;
  select rank into v_rank from public.season_player_ranks where season_id = v_season and user_id = u;
  if v_rank is distinct from 'crimson_3' then raise exception 'FAIL: a profile edit should not change the snapshot'; end if;
  v_checks := v_checks + 1;

  -- Once the season plays, the snapshot is frozen.
  update public.seasons set status = 'complete' where id = v_season;
  perform public.record_season_rank(v_season, u);
  select rank into v_rank from public.season_player_ranks where season_id = v_season and user_id = u;
  if v_rank is distinct from 'crimson_3' then raise exception 'FAIL: the snapshot should be frozen once the season plays'; end if;
  v_checks := v_checks + 1;

  -- Players can't write snapshots, and only see their own.
  if has_table_privilege('authenticated', 'public.season_player_ranks', 'insert')
     or has_table_privilege('authenticated', 'public.season_player_ranks', 'update')
     or has_table_privilege('anon', 'public.season_player_ranks', 'select') then
    raise exception 'FAIL: snapshot privileges are too wide';
  end if;
  if has_function_privilege('authenticated', 'public.record_season_rank(uuid, uuid)', 'execute') then
    raise exception 'FAIL: record_season_rank must be internal';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
