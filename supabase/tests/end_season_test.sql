-- End of season (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Only Admins end a season, only through admin_end_season, only with a champion (the grand final
-- winner, or the reset winner when the losers-bracket team won the final), typing the season name.
-- Unplayed matches are canceled, everyone rostered becomes a free agent again (and can post as one),
-- one audit row is written, the Discord cleanup is queued, and an ended season can't be reopened.
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 12));  -- 1..8 captains, 9 staff, 10 owner, 11 player, 12 opponent captain
  t uuid[] := '{}';
  v_season uuid;
  v_name text;
  v_dl jsonb;
  v_checks integer := 0;
  v_x uuid;
  v_gf public.matches;
  v_gf2 public.matches;
  v_loose uuid;
  v_preview jsonb;
  v_res jsonb;
  v_ok boolean;
  i integer;
begin
  foreach v_x in array u loop
    i := coalesce(i, 0) + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_x, 'authenticated', 'authenticated', v_x || '@test.hal',
            jsonb_build_object('provider_id', '75' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'es' || left(v_x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'es' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[9], 'admin'), (u[10], 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status, starts_on) values ('ES ' || gen_random_uuid(), 'regular', current_date) returning id into v_season;
  end if;
  update public.seasons set status = 'signups' where id = v_season;
  select name into v_name from public.seasons where id = v_season;
  for i in 1 .. 8 loop
    insert into public.teams (season_id, name, tag, captain_id, status)
    values (v_season, 'ES Seed ' || i || ' ' || left(gen_random_uuid()::text, 4), 'ES' || i, u[i], 'approved')
    returning id into v_x;
    t := t || v_x;
  end loop;
  insert into public.team_members (team_id, user_id) values (t[1], u[11]);
  if (select is_free_agent from public.profiles where id = u[11]) then raise exception 'FAIL: setup, rostered player is a free agent'; end if;

  delete from public.playoff_brackets where season_id = v_season;
  update public.matches set status = 'cancelled' where season_id = v_season and stage = 'playoff';
  -- A regular-season match nobody played.
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, 'regular', t[2], t[3], now() + interval '2 days', now() + interval '2 days') returning id into v_loose;
  update public.seasons set status = 'playoffs' where id = v_season;

  v_dl := jsonb_build_object('WQF', now() + interval '3 days', 'WSF', now() + interval '6 days', 'LR1', now() + interval '6 days',
                             'LR2', now() + interval '10 days', 'WF', now() + interval '13 days', 'LR3', now() + interval '13 days',
                             'LF', now() + interval '17 days', 'GF', now() + interval '20 days', 'GF2', now() + interval '20 days');
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.playoff_generate(v_season, t, v_dl);
  reset role;
  perform set_config('request.jwt.claims', '', true);

  -- Play every bracket match except the grand final: home teams win.
  perform set_config('hal.internal', 'on', true);
  for i in 1 .. 12 loop
    update public.matches
       set status = 'confirmed', home_series = case when best_of = 5 then 3 else 2 end, away_series = 0,
           winner_team_id = home_team_id, confirmed_at = now()
     where season_id = v_season and bracket_slot is not null and bracket_slot not in ('GF', 'GF2')
       and status not in ('confirmed', 'forfeit', 'cancelled');
  end loop;
  select * into v_gf from public.matches where season_id = v_season and bracket_slot = 'GF' and status <> 'cancelled';
  if v_gf.id is null then raise exception 'FAIL: setup, no grand final'; end if;

  -- 1. No champion before the grand final is settled.
  if public.season_champion(v_season) is not null then raise exception 'FAIL: champion before the grand final'; end if;
  if public.season_champion_problem(v_season) <> 'The grand final isn''t settled yet.' then
    raise exception 'FAIL: problem text %', public.season_champion_problem(v_season);
  end if;
  v_checks := v_checks + 2;

  -- 2. The losers-bracket team wins the final: the reset decides it.
  update public.matches set status = 'confirmed', home_series = 1, away_series = 3, winner_team_id = away_team_id, confirmed_at = now()
   where id = v_gf.id;
  select * into v_gf2 from public.matches where season_id = v_season and bracket_slot = 'GF2' and status <> 'cancelled';
  if v_gf2.id is null then raise exception 'FAIL: setup, no reset'; end if;
  if public.season_champion(v_season) is not null then raise exception 'FAIL: champion before the reset'; end if;
  if public.season_champion_problem(v_season) not like '%reset%' then raise exception 'FAIL: reset problem text'; end if;
  v_checks := v_checks + 2;
  perform set_config('hal.internal', 'off', true);

  -- 3. Without a champion the Admin can't end it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_preview := public.season_end_preview(v_season);
  begin
    perform public.admin_end_season(v_season, v_name);
    raise exception 'FAIL: ended a season with no champion';
  exception when raise_exception then
    if sqlerrm not like '%without a champion%' then raise; end if;
  end;
  reset role;
  if v_preview -> 'champion' <> 'null'::jsonb or v_preview ->> 'champion_problem' is null then raise exception 'FAIL: preview champion %', v_preview; end if;
  v_checks := v_checks + 2;

  -- The reset is played: the winners-bracket team (GF2 home) wins it.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 3, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where id = v_gf2.id;
  perform set_config('hal.internal', 'off', true);
  if public.season_champion(v_season) is distinct from v_gf2.home_team_id then raise exception 'FAIL: champion should be the reset winner'; end if;
  v_checks := v_checks + 1;

  -- 4. Staff can't end it or preview it; nobody sets Complete by hand.
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_end_season(v_season, v_name);
    raise exception 'FAIL: Staff ended the season';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.season_end_preview(v_season);
    raise exception 'FAIL: Staff previewed the season end';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.seasons set status = 'complete' where id = v_season;
    raise exception 'FAIL: set Complete without End season';
  exception when raise_exception then
    if sqlerrm not like '%End season%' then raise; end if;
  end;
  -- 5. The name has to match.
  begin
    perform public.admin_end_season(v_season, 'nope');
    raise exception 'FAIL: ended with the wrong name';
  exception when raise_exception then
    if sqlerrm not like '%season name%' then raise; end if;
  end;
  v_checks := v_checks + 4;

  -- 6. End it (the name ignores case and spaces).
  v_res := public.admin_end_season(v_season, '  ' || upper(v_name) || ' ');
  reset role;
  if (v_res ->> 'champion_team_id')::uuid is distinct from v_gf2.home_team_id then raise exception 'FAIL: returned champion %', v_res; end if;
  if not exists (select 1 from public.seasons where id = v_season and status = 'complete' and ended_by = u[10]
                  and ended_at is not null and champion_team_id = v_gf2.home_team_id) then
    raise exception 'FAIL: season not marked complete with its champion';
  end if;
  if (select status from public.matches where id = v_loose) <> 'cancelled' then raise exception 'FAIL: unplayed match not canceled'; end if;
  if (select status from public.matches where id = v_gf.id) <> 'confirmed' then raise exception 'FAIL: a played match changed'; end if;
  if not (select is_free_agent from public.profiles where id = u[11]) then raise exception 'FAIL: player is not a free agent again'; end if;
  if not exists (select 1 from public.audit_log where action = 'season_ended' and row_id = v_season::text and actor_id = u[10]) then
    raise exception 'FAIL: no season_ended audit row';
  end if;
  if (select summary from public.audit_log_public where action = 'season_ended' and row_id = v_season::text limit 1) not like '%ended%Champion:%' then
    raise exception 'FAIL: audit summary %', (select summary from public.audit_log_public where action = 'season_ended' and row_id = v_season::text limit 1);
  end if;
  if not exists (select 1 from public.season_discord_cleanup where season_id = v_season and finished_at is null) then
    raise exception 'FAIL: Discord cleanup not queued';
  end if;
  v_checks := v_checks + 7;

  -- 7. A last season's player isn't "on a team" any more: they can post as a free agent.
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.free_agent_posts (user_id, platform, preferred_role) values (u[11], 'xbox', 'AR');
  reset role;
  v_checks := v_checks + 1;

  -- 8. An ended season can't be reopened, or ended twice.
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.seasons set status = 'playoffs' where id = v_season;
    raise exception 'FAIL: reopened an ended season';
  exception when raise_exception then
    if sqlerrm not like '%reopened%' then raise; end if;
  end;
  begin
    perform public.admin_end_season(v_season, v_name);
    raise exception 'FAIL: ended twice';
  exception when raise_exception then
    if sqlerrm not like '%Only a season%' then raise; end if;
  end;
  -- 9. The bot's helpers are service-role only.
  begin
    perform public.season_cleanup_claim(v_season);
    raise exception 'FAIL: a signed-in user claimed the cleanup';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- 10. One cleanup run at a time; a finished one isn't due.
  if not public.season_cleanup_claim(v_season) then raise exception 'FAIL: first claim refused'; end if;
  if public.season_cleanup_claim(v_season) then raise exception 'FAIL: overlapping claim'; end if;
  if v_season in (select public.season_cleanup_due()) then raise exception 'FAIL: claimed cleanup listed as due'; end if;
  if not exists (select 1 from public.season_cleanup_players(v_season, null, 200) x where x = u[11]) then
    raise exception 'FAIL: rostered player not in the cleanup list';
  end if;
  perform public.season_cleanup_release(v_season, null, '{"teams": 8}', true, null);
  if v_season in (select public.season_cleanup_due()) then raise exception 'FAIL: finished cleanup listed as due'; end if;
  -- Two statements: a stable function in the same statement as the reset would still see the old row.
  v_ok := public.season_cleanup_reset(v_season);
  if not v_ok or v_season not in (select public.season_cleanup_due()) then
    raise exception 'FAIL: reset should make it due again';
  end if;
  v_checks := v_checks + 5;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
