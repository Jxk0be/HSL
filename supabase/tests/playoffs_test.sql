-- Double-elimination playoffs (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Generating (staff only, seeds, deadlines), quarterfinal pairings, auto-advance through both
-- brackets with the better seed at home, re-pairing when a result changes, the grand final as a
-- best-of-5 with the bracket reset, Bo5 results and forfeits, start-over rules, and standings by
-- series win %.
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 9));  -- 1..8 captains, 9 staff
  t uuid[] := '{}';
  v_season uuid;
  v_dl jsonb;
  v_n integer;
  v_checks integer := 0;
  x public.matches;
  v_maps jsonb := '[]';
  i integer;
  v_mode uuid;
  v_map uuid;
  v_x uuid;
  v_rank_a integer;
  v_rank_b integer;
begin
  foreach v_x in array u loop
    i := coalesce(i, 0) + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_x, 'authenticated', 'authenticated', v_x || '@test.hal',
            jsonb_build_object('provider_id', '74' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'po' || left(v_x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'po' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now()
   where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[9], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status, starts_on) values ('PO ' || gen_random_uuid(), 'regular', current_date) returning id into v_season;
  end if;
  update public.seasons set status = 'signups' where id = v_season;
  for i in 1 .. 8 loop
    insert into public.teams (season_id, name, tag, captain_id, status)
    values (v_season, 'PO Seed ' || i || ' ' || left(gen_random_uuid()::text, 4), 'PO' || i, u[i], 'approved')
    returning id into v_x;
    t := t || v_x;
  end loop;
  -- Nothing else in this season's playoffs may get in the way.
  delete from public.playoff_brackets where season_id = v_season;
  update public.matches set status = 'cancelled' where season_id = v_season and stage = 'playoff';
  v_dl := jsonb_build_object('WQF', now() + interval '3 days', 'WSF', now() + interval '6 days', 'LR1', now() + interval '6 days',
                             'LR2', now() + interval '10 days', 'WF', now() + interval '13 days', 'LR3', now() + interval '13 days',
                             'LF', now() + interval '17 days', 'GF', now() + interval '20 days', 'GF2', now() + interval '20 days');

  -- 1. A captain can't set up the playoffs; staff can. The quarterfinals are 1v8, 4v5, 2v7, 3v6.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.playoff_generate(v_season, t, v_dl);
    raise exception 'FAIL: a captain generated the bracket';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_n := public.playoff_generate(v_season, t, v_dl);
  reset role;
  if v_n <> 4 then raise exception 'FAIL: expected 4 quarterfinals, got %', v_n; end if;
  if (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot is not null and status <> 'cancelled') <> 'WQF1=1v8,WQF2=4v5,WQF3=2v7,WQF4=3v6' then
    raise exception 'FAIL: quarterfinal pairings';
  end if;
  if exists (select 1 from public.matches where season_id = v_season and bracket_slot = 'WQF1'
              and (best_of <> 3 or not time_tbd or play_by <> (v_dl ->> 'WQF')::timestamptz or stage <> 'playoff')) then
    raise exception 'FAIL: quarterfinal deadline / best-of';
  end if;
  v_checks := v_checks + 3;

  -- 2. Home teams win every quarterfinal: winners' semis and losers' round 1 appear.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot like 'WQF%';
  if (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot in ('WSF1', 'WSF2', 'LR1A', 'LR1B') and status <> 'cancelled')
     <> 'LR1A=5v8,LR1B=6v7,WSF1=1v4,WSF2=2v3' then
    raise exception 'FAIL: round 2 pairings %', (select string_agg(bracket_slot, ',') from public.matches where season_id = v_season and bracket_slot is not null);
  end if;
  v_checks := v_checks + 1;

  -- 3. A quarterfinal result changes before the next match starts: the next matches re-pair.
  update public.matches set winner_team_id = away_team_id, home_series = 0, away_series = 2 where season_id = v_season and bracket_slot = 'WQF1';
  if (select array_position(t, home_team_id) || 'v' || array_position(t, away_team_id) from public.matches
       where season_id = v_season and bracket_slot = 'WSF1' and status <> 'cancelled') <> '4v8'
     or (select array_position(t, home_team_id) || 'v' || array_position(t, away_team_id) from public.matches
          where season_id = v_season and bracket_slot = 'LR1A' and status <> 'cancelled') <> '1v5' then
    raise exception 'FAIL: re-pairing after a changed result';
  end if;
  update public.matches set winner_team_id = home_team_id, home_series = 2, away_series = 0 where season_id = v_season and bracket_slot = 'WQF1';
  v_checks := v_checks + 1;

  -- 4. Home teams keep winning through both brackets.
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot in ('WSF1', 'WSF2', 'LR1A', 'LR1B');
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot in ('LR2A', 'LR2B');
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot in ('WF', 'LR3');
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot = 'LF';
  -- LR2A = WSF2 loser (3) v LR1A winner (5); LR2B = WSF1 loser (4) v LR1B winner (6);
  -- WF 1v2; LR3 3v4; LF = WF loser (2) v LR3 winner (3); GF = 1 v 2.
  if (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot in ('LR2A', 'LR2B', 'WF', 'LR3', 'LF', 'GF') and status <> 'cancelled')
     <> 'GF=1v2,LF=2v3,LR2A=3v5,LR2B=4v6,LR3=3v4,WF=1v2' then
    raise exception 'FAIL: later rounds %', (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot is not null and status <> 'cancelled');
  end if;
  select * into x from public.matches where season_id = v_season and bracket_slot = 'GF' and status <> 'cancelled';
  if x.best_of <> 5 or x.play_by <> (v_dl ->> 'GF')::timestamptz then raise exception 'FAIL: grand final is not a best-of-5'; end if;
  v_checks := v_checks + 2;
  perform set_config('hal.internal', '', true);

  -- 5. The grand final as a best-of-5: 2 maps is too short; 3-1 confirms; no reset for the winners-bracket team.
  for i in 1 .. 4 loop
    v_mode := coalesce(public.series_mode_for(i), (select id from public.game_modes where active order by name limit 1));
    select map_id into v_map from public.map_modes where mode_id = v_mode limit 1;
    v_maps := v_maps || jsonb_build_object('mode_id', v_mode, 'map_id', v_map,
                                           'home_score', case when i = 3 then 100 else 250 end, 'away_score', case when i = 3 then 250 else 100 end);
  end loop;
  set local role authenticated;
  begin
    perform public.admin_set_result(x.id, jsonb_build_array(v_maps -> 0, v_maps -> 1), 'Test');
    raise exception 'FAIL: a 2-map grand final was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'A series is 3 to 5 maps%' then raise exception 'FAIL: Bo5 length message: %', sqlerrm; end if;
  end;
  perform public.admin_set_result(x.id, v_maps, 'Test');
  reset role;
  if not exists (select 1 from public.matches where id = x.id and status = 'confirmed' and home_series = 3 and away_series = 1 and winner_team_id = x.home_team_id)
     or exists (select 1 from public.matches where season_id = v_season and bracket_slot = 'GF2' and status <> 'cancelled') then
    raise exception 'FAIL: Bo5 grand final result or unexpected reset';
  end if;
  v_checks := v_checks + 2;

  -- 6. The losers-bracket team wins the grand final: a best-of-5 reset appears; overturned, it's canceled.
  perform set_config('hal.internal', 'on', true);
  update public.matches set winner_team_id = away_team_id, home_series = 1, away_series = 3 where id = x.id;
  if not exists (select 1 from public.matches where season_id = v_season and bracket_slot = 'GF2' and status = 'scheduled' and best_of = 5
                  and home_team_id = x.home_team_id and away_team_id = x.away_team_id) then
    raise exception 'FAIL: no bracket reset';
  end if;
  update public.matches set winner_team_id = home_team_id, home_series = 3, away_series = 1 where id = x.id;
  if exists (select 1 from public.matches where season_id = v_season and bracket_slot = 'GF2' and status <> 'cancelled') then
    raise exception 'FAIL: the reset stayed after the result was overturned';
  end if;
  perform set_config('hal.internal', '', true);
  v_checks := v_checks + 2;

  -- 7. A best-of-5 forfeit counts 3-0.
  update public.matches set status = 'forfeit', forfeit_team_id = away_team_id, winner_team_id = home_team_id, home_series = null, away_series = null
   where id = x.id;
  if (select maps_won from public.match_results_v where match_id = x.id and team_id = x.home_team_id) <> 3 then
    raise exception 'FAIL: a Bo5 forfeit is not 3-0';
  end if;
  v_checks := v_checks + 1;

  -- 8. Start over is refused once a playoff match has been played.
  set local role authenticated;
  begin
    perform public.playoff_generate(v_season, t, v_dl, true);
    raise exception 'FAIL: started over after matches were played';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%already been played%' then raise exception 'FAIL: start over message: %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 9. Standings rank by series win %: 1-0 (100%) is above 2-1 (66.7%) despite fewer wins.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id)
  values (v_season, 1, 'regular', t[7], t[8], now(), now(), 'confirmed', 2, 0, t[7]),
         (v_season, 1, 'regular', t[6], t[5], now(), now(), 'confirmed', 2, 0, t[6]),
         (v_season, 2, 'regular', t[6], t[4], now(), now(), 'confirmed', 2, 0, t[6]),
         (v_season, 2, 'regular', t[6], t[3], now(), now(), 'confirmed', 0, 2, t[3]);
  select rank into v_rank_a from public.division_standings(v_season) where team_id = t[7];
  select rank into v_rank_b from public.division_standings(v_season) where team_id = t[6];
  if v_rank_a > v_rank_b or (select win_pct from public.division_standings(v_season) where team_id = t[6]) <> 66.7 then
    raise exception 'FAIL: standings not by win %% (% vs %)', v_rank_a, v_rank_b;
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
