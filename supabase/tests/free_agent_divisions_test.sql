-- Free agent division tags (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid := gen_random_uuid();
  v_season uuid;
  v_asc uuid;
  v_gen uuid;
  v_aid text;
  v_div uuid;
  v_name text;
  v_n int;
  v_checks int := 0;
begin
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('FD Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;

  -- With fewer than 2 divisions nobody gets a tag (Season 1 today).
  if (select count(*) from public.divisions where season_id = v_season) < 2
     and exists (select 1 from public.free_agent_board(p_limit => 60) where division_id is not null) then
    raise exception 'FAIL: no tags while the season has fewer than 2 divisions';
  end if;
  v_checks := v_checks + 1;

  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'FD Ascension ' || left(gen_random_uuid()::text, 4), 90, 'crimson_2', 'iridescent') returning id into v_asc;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'FD Genesis ' || left(gen_random_uuid()::text, 4), 91, 'gold', 'crimson_1') returning id into v_gen;
  update public.seasons set crimson_tiers_required = false where id = v_season;

  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u, 'authenticated', 'authenticated', u || '@test.hal', jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'fd' || left(u::text, 6)), now(), now());
  v_aid := 'fd' || left(u::text, 8) || '#1234567';
  update public.profiles set activision_id = v_aid, platform = 'xbox', cod_rank = 'crimson_3', is_free_agent = true where id = u;

  -- The tag follows the profile rank.
  select division_id, division_name into v_div, v_name from public.free_agent_board(p_search => v_aid);
  if v_div is distinct from v_asc or v_name not like 'FD Ascension%' then
    raise exception 'FAIL: a Crimson 3 free agent should be tagged Ascension (got %)', v_name;
  end if;
  if public.player_division(u) is distinct from v_asc then raise exception 'FAIL: player_division disagrees with the board'; end if;
  v_checks := v_checks + 1;

  -- The filter keeps and drops the right players.
  select count(*) into v_n from public.free_agent_board(p_search => v_aid, p_division => v_gen);
  if v_n <> 0 then raise exception 'FAIL: the Genesis filter should leave out an Ascension player'; end if;
  select count(*) into v_n from public.free_agent_board(p_search => v_aid, p_division => v_asc);
  if v_n <> 1 then raise exception 'FAIL: the Ascension filter should keep an Ascension player'; end if;
  v_checks := v_checks + 1;

  -- A season snapshot wins over a later profile edit.
  insert into public.season_player_ranks (season_id, user_id, rank) values (v_season, u, 'gold')
  on conflict (season_id, user_id) do update set rank = 'gold';
  if public.player_division(u) is distinct from v_gen then
    raise exception 'FAIL: the season snapshot should decide the tag';
  end if;
  v_checks := v_checks + 1;

  -- The total count respects the filter.
  select count(*) into v_n from public.free_agent_board(p_division => v_gen, p_limit => 60);
  if v_n between 1 and 59
     and (select max(total_count) from public.free_agent_board(p_division => v_gen, p_limit => 60)) <> v_n then
    raise exception 'FAIL: total_count should count only the filtered rows';
  end if;
  v_checks := v_checks + 1;

  -- Old callers (five arguments, as the live site sends) still work.
  perform * from public.free_agent_board(null, null, null, 5, 0);
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
