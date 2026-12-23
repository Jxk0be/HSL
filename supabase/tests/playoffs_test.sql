-- Single-elimination playoffs in one night (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Generating (Admins only, seeds, start time), quarterfinal pairings as fixed-time matches at the
-- start time, auto-advance with the better seed at home, re-pairing when a result changes, semifinals best-of-5 and the final
-- best-of-7 with their CDL mode orders, Bo7 results and forfeits, start-over rules, no emergency subs or reschedules in
-- the playoffs or after the roster lock, and standings by series win %.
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
  insert into public.staff_roles (user_id, role) values (u[9], 'owner');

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
  update public.matches set status = 'cancelled', bracket_slot = null where season_id = v_season and stage = 'playoff';
  v_dl := jsonb_build_object('start', now() + interval '3 days', 'start_by', now() + interval '3 days 90 minutes');

  -- 1. A captain can't set up the playoffs; an Admin can. The quarterfinals are 1v8, 4v5, 2v7, 3v6,
  --    all set for the start time, with the latest time teams can agree on as play_by.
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
  begin
    perform public.playoff_generate(v_season, t, jsonb_build_object('start', now() + interval '3 days', 'start_by', now() + interval '2 days'));
    raise exception 'FAIL: start-by before the start was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%must start by%' then raise exception 'FAIL: start-by message: %', sqlerrm; end if;
  end;
  v_n := public.playoff_generate(v_season, t, v_dl);
  reset role;
  if v_n <> 4 then raise exception 'FAIL: expected 4 quarterfinals, got %', v_n; end if;
  if (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot is not null and status <> 'cancelled') <> 'QF1=1v8,QF2=4v5,QF3=2v7,QF4=3v6' then
    raise exception 'FAIL: quarterfinal pairings';
  end if;
  if exists (select 1 from public.matches where season_id = v_season and bracket_slot like 'QF%'
              and (best_of <> 5 or time_tbd or play_by is distinct from public.playoff_time_limit((v_dl ->> 'start')::timestamptz, (v_dl ->> 'start_by')::timestamptz, 'America/New_York') or scheduled_at <> (v_dl ->> 'start')::timestamptz
                   or playoff_round <> 1 or stage <> 'playoff')) then
    raise exception 'FAIL: quarterfinal time / best-of';
  end if;
  if (select format from public.playoff_brackets where season_id = v_season) <> 'single_elim_8' then
    raise exception 'FAIL: bracket format';
  end if;
  v_checks := v_checks + 5;

  -- 2. No emergency subs and no reschedule requests in the playoffs.
  select * into x from public.matches where season_id = v_season and bracket_slot = 'QF1';
  if public.esub_block_reason(x.id) not like '%playoffs%' then raise exception 'FAIL: playoff esub reason'; end if;
  begin
    insert into public.reschedule_requests (match_id, requested_by_team_id, requested_by, proposed_at)
    values (x.id, x.home_team_id, u[1], x.scheduled_at + interval '1 hour');
    raise exception 'FAIL: a playoff reschedule was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%can''t be rescheduled%' then raise exception 'FAIL: reschedule message: %', sqlerrm; end if;
  end;
  v_checks := v_checks + 2;

  -- 3. Home teams win every quarterfinal: the semifinals appear, 1v4 and 2v3, straight away.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot like 'QF%';
  if (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot like 'SF%' and status <> 'cancelled')
     <> 'SF1=1v4,SF2=2v3' then
    raise exception 'FAIL: semifinal pairings %', (select string_agg(bracket_slot, ',') from public.matches where season_id = v_season and bracket_slot is not null);
  end if;
  if exists (select 1 from public.matches where season_id = v_season and bracket_slot like 'SF%'
              and (time_tbd or play_by is distinct from public.playoff_time_limit((v_dl ->> 'start')::timestamptz, (v_dl ->> 'start_by')::timestamptz, 'America/New_York') or scheduled_at < (v_dl ->> 'start')::timestamptz or playoff_round <> 2)) then
    raise exception 'FAIL: semifinal time';
  end if;
  v_checks := v_checks + 2;

  -- 4. A quarterfinal result changes before the semifinal starts: it re-pairs (8 is the worse seed, so away).
  update public.matches set winner_team_id = away_team_id, home_series = 0, away_series = 2 where season_id = v_season and bracket_slot = 'QF1';
  if (select array_position(t, home_team_id) || 'v' || array_position(t, away_team_id) from public.matches
       where season_id = v_season and bracket_slot = 'SF1' and status <> 'cancelled') <> '4v8' then
    raise exception 'FAIL: re-pairing after a changed result';
  end if;
  update public.matches set winner_team_id = home_team_id, home_series = 2, away_series = 0 where season_id = v_season and bracket_slot = 'QF1';
  v_checks := v_checks + 1;

  -- 5. Semifinals are best of 5. The away teams win both: the final is 3 (better seed, home) v 4, best of 7.
  if exists (select 1 from public.matches where season_id = v_season and bracket_slot like 'SF%' and status <> 'cancelled' and best_of <> 5) then
    raise exception 'FAIL: semifinals are not best of 5';
  end if;
  update public.matches set status = 'confirmed', home_series = 0, away_series = 2, winner_team_id = away_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot like 'SF%';
  select * into x from public.matches where season_id = v_season and bracket_slot = 'F' and status <> 'cancelled';
  if x.id is null or array_position(t, x.home_team_id) <> 3 or array_position(t, x.away_team_id) <> 4
     or x.best_of <> 7 or x.playoff_round <> 3 or x.time_tbd then
    raise exception 'FAIL: final %', (select string_agg(bracket_slot || '=' || array_position(t, home_team_id) || 'v' || array_position(t, away_team_id), ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot is not null and status <> 'cancelled');
  end if;
  if (select count(*) from public.matches where season_id = v_season and bracket_slot is not null and status <> 'cancelled') <> 7 then
    raise exception 'FAIL: expected 7 bracket matches';
  end if;
  if public.season_champion(v_season) is not null then raise exception 'FAIL: champion before the final'; end if;
  v_checks := v_checks + 4;
  perform set_config('hal.internal', '', true);

  -- Mode orders: every round follows the CDL order. A best-of-3 quarterfinal (Season 1) keeps its 3 maps and its veto.
  if (select public.match_mode_slots(id) from public.matches where season_id = v_season and bracket_slot = 'QF1') <> '{1,3,2,1,3}'
     or (select public.match_mode_slots(id) from public.matches where season_id = v_season and bracket_slot = 'SF1' and status <> 'cancelled') <> '{1,3,2,1,3}'
     or public.match_mode_slots(x.id) <> '{1,3,2,1,3,2,3}' then
    raise exception 'FAIL: playoff mode orders';
  end if;
  if (select public.veto_template_for(m) from public.matches m where season_id = v_season and bracket_slot = 'QF1') <> 'bo5' then
    raise exception 'FAIL: quarterfinal veto order';
  end if;
  perform set_config('hal.internal', 'on', true);
  update public.matches set best_of = 3 where season_id = v_season and bracket_slot = 'QF4';
  perform set_config('hal.internal', '', true);
  if (select public.match_mode_slots(id) from public.matches where season_id = v_season and bracket_slot = 'QF4') <> '{1,3,2}'
     or (select public.veto_template_for(m) from public.matches m where season_id = v_season and bracket_slot = 'QF4') <> 'bo3_quarterfinal' then
    raise exception 'FAIL: an older best-of-3 quarterfinal changed';
  end if;
  v_checks := v_checks + 3;

  -- 6. The final as a best-of-7: 3 maps is too short; 4-1 confirms and names the champion.
  for i in 1 .. 5 loop
    v_mode := coalesce(public.match_mode_for(x.id, i), (select id from public.game_modes where active order by name limit 1));
    select map_id into v_map from public.map_modes where mode_id = v_mode limit 1;
    v_maps := v_maps || jsonb_build_object('mode_id', v_mode, 'map_id', v_map,
                                           'home_score', case when i = 3 then 100 else 250 end, 'away_score', case when i = 3 then 250 else 100 end);
  end loop;
  set local role authenticated;
  begin
    perform public.admin_set_result(x.id, jsonb_build_array(v_maps -> 0, v_maps -> 1, v_maps -> 2), 'Test');
    raise exception 'FAIL: a 3-map final was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'A series is 4 to 7 maps%' then raise exception 'FAIL: Bo7 length message: %', sqlerrm; end if;
  end;
  -- Map 2 of a playoff series is S&D: Hijack there is refused.
  begin
    perform public.admin_set_result(x.id, jsonb_set(v_maps, '{1,mode_id}', to_jsonb((select id from public.game_modes where series_slot = 2))), 'Test');
    raise exception 'FAIL: wrong mode on map 2 was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'Map 2 is always%' then raise exception 'FAIL: mode order message: %', sqlerrm; end if;
  end;
  perform public.admin_set_result(x.id, v_maps, 'Test');
  reset role;
  if not exists (select 1 from public.matches where id = x.id and status = 'confirmed' and home_series = 4 and away_series = 1 and winner_team_id = x.home_team_id) then
    raise exception 'FAIL: Bo7 final result';
  end if;
  if public.season_champion(v_season) is distinct from x.home_team_id then raise exception 'FAIL: champion is not the final winner'; end if;
  v_checks := v_checks + 3;

  -- 7. A best-of-7 forfeit counts 4-0.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'forfeit', forfeit_team_id = away_team_id, winner_team_id = home_team_id, home_series = null, away_series = null
   where id = x.id;
  perform set_config('hal.internal', '', true);
  if (select maps_won from public.match_results_v where match_id = x.id and team_id = x.home_team_id) <> 4 then
    raise exception 'FAIL: a Bo7 forfeit is not 4-0';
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

  -- 9. Once rosters lock, regular-season matches take no emergency subs either.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, 'regular', t[5], t[6], now() + interval '2 days', now() + interval '2 days') returning * into x;
  update public.seasons set roster_lock_at = now() + interval '1 day' where id = v_season;
  if public.esub_block_reason(x.id) is not null then raise exception 'FAIL: esub blocked before the lock'; end if;
  update public.seasons set roster_lock_at = now() - interval '1 minute' where id = v_season;
  if public.esub_block_reason(x.id) not like 'Rosters are locked%' then raise exception 'FAIL: esub allowed after the lock'; end if;
  v_checks := v_checks + 2;

  -- 10. Standings rank by series win %: 1-0 (100%) is above 2-1 (66.7%) despite fewer wins.
  -- (Playoff results count in the standings too, so this script's own are left out of the example.)
  update public.matches set counted = false where season_id = v_season and stage = 'playoff';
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
