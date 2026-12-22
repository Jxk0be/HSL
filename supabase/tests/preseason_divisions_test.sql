-- Preseason pairings by division (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- One division (one circle, as before), two divisions, a lone team, a team with no division, and the match's division.
do $test$
declare
  v_adm uuid := gen_random_uuid();
  v_caps uuid[] := '{}';
  v_teams uuid[] := '{}';
  v_season uuid;
  v_one uuid;
  v_two uuid;
  v_u uuid;
  v_t uuid;
  v_n int;
  v_checks int := 0;
  v_ok boolean;
  v_pair public.preseason_pairings;
  v_prop uuid;
  v_match uuid;
  v_msg text;
  v_run text := left(gen_random_uuid()::text, 4);
begin
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (v_adm, 'authenticated', 'authenticated', v_adm || '@test.hal',
          jsonb_build_object('provider_id', 'd-' || v_adm, 'full_name', 'pd admin'), now(), now());
  insert into public.staff_roles (user_id, role) values (v_adm, 'owner');

  -- A season of our own, so real teams and answers never matter (only one season can be active).
  perform set_config('hal.season_ending', 'on', true);
  perform set_config('hal.internal', 'on', true);
  update public.seasons set status = 'complete' where status in ('signups', 'regular', 'playoffs');
  perform set_config('hal.internal', '', true);
  perform set_config('hal.season_ending', '', true);
  insert into public.seasons (name, status, starts_on, team_applications_required, crimson_tiers_required)
  values ('PD Test ' || v_run, 'signups', (now() + interval '30 days')::date, false, false) returning id into v_season;
  insert into public.divisions (season_id, name, tier) values (v_season, 'PD One', 1) returning id into v_one;

  -- 7 approved teams. Teams 1 and 2 have no division row set: with one division that never mattered.
  for i in 1 .. 7 loop
    v_u := gen_random_uuid();
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_u, 'authenticated', 'authenticated', v_u || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || v_u, 'full_name', 'pd ' || i), now(), now());
    update public.profiles set activision_id = 'pd' || left(v_u::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = v_u;
    perform set_config('hal.internal', 'on', true);
    insert into public.teams (season_id, name, tag, captain_id, status, division_id)
    values (v_season, 'PD Team ' || i || ' ' || v_run, 'PD' || i, v_u, 'approved', case when i > 2 then v_one end) returning id into v_t;
    perform set_config('hal.internal', '', true);
    v_caps := v_caps || v_u;
    v_teams := v_teams || v_t;
  end loop;

  perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.preseason_send_invites(v_season);
  reset role;
  update public.preseason_interest set interested = true where season_id = v_season;

  -- 1. One division: one circle of everyone, 2 matches each, division_id ignored.
  set local role authenticated;
  v_n := public.preseason_generate(v_season, false);
  reset role;
  if v_n <> 7 or (select count(*) from public.preseason_pairings where season_id = v_season) <> 7 then
    raise exception 'FAIL: one division should make one circle of 7 (got %)', v_n;
  end if;
  if exists (select 1 from unnest(v_teams) x where
      (select count(*) from public.preseason_pairings p where x in (p.home_team_id, p.away_team_id)) <> 2) then
    raise exception 'FAIL: every team should play 2 matches';
  end if;
  v_checks := v_checks + 1;

  -- 2. One division: a match has no division, as before.
  if public.preseason_division(v_season, v_teams[3], v_teams[4]) is not null then
    raise exception 'FAIL: one division should not tag matches';
  end if;
  v_checks := v_checks + 1;

  -- 3. Two divisions, teams 1 and 2 not placed: refused, naming them, and the old pairings stay.
  insert into public.divisions (season_id, name, tier) values (v_season, 'PD Two', 2) returning id into v_two;
  v_ok := false;
  set local role authenticated;
  begin
    perform public.preseason_generate(v_season, true);
  exception when sqlstate 'P0001' then
    v_ok := sqlerrm like 'Not in a division yet: PD Team 1 %, PD Team 2 %';
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: teams without a division should block the pairings'; end if;
  if (select count(*) from public.preseason_pairings where season_id = v_season) <> 7 then
    raise exception 'FAIL: a refused redo should keep the pairings';
  end if;
  v_checks := v_checks + 1;

  -- 4. 5 + 2 teams: a circle of 5 and one match; never across.
  update public.teams set division_id = v_two where id in (v_teams[1], v_teams[2]);
  set local role authenticated;
  v_n := public.preseason_generate(v_season, true);
  reset role;
  if v_n <> 6 then raise exception 'FAIL: 5 + 2 teams should make 5 + 1 matches (got %)', v_n; end if;
  if exists (select 1 from public.preseason_pairings p
               join public.teams h on h.id = p.home_team_id join public.teams a on a.id = p.away_team_id
              where p.season_id = v_season and h.division_id is distinct from a.division_id) then
    raise exception 'FAIL: a pair crosses divisions';
  end if;
  if exists (select 1 from unnest(v_teams) with ordinality x(id, i) where
      (select count(*) from public.preseason_pairings p where x.id in (p.home_team_id, p.away_team_id)) <> case when x.i <= 2 then 1 else 2 end) then
    raise exception 'FAIL: 2 matches each, or 1 in a division of two';
  end if;
  v_checks := v_checks + 1;

  -- 5. The random circle never crosses, over several redraws of 4 + 3.
  update public.teams set division_id = v_two where id = v_teams[3];
  for i in 1 .. 15 loop
    set local role authenticated;
    v_n := public.preseason_generate(v_season, true);
    reset role;
    if v_n <> 7 or exists (select 1 from public.preseason_pairings p
               join public.teams h on h.id = p.home_team_id join public.teams a on a.id = p.away_team_id
              where p.season_id = v_season and h.division_id is distinct from a.division_id) then
      raise exception 'FAIL: redraw % crossed divisions or made % matches', i, v_n;
    end if;
  end loop;
  v_checks := v_checks + 1;

  -- 6. A lone team gets no match; it's named in the audit log and its invite is redrawn. An unplaced "no" is ignored.
  update public.teams set division_id = v_one where id = v_teams[3];
  update public.teams set division_id = null where id = v_teams[2];
  update public.preseason_interest set interested = false where team_id = v_teams[2];
  delete from public.notifications_outbox where type = 'preseason_invite';
  set local role authenticated;
  v_n := public.preseason_generate(v_season, true);
  reset role;
  if v_n <> 5 or exists (select 1 from public.preseason_pairings where v_teams[1] in (home_team_id, away_team_id)) then
    raise exception 'FAIL: the lone team should have no match (% made)', v_n;
  end if;
  select new_data ->> 'name' into v_msg from public.audit_log
   where row_id = v_season::text and action = 'generated' order by id desc limit 1;
  if v_msg not like 'Preseason schedule: 5 matches for 5 teams (no opponent in their division: PD Team 1 %)' then
    raise exception 'FAIL: the audit line should name the lone team: %', v_msg;
  end if;
  if (select count(*) from public.notifications_outbox where type = 'preseason_invite' and payload ->> 'team_id' = v_teams[1]::text) <> 1 then
    raise exception 'FAIL: the lone team''s invite should be redrawn';
  end if;
  v_checks := v_checks + 1;

  -- 7. An accepted time makes a match in that division.
  select * into v_pair from public.preseason_pairings where season_id = v_season limit 1;
  v_prop := public.preseason_propose_as(v_caps[array_position(v_teams, v_pair.home_team_id)], v_pair.id, now() + interval '3 days');
  perform public.preseason_respond_as(v_caps[array_position(v_teams, v_pair.away_team_id)], v_prop, true);
  select match_id into v_match from public.preseason_pairings where id = v_pair.id;
  if not exists (select 1 from public.matches where id = v_match and stage = 'preseason' and week = 0 and division_id = v_one) then
    raise exception 'FAIL: the match should be in its teams'' division';
  end if;
  v_checks := v_checks + 1;

  -- 8. The 2-hour gap is league-wide: it doesn't look at divisions.
  if public.preseason_conflict(v_season, now() + interval '3 days 1 hour') is null then
    raise exception 'FAIL: the 2-hour gap should hold across the league';
  end if;
  v_checks := v_checks + 1;

  -- 9. Two teams said yes, one in each division: nothing to pair, and nothing is changed.
  delete from public.preseason_pairings where season_id = v_season;
  update public.preseason_interest set interested = team_id in (v_teams[1], v_teams[4]) where season_id = v_season;
  update public.seasons set preseason_generated_at = null where id = v_season;
  v_ok := false;
  set local role authenticated;
  begin
    perform public.preseason_generate(v_season, false);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%in the same division%';
  end;
  reset role;
  if not v_ok or (select preseason_generated_at from public.seasons where id = v_season) is not null then
    raise exception 'FAIL: one team per division should be refused';
  end if;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', '', true);
  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
