-- Tournaments (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  staff uuid := gen_random_uuid();
  other_staff uuid := gen_random_uuid();
  boss uuid := gen_random_uuid();
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 12));
  x uuid;
  i integer;
  v_t uuid;
  v_t2 uuid;
  v_team uuid;
  v_season uuid;
  e uuid[];
  v_id uuid;
  v_id2 uuid;
  v_text text;
  v_page jsonb;
  v_n integer;
  v_checks integer := 0;
  v_data jsonb := jsonb_build_object('name', 'Test Cup', 'description', 'Bring a friend', 'starts_at', now() + interval '2 days',
    'registration_closes_at', now() + interval '1 day', 'max_teams', 4, 'team_size', 2, 'max_subs', 0,
    'min_rank', 'gold', 'max_rank', 'crimson_1', 'modes', jsonb_build_array('Mode B'),
    'semifinal_modes', jsonb_build_array('Mode A', 'Mode A', 'Mode A'), 'final_modes', jsonb_build_array('Mode A', 'Mode B', 'Mode C', 'Mode A', 'Mode B'),
    'entry_fee', ' $10 per team ', 'prize_pool', '');
begin
  foreach x in array array[staff, other_staff, boss] || u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'tc' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', platform = 'pc', activision_id = 'tc' || left(id::text, 6) || '#1234567'
   where id = any (array[staff, other_staff, boss] || u);
  insert into public.game_modes (name) values ('Mode A'), ('Mode B'), ('Mode C');
  insert into public.staff_roles (user_id, role) values (staff, 'admin'), (other_staff, 'admin'), (boss, 'owner');

  -- 1. No direct reads or writes, and the inner functions can't be called.
  foreach v_text in array array['tournaments', 'tournament_entries', 'tournament_players', 'tournament_matches'] loop
    if has_table_privilege('anon', 'public.' || v_text, 'select') or has_table_privilege('authenticated', 'public.' || v_text, 'select')
       or has_table_privilege('authenticated', 'public.' || v_text, 'insert') then raise exception 'FAIL: % is open', v_text; end if;
  end loop;
  if has_function_privilege('authenticated', 'public.tournament_settle(uuid, integer, integer, uuid, boolean)', 'execute')
     or has_function_privilege('authenticated', 'public.tournament_drop_entry(uuid, text, text)', 'execute')
     or has_function_privilege('anon', 'public.tournament_register(uuid, text, text, uuid)', 'execute')
     or not has_function_privilege('anon', 'public.tournament_page(uuid)', 'execute') then raise exception 'FAIL: function grants'; end if;
  v_checks := v_checks + 1;

  -- 2. Players can't create one; Staff can, and a draft is hidden from everyone else.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_save(null, v_data); raise exception 'FAIL: a player made a tournament';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  v_t := public.admin_tournament_save(null, v_data);
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  if public.tournament_page(v_t) is not null or public.tournaments_list()::text like '%' || v_t || '%' then raise exception 'FAIL: draft shown'; end if;
  begin
    perform public.tournament_register(v_t, 'Alpha', 'ALP'); raise exception 'FAIL: registered in a draft';
  exception when no_data_found then null; end;
  if exists (select 1 from public.audit_log where row_id = v_t::text) then raise exception 'FAIL: the draft is in the public log'; end if;
  v_checks := v_checks + 1;

  -- 3. Bad settings are refused.
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_save(v_t, v_data || jsonb_build_object('registration_closes_at', now() + interval '3 days')); raise exception 'FAIL: closes after the start';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin
    perform public.admin_tournament_save(v_t, v_data || '{"min_rank": "iridescent"}'); raise exception 'FAIL: rank range upside down';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  -- Every map needs a mode that exists, in a best of 1, 3, 5 or 7.
  foreach v_text in array array['["Mode A", "Mode B"]', '[]', '"Mode A"', 'null', '["Mode A", null, "Mode A"]', '["Mode A", "Nope", "Mode A"]'] loop
    begin
      perform public.admin_tournament_save(v_t, v_data || jsonb_build_object('final_modes', v_text::jsonb)); raise exception 'FAIL: format % saved', v_text;
    exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  end loop;
  begin
    perform public.admin_tournament_save(v_t, v_data || jsonb_build_object('prize_pool', repeat('x', 101))); raise exception 'FAIL: long prize';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  if (select entry_fee || coalesce(prize_pool, '-') from public.tournaments where id = v_t) <> '$10 per team-' then raise exception 'FAIL: entry or prize'; end if;
  perform public.admin_tournament_open(v_t);
  v_checks := v_checks + 1;

  -- 4. Five teams register (one player each so far): nobody is ready yet.
  for i in 1..5 loop
    perform set_config('request.jwt.claims', json_build_object('sub', u[i], 'role', 'authenticated')::text, true);
    e[i] := public.tournament_register(v_t, 'Team ' || i, 'TM' || i);
  end loop;
  if exists (select 1 from public.tournament_entries where tournament_id = v_t and ready_at is not null) then raise exception 'FAIL: ready too early'; end if;
  begin
    perform public.tournament_register(v_t, 'Another', 'ANO'); raise exception 'FAIL: two teams for one player';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_register(v_t, 'TEAM 1', 'XXX'); raise exception 'FAIL: name taken twice';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin
    perform public.tournament_register(v_t, 'Bad tag', 'x!'); raise exception 'FAIL: bad tag';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  v_checks := v_checks + 1;

  -- 5. Rank and ban rules.
  perform set_config('request.jwt.claims', '', true);
  update public.profiles set cod_rank = 'iridescent' where id = u[11];
  update public.profiles set banned_until = now() + interval '1 day' where id = u[12];
  foreach x in array array[u[11], u[12]] loop
    perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
    begin
      perform public.tournament_register(v_t, 'Nope', 'NOP'); raise exception 'FAIL: % got in', x;
    exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  end loop;
  v_checks := v_checks + 1;

  -- 6. Invites: captain only, a notice goes out, no more than the spots, and only the player can accept.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_invite(e[1], u[6]); raise exception 'FAIL: someone else invited';
  exception when insufficient_privilege then null; end;
  begin
    perform public.tournament_answer(e[1], true); raise exception 'FAIL: joined without an invite';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  for i in 1..5 loop
    perform set_config('request.jwt.claims', json_build_object('sub', u[i], 'role', 'authenticated')::text, true);
    perform public.tournament_invite(e[i], u[5 + i]);
  end loop;
  begin
    perform public.tournament_invite(e[5], u[6]); raise exception 'FAIL: more invites than spots';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  if (select count(*) from public.notifications where kind = 'tournament_invite' and link = '/tournaments/' || v_t) <> 5 then raise exception 'FAIL: invite notices'; end if;
  -- An open invite isn't public.
  perform set_config('request.jwt.claims', '', true);
  if public.tournament_page(v_t)::text like '%' || u[6] || '%' then raise exception 'FAIL: invite shown to everyone'; end if;
  v_checks := v_checks + 1;

  -- 7. Accepting makes teams ready, in that order (5 first), and settles the notice.
  foreach i in array array[5, 1, 2, 3, 4] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u[5 + i], 'role', 'authenticated')::text, true);
    perform public.tournament_answer(e[i], true);
  end loop;
  select array_agg(id order by ready_at) = array[e[5], e[1], e[2], e[3], e[4]] into strict v_text from public.tournament_entries where tournament_id = v_t;
  if v_text <> 'true' then raise exception 'FAIL: ready order'; end if;
  if exists (select 1 from public.notifications where kind = 'tournament_invite' and link = '/tournaments/' || v_t and read_at is null) then raise exception 'FAIL: notice still open'; end if;
  v_checks := v_checks + 1;

  -- 8. A player leaving makes the team short, and it goes to the back when it's full again. The captain can't leave.
  perform public.tournament_remove_player(e[4], u[9]);
  if (select ready_at from public.tournament_entries where id = e[4]) is not null then raise exception 'FAIL: still ready'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_remove_player(e[4], u[4]); raise exception 'FAIL: the captain left';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin
    perform public.tournament_remove_player(e[1], u[6]); raise exception 'FAIL: removed another team''s player';
  exception when insufficient_privilege then null; end;
  perform public.tournament_invite(e[4], u[9]);
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  perform public.tournament_answer(e[4], true);
  v_checks := v_checks + 1;

  -- 9. Settings that teams relied on are fixed now; the rest can change.
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_save(v_t, v_data || '{"team_size": 3}'); raise exception 'FAIL: team size changed';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  -- A mode retired since then can stay in this tournament, but not go into a new one.
  update public.game_modes set active = false where name = 'Mode C';
  perform public.admin_tournament_save(v_t, v_data || '{"name": "Test Cup II", "prize_pool": "$200"}');
  begin
    perform public.admin_tournament_save(null, v_data); raise exception 'FAIL: retired mode in a new tournament';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  update public.game_modes set active = true where name = 'Mode C';
  if not exists (select 1 from public.audit_log_public where row_id = v_t::text and summary like '%tournament Test Cup II, prize pool none → $200') then
    raise exception 'FAIL: the log doesn''t say how the prize changed';
  end if;
  v_checks := v_checks + 1;

  -- 10. Bracket: not above the cap, only ready teams of this tournament, no repeats.
  begin
    perform public.admin_tournament_build(v_t, e); raise exception 'FAIL: 5 teams in a bracket of 4';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin
    perform public.admin_tournament_build(v_t, array[e[1], e[1]]); raise exception 'FAIL: same team twice';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_tournament_build(v_t, array[e[1], e[2], e[3], e[4]]);
  -- Three teams: seed 1 has the bye and waits in the final.
  perform public.admin_tournament_build(v_t, array[e[1], e[2], e[3]]);
  if (select array_agg(format('%s.%s %s bo%s', round, slot, status, best_of) order by round, slot) from public.tournament_matches where tournament_id = v_t)
     <> array['1.1 bye bo3', '1.2 ready bo3', '2.1 waiting bo5'] then raise exception 'FAIL: bracket shape'; end if;
  if (select array_agg(public.tournament_format_text(modes) order by round) from public.tournament_matches where tournament_id = v_t and slot = 1)
     <> array['Best of 3 Mode A', 'Best of 5: Mode A, Mode B, Mode C, Mode A, Mode B'] then raise exception 'FAIL: modes per round'; end if;
  if (select home_entry_id from public.tournament_matches where tournament_id = v_t and round = 2) is distinct from e[1] then raise exception 'FAIL: bye didn''t advance'; end if;
  if public.tournament_seed_order(8) <> array[1, 8, 4, 5, 2, 7, 3, 6] then raise exception 'FAIL: seed order %', public.tournament_seed_order(8); end if;
  v_checks := v_checks + 1;

  -- 11. Reports: only the two captains, once it has started, and only finished scores.
  select id into v_id from public.tournament_matches where tournament_id = v_t and round = 1 and slot = 2;
  select id into v_id2 from public.tournament_matches where tournament_id = v_t and round = 2;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_report(v_id, 2, 0); raise exception 'FAIL: reported before the start';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  update public.tournaments set registration_closes_at = now() - interval '2 hours', starts_at = now() - interval '1 hour' where id = v_t;
  begin
    perform public.tournament_report(v_id, 1, 1); raise exception 'FAIL: unfinished series';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[7], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_report(v_id, 2, 0); raise exception 'FAIL: a player reported';
  exception when insufficient_privilege then null; end;
  v_checks := v_checks + 1;

  -- 12. Different scores = disputed, and the other report stays private; agreeing settles it and fills the final.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  if public.tournament_report(v_id, 2, 0) <> 'waiting' then raise exception 'FAIL: one report'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  v_page := public.tournament_page(v_t);
  if exists (select 1 from jsonb_array_elements(v_page -> 'matches') m where m ->> 'id' = v_id::text and jsonb_typeof(m -> 'home_report') = 'array') then
    raise exception 'FAIL: saw the other report';
  end if;
  if public.tournament_report(v_id, 0, 2) <> 'disputed' then raise exception 'FAIL: not disputed'; end if;
  if public.tournament_report(v_id, 2, 0) <> 'done' then raise exception 'FAIL: not settled'; end if;
  if (select array[home_entry_id, away_entry_id] || array[]::uuid[] from public.tournament_matches where id = v_id2) <> array[e[1], e[2]]
     or (select status from public.tournament_matches where id = v_id2) <> 'ready' then raise exception 'FAIL: final not filled'; end if;
  if (select count(*) from public.notifications where kind = 'tournament_match' and ref_key like 'tmatch:' || v_id2 || '%') <> 4 then raise exception 'FAIL: match notices'; end if;
  begin
    perform public.tournament_report(v_id, 2, 1); raise exception 'FAIL: reported a settled match';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  v_checks := v_checks + 1;

  -- 13. Staff: a reason is needed; a new winner replaces the old one in the next match, unless that one has a score.
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_result(v_id, 0, 2, null, ''); raise exception 'FAIL: no reason';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin
    perform public.admin_tournament_build(v_t, array[e[1], e[2]]); raise exception 'FAIL: rebuilt after a score';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_tournament_result(v_id, 0, 2, null, 'Wrong way round');
  if (select away_entry_id from public.tournament_matches where id = v_id2) <> e[3] then raise exception 'FAIL: winner not replaced'; end if;
  perform public.admin_tournament_result(v_id2, null, null, e[3], 'Did not show up');
  if (select status || winner_entry_id::text from public.tournaments where id = v_t) <> 'complete' || e[1] then raise exception 'FAIL: not over after the final'; end if;
  begin
    perform public.admin_tournament_result(v_id, 2, 0, null, 'Too late'); raise exception 'FAIL: changed under a played final';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  -- Entry and prize can still be corrected; the format can't.
  perform public.admin_tournament_save(v_t, v_data || '{"name": "Test Cup II", "prize_pool": "$250", "modes": ["Mode A"]}');
  if (select prize_pool || modes[1] from public.tournaments where id = v_t) <> '$250Mode B' then raise exception 'FAIL: edit after the bracket'; end if;
  -- The same winner with another score is fine.
  perform public.admin_tournament_result(v_id, 1, 2, null, 'It was closer');
  v_checks := v_checks + 1;

  -- 14. Clearing the final opens the tournament again, then it can be settled again.
  perform public.admin_tournament_result(v_id2, null, null, null, 'They did show up');
  if (select status from public.tournaments where id = v_t) <> 'live' or (select winner_entry_id from public.tournaments where id = v_t) is not null then raise exception 'FAIL: not live again'; end if;
  perform public.admin_tournament_result(v_id2, 1, 3, null, 'Played');
  if (select winner_entry_id from public.tournaments where id = v_t) <> e[3] then raise exception 'FAIL: wrong champion'; end if;
  if not exists (select 1 from public.audit_log_public where row_id = v_t::text and summary like 'Staff % set the score of Team 1 vs Team 3 in tournament Test Cup II to 1–3 (Played)') then
    select string_agg(summary, ' | ') into v_text from public.audit_log_public where row_id = v_t::text;
    raise exception 'FAIL: audit line: %', v_text;
  end if;
  v_checks := v_checks + 1;

  -- 15. Staff playing in it are recused, Admins aren't. A removed team needs a public reason.
  v_t2 := public.admin_tournament_save(null, v_data || '{"name": "Solo Cup", "team_size": 1, "min_rank": null, "max_rank": null}');
  perform public.admin_tournament_open(v_t2);
  foreach x in array array[staff, boss, u[1], u[11]] loop
    perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
    v_id := public.tournament_register(v_t2, 'Solo ' || left(x::text, 6), 'SOL');
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_remove_entry(v_id, 'Not today'); raise exception 'FAIL: not recused';
  exception when insufficient_privilege then null; end;
  if (public.tournament_page(v_t2) ->> 'can_staff')::boolean then raise exception 'FAIL: page says can_staff'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', boss, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_remove_entry(v_id, ' '); raise exception 'FAIL: removed without a reason';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_tournament_remove_entry(v_id, 'Not today');
  if not exists (select 1 from public.notifications where user_id = u[11] and kind = 'tournament_update') then raise exception 'FAIL: removed team not told'; end if;
  v_checks := v_checks + 1;

  -- 16. Withdrawing frees the player; registration closes by itself; a banned player stops the bracket.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  select entry_id into v_id from public.tournament_players where tournament_id = v_t2 and user_id = u[1];
  perform public.tournament_withdraw(v_id);
  v_id := public.tournament_register(v_t2, 'Back again', 'BAK');
  update public.tournaments set registration_closes_at = now() - interval '1 minute' where id = v_t2;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_register(v_t2, 'Late', 'LAT'); raise exception 'FAIL: registered late';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform set_config('request.jwt.claims', '', true);
  update public.profiles set banned_until = now() + interval '1 day' where id = u[1];
  perform set_config('request.jwt.claims', json_build_object('sub', other_staff, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_tournament_build(v_t2, array(select id from public.tournament_entries where tournament_id = v_t2 and status = 'active')); raise exception 'FAIL: banned player in the bracket';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  v_checks := v_checks + 1;

  -- 17. Canceling needs a reason and tells the players; a draft is just deleted.
  begin
    perform public.admin_tournament_cancel(v_t2, ''); raise exception 'FAIL: canceled without a reason';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_tournament_cancel(v_t2, 'Not enough teams');
  select count(*) into v_n from public.notifications where ref_key = 'tourney:' || v_t2 || ':canceled';
  if v_n <> 3 then raise exception 'FAIL: % told about the cancel', v_n; end if;
  v_t2 := public.admin_tournament_save(null, v_data);
  perform public.admin_tournament_cancel(v_t2, null);
  if exists (select 1 from public.tournaments where id = v_t2) then raise exception 'FAIL: draft kept'; end if;
  v_checks := v_checks + 1;

  -- 18. A league team enters with its own name and logo, and its players get invites. Only its captains can enter it.
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs') limit 1;
  if v_season is null then
    insert into public.seasons (name, status, starts_on) values ('Tourney season', 'signups', current_date + 30) returning id into v_season;
  end if;
  perform set_config('hal.internal', 'on', true);
  perform set_config('request.jwt.claims', '', true);
  insert into public.teams (season_id, name, tag, captain_id, status, logo_url) values (v_season, 'Tourney League Team', 'TLT', u[3], 'approved', 'https://example.com/l.png') returning id into v_team;
  insert into public.team_members (team_id, user_id, season_id, role) values (v_team, u[4], v_season, 'starter'), (v_team, u[5], v_season, 'manager');
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', staff, 'role', 'authenticated')::text, true);
  v_t2 := public.admin_tournament_save(null, v_data || '{"team_size": 4}');
  perform public.admin_tournament_open(v_t2);
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  begin
    perform public.tournament_register(v_t2, null, null, v_team); raise exception 'FAIL: a player entered the league team';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  v_id := public.tournament_register(v_t2, null, null, v_team);
  if (select name || tag || public.tournament_logo(league_team_id) from public.tournament_entries where id = v_id) <> 'Tourney League TeamTLThttps://example.com/l.png'
     or (select array_agg(user_id) from public.tournament_players where entry_id = v_id and status = 'invited') <> array[u[4]] then
    raise exception 'FAIL: league team entry';
  end if;
  -- A new logo shows here too: the old file is gone by then.
  perform set_config('hal.internal', 'on', true);
  update public.teams set logo_url = 'https://example.com/new.png' where id = v_team;
  perform set_config('hal.internal', '', true);
  if public.tournament_page(v_t2)::text not like '%https://example.com/new.png%' then raise exception 'FAIL: the old logo is still used'; end if;
  -- Searching for players needs the captain, and leaves out people already on a team here.
  if not exists (select 1 from public.tournament_invite_options(v_id, 'tc' || left(u[6]::text, 6)) o where o.id = u[6])
     or exists (select 1 from public.tournament_invite_options(v_id, 'tc' || left(u[4]::text, 6)) o where o.id = u[4]) then raise exception 'FAIL: invite search'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
