-- league_records tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Read-only checks against the live data: shape, ordering, the K/D bar and anon access.
do $test$
declare
  r jsonb;
  s jsonb;
  v_season uuid;
  v_checks int := 0;
  k text;
begin
  r := public.league_records();
  foreach k in array array['kills_map', 'kills_match', 'kd_match', 'kills_season', 'kills_total', 'kd_total', 'map_wins', 'maps_played', 'win_streak', 'team_season'] loop
    if jsonb_typeof(r -> k) <> 'array' then raise exception 'FAIL: % is not a list', k; end if;
    if jsonb_array_length(r -> k) > 5 then raise exception 'FAIL: % has more than 5 entries', k; end if;
  end loop;
  v_checks := v_checks + 1;

  if (r ->> 'min_kd_maps')::int <> 10 then raise exception 'FAIL: all-time K/D bar should be 10 maps, got %', r ->> 'min_kd_maps'; end if;
  if exists (select 1 from jsonb_array_elements(r -> 'kd_total') e where (e ->> 'maps')::int < 10) then
    raise exception 'FAIL: a player under the K/D bar is listed';
  end if;
  if exists (select 1 from jsonb_array_elements(r -> 'kd_match') e where (e ->> 'maps')::int < 2) then
    raise exception 'FAIL: a one-map match is listed for best match K/D';
  end if;
  v_checks := v_checks + 1;

  -- Ordered by the stat, ranks 1..n.
  if exists (
    select 1 from jsonb_array_elements(r -> 'kills_map') with ordinality a(e, i)
      join jsonb_array_elements(r -> 'kills_map') with ordinality b(e, i) on b.i = a.i + 1
     where (a.e ->> 'kills')::int < (b.e ->> 'kills')::int or (a.e ->> 'ord')::int <> a.i
  ) then raise exception 'FAIL: kills_map is out of order'; end if;
  v_checks := v_checks + 1;

  -- One season: its own bar (1..5) and only that season's lines.
  select id into v_season from public.seasons where status in ('regular', 'playoffs', 'complete') order by created_at desc limit 1;
  if v_season is not null then
    s := public.league_records(v_season);
    if (s ->> 'season_id')::uuid <> v_season then raise exception 'FAIL: season_id not echoed'; end if;
    if (s ->> 'min_kd_maps')::int not between 1 and 5 then raise exception 'FAIL: season K/D bar out of range: %', s ->> 'min_kd_maps'; end if;
    if exists (select 1 from jsonb_array_elements(s -> 'kills_match') e
                where not exists (select 1 from public.matches m where m.id = (e ->> 'match_id')::uuid and m.season_id = v_season)) then
      raise exception 'FAIL: a match from another season is listed';
    end if;
    v_checks := v_checks + 1;
  end if;

  -- Hidden players never show.
  if exists (select 1 from public.leaderboard_hidden h, jsonb_array_elements(r -> 'kills_total') e where h.player_key = e ->> 'player_key') then
    raise exception 'FAIL: a hidden player is listed';
  end if;
  v_checks := v_checks + 1;

  -- Logged out works.
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  r := public.league_records();
  reset role;
  if r is null then raise exception 'FAIL: anon could not read the records'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
