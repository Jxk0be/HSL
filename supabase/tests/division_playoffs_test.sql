-- Playoffs and champions per division (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- One season: division A with 8 teams, B with 6 (two byes), C with 4 (four byes), D with 1 (no playoffs).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 20));  -- 1..19 captains, 20 owner
  t uuid[] := '{}';
  v_div uuid[] := '{}';
  v_sizes integer[] := array[8, 6, 4, 1];
  v_season uuid;
  v_x uuid;
  v_y uuid;
  v_picks jsonb;
  v_seeds uuid[];
  v_end jsonb;
  v_text text;
  d integer;
  i integer;
  k integer;
  v_checks integer := 0;
begin
  foreach v_x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_x, 'authenticated', 'authenticated', v_x || '@test.hal', jsonb_build_object('provider_id', 'dp-' || v_x, 'full_name', 'dp' || left(v_x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'dp' || left(id::text, 6) || '#1234567', platform = 'xbox' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[20], 'owner');

  update public.seasons set status = 'draft' where status in ('signups', 'regular', 'playoffs');
  insert into public.seasons (name, status, starts_on, regular_weeks) values ('DP ' || gen_random_uuid(), 'signups', '2026-11-16', 4) returning id into v_season;
  perform set_config('hal.internal', 'on', true);
  for d in 1 .. 4 loop
    insert into public.divisions (season_id, name, tier) values (v_season, 'Div ' || chr(64 + d), d) returning id into v_x;
    v_div := v_div || v_x;
    for i in 1 .. v_sizes[d] loop
      k := cardinality(t) + 1;
      insert into public.teams (season_id, division_id, requested_division_id, name, tag, captain_id, status)
      values (v_season, v_div[d], v_div[d], 'DP ' || chr(64 + d) || i || ' ' || left(v_season::text, 4), 'D' || chr(64 + d) || i, u[k], 'approved') returning id into v_x;
      t := t || v_x;
    end loop;
  end loop;
  update public.seasons set status = 'regular' where id = v_season;
  -- Every team i beats every team after it in its division, so the seeds are the order above.
  insert into public.matches (season_id, division_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
  select v_season, a.division_id, 1, 'regular', a.id, b.id, now() - interval '1 day', now() - interval '1 day'
    from public.teams a join public.teams b on b.division_id = a.division_id and b.tag > a.tag
   where a.season_id = v_season;

  -- 1. A division's bracket is made when that division is settled, whatever the others still play.
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and division_id = v_div[1];
  if (select array_agg(division_id) from public.playoff_brackets where season_id = v_season) <> array[v_div[1]]
     or (select seeds from public.playoff_brackets where season_id = v_season) <> t[1:8]
     or public.regular_matches_left(v_season, v_div[1]) <> 0 or public.regular_matches_left(v_season) <> 15 + 6 then
    raise exception 'FAIL: first division bracket';
  end if;
  v_checks := v_checks + 1;

  -- 2. The others follow; the division with one team has none.
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and division_id in (v_div[2], v_div[3]) and stage = 'regular';
  if (select count(*) from public.playoff_brackets where season_id = v_season) <> 3 then raise exception 'FAIL: brackets'; end if;
  v_checks := v_checks + 1;

  -- 3. Byes: 6 teams play QF2 (4v5) and QF4 (3v6); 4 teams start at the semifinals, on the playoff night.
  if (select string_agg(m.bracket_slot || ':' || h.tag || a.tag, ' ' order by m.bracket_slot) from public.matches m
        join public.teams h on h.id = m.home_team_id join public.teams a on a.id = m.away_team_id
       where m.season_id = v_season and m.bracket_slot is not null and m.division_id = v_div[2]) <> 'QF2:DB4DB5 QF4:DB3DB6' then
    raise exception 'FAIL: 6 team bracket';
  end if;
  if (select string_agg(m.bracket_slot || ':' || h.tag || a.tag, ' ' order by m.bracket_slot) from public.matches m
        join public.teams h on h.id = m.home_team_id join public.teams a on a.id = m.away_team_id
       where m.season_id = v_season and m.bracket_slot is not null and m.division_id = v_div[3]) <> 'SF1:DC1DC4 SF2:DC2DC3' then
    raise exception 'FAIL: 4 team bracket';
  end if;
  v_checks := v_checks + 1;

  -- 4. Moving the night moves every first match, the 4-team division's semifinals included.
  update public.seasons set playoffs_start_at = now() + interval '2 days', playoffs_start_by = now() + interval '2 days 1 hour' where id = v_season;
  update public.playoff_brackets set deadlines = public.playoff_night(v_season) where season_id = v_season;
  update public.matches set default_at = now() + interval '2 days', scheduled_at = now() + interval '2 days' where season_id = v_season and bracket_slot is not null;
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[20], 'role', 'authenticated')::text, true);
  perform public.admin_set_playoff_night(v_season, now() + interval '3 days', now() + interval '3 days 1 hour');
  if (select count(*) from public.matches where season_id = v_season and bracket_slot is not null and scheduled_at = now() + interval '3 days') <> 4 + 2 + 2 then
    raise exception 'FAIL: night';
  end if;
  v_checks := v_checks + 1;

  -- 5. Other seeds for one division leave the others alone; every seed has to be from that division.
  begin
    perform public.playoff_generate(v_season, t[1:5] || t[9], public.playoff_night(v_season), true);
    raise exception 'FAIL: wrong number of seeds';
  exception when sqlstate 'P0001' then if sqlerrm not like 'Pick 8 different%' then raise; end if; end;
  begin
    perform public.playoff_generate(v_season, t[1:7] || t[9], public.playoff_night(v_season), true);
    raise exception 'FAIL: seed from another division';
  exception when sqlstate 'P0001' then if sqlerrm not like 'Every seed must be a team in Div A%' then raise; end if; end;
  select seeds into v_seeds from public.playoff_brackets where division_id = v_div[1];
  perform public.playoff_generate(v_season, array[t[10], t[9]] || t[11:14], public.playoff_night(v_season), true);
  if (select seeds[1] from public.playoff_brackets where division_id = v_div[2]) <> t[10]
     or (select seeds from public.playoff_brackets where division_id = v_div[1]) <> v_seeds
     or (select count(*) from public.matches where season_id = v_season and bracket_slot is not null and status <> 'cancelled') <> 8 then
    raise exception 'FAIL: change seeds';
  end if;
  perform public.playoff_generate(v_season, t[9:14], public.playoff_night(v_season), true);
  v_checks := v_checks + 1;

  -- 6. Pick'em per division: a bye needs no pick and can't be changed.
  v_picks := jsonb_build_object('QF1', t[1], 'QF2', t[4], 'QF3', t[2], 'QF4', t[3], 'SF1', t[1], 'SF2', t[2], 'F', t[1]);
  perform public.pickem_save_bracket(v_season, v_picks, 5);                    -- no division: the top one
  perform public.pickem_save_bracket(v_season, jsonb_build_object('QF1', t[14], 'QF2', t[12], 'QF4', t[11], 'SF1', t[9], 'SF2', t[10], 'F', t[10]), 4, v_div[2]);
  if (select count(*) from public.pickem_brackets where user_id = u[20]) <> 2
     or (select p.picks ->> 'QF1' from public.pickem_brackets p join public.playoff_brackets b on b.id = p.bracket_id where b.division_id = v_div[2]) <> t[9]::text then
    raise exception 'FAIL: pickem save';
  end if;
  begin
    perform public.pickem_save_bracket(v_season, v_picks, 5, v_div[3]);
    raise exception 'FAIL: picks from another division';
  exception when sqlstate 'P0001' then if sqlerrm like 'FAIL%' then raise; end if; end;
  v_checks := v_checks + 1;

  -- 7. Division A plays on: its semifinals, final and champion, without touching the others.
  perform set_config('request.jwt.claims', '', true);
  perform set_config('hal.internal', 'on', true);
  for i in 1 .. 3 loop
    update public.matches set status = 'confirmed', home_series = 2, away_series = 1, winner_team_id = home_team_id, confirmed_at = now()
     where season_id = v_season and division_id = v_div[1] and playoff_round = i and bracket_slot is not null;
  end loop;
  if (select team_id from public.season_champions(v_season)) <> t[1]
     or public.season_champion(v_season) is not null
     or public.season_champion_problem(v_season) not like 'Div B: %'
     or (select count(*) from public.matches where season_id = v_season and division_id = v_div[2] and bracket_slot is not null and status <> 'cancelled') <> 2 then
    raise exception 'FAIL: first champion %', public.season_champion_problem(v_season);
  end if;
  if (select team_id from public.hall_of_champions() where season_id = v_season) <> t[1] then raise exception 'FAIL: hall while running'; end if;
  v_checks := v_checks + 2;

  -- 8. Pick'em: A is closed and scored, B is still open.
  if public.pickem_bracket_open(v_season, v_div[1]) or not public.pickem_bracket_open(v_season, v_div[2])
     or (select points from public.pickem_leaderboard(v_season, 'playoff', null, v_div[1])) <> 12
     or (select points from public.pickem_leaderboard(v_season, 'playoff', null, v_div[2])) <> 0
     or exists (select 1 from public.pickem_crowd(v_season, v_div[2])) or not exists (select 1 from public.pickem_crowd(v_season, v_div[1])) then
    raise exception 'FAIL: pickem boards';
  end if;
  v_checks := v_checks + 1;

  -- 9. The season can't end with a division still playing.
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[20], 'role', 'authenticated')::text, true);
  select name into v_text from public.seasons where id = v_season;
  begin
    perform public.admin_end_season(v_season, v_text);
    raise exception 'FAIL: ended too early';
  exception when sqlstate 'P0001' then if sqlerrm not like '%Div B:%' then raise; end if; end;
  v_checks := v_checks + 1;

  -- 10. B: the bye teams meet the quarterfinal winners (an upset included). C goes straight to its final.
  perform set_config('request.jwt.claims', '', true);
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 0, away_series = 2, winner_team_id = away_team_id, confirmed_at = now()
   where season_id = v_season and division_id = v_div[2] and bracket_slot = 'QF2';
  if not exists (select 1 from public.matches where season_id = v_season and division_id = v_div[2] and bracket_slot = 'SF1'
                    and home_team_id = t[9] and away_team_id = t[13] and best_of = 5) then raise exception 'FAIL: bye semifinal'; end if;
  for d in 2 .. 3 loop
    for i in 1 .. 3 loop
      update public.matches set status = 'confirmed', home_series = 2, away_series = 1, winner_team_id = home_team_id, confirmed_at = now()
       where season_id = v_season and division_id = v_div[d] and playoff_round = i and bracket_slot is not null and status = 'scheduled';
    end loop;
  end loop;
  if public.season_champion_problem(v_season) is not null or public.season_champion(v_season) <> t[1]
     or (select array_agg(team_id) from public.season_champions(v_season)) <> array[t[1], t[9], t[15]] then
    raise exception 'FAIL: champions %', public.season_champion_problem(v_season);
  end if;
  v_checks := v_checks + 2;

  -- 11. Each champion's players hear about their own title.
  perform public.notifications_tick();
  if (select count(*) from public.notifications where kind = 'champion' and user_id = any (array[u[1], u[9], u[15]]) and body like '%, Div _. Congratulations.') <> 3
     or (select body from public.notifications where kind = 'playoff_seeded' and user_id = u[9]) not like '%bye%' then
    raise exception 'FAIL: notices';
  end if;
  v_checks := v_checks + 1;

  -- 12. Ending the season saves every champion, and all three count as champions.
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[20], 'role', 'authenticated')::text, true);
  if jsonb_array_length(public.season_end_preview(v_season) -> 'champions') <> 3 then raise exception 'FAIL: preview'; end if;
  v_end := public.admin_end_season(v_season, v_text);
  if v_end ->> 'champion' not like '%[DA1] (Div A), %[DB1] (Div B), %[DC1] (Div C)'
     or (select champion_team_id from public.seasons where id = v_season) <> t[1]
     or (select array_agg(c.team_id order by d2.tier) from public.season_champions_v c join public.divisions d2 on d2.id = c.division_id where c.season_id = v_season)
        <> array[t[1], t[9], t[15]]
     or (select count(*) from public.hall_of_champions() where season_id = v_season) <> 3
     or (select count(*) from public.player_xp_lines(array[u[1], u[9], u[15], u[2]]) where key = 'championship') <> 3 then
    raise exception 'FAIL: end %', v_end;
  end if;
  v_checks := v_checks + 2;

  -- 13. Internal functions stay internal.
  set local role authenticated;
  foreach v_text in array array['select public.playoff_advance_bracket(gen_random_uuid())', 'select * from public.playoff_groups(gen_random_uuid())',
                                'select public.playoff_bracket_id(gen_random_uuid())'] loop
    begin execute v_text; raise exception 'FAIL: callable %', v_text; exception when sqlstate '42501' then null; end;
  end loop;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end $test$;
