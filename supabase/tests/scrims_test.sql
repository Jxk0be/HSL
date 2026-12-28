-- Scrim finder (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 9));
  -- 1-3 captains of A, B, C; 4 player on A; 5 Staff on B; 6 Staff; 7 no team; 8 captain of pending D; 9 co-captain of A
  x uuid;
  t uuid[] := array(select gen_random_uuid() from generate_series(1, 4));
  v_season uuid;
  v_s uuid; v_s2 uuid; v_m uuid;
  v_at timestamptz := date_trunc('hour', now()) + interval '30 hours';
  v_board jsonb; v_row jsonb;
  v_n int; v_checks int := 0; v_msg text; i int;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'sc ' || left(x::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'sc' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[5], 'admin'), (u[6], 'admin');
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('SC Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false where id = v_season;
  perform set_config('hal.internal', 'on', true);
  for i in 1..4 loop
    insert into public.teams (id, season_id, name, tag, captain_id) values (t[i], v_season, 'SC ' || left(t[i]::text, 6), 'SC' || i, u[(array[1, 2, 3, 8])[i]]);
  end loop;
  insert into public.team_members (team_id, season_id, user_id, role) values (t[1], v_season, u[4], 'starter'), (t[2], v_season, u[5], 'starter'), (t[1], v_season, u[9], 'starter');
  update public.teams set status = 'approved' where id = any (t[1:3]);
  update public.teams set co_captain_id = u[9] where id = t[1];
  perform set_config('hal.internal', '', true);

  -- 1. The tables and the bot's functions are closed; signed out can only read the board.
  if has_table_privilege('authenticated', 'public.scrims', 'select') or has_table_privilege('authenticated', 'public.scrims', 'insert')
     or has_table_privilege('authenticated', 'public.scrim_activity', 'update')
     or has_function_privilege('authenticated', 'public.scrim_post_as(uuid, timestamptz, integer, text)', 'execute')
     or has_function_privilege('authenticated', 'public.scrim_accept_as(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.scrim_cancel_as(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.scrim_call_off(uuid, uuid, text)', 'execute')
     or has_function_privilege('authenticated', 'public.scrims_tidy()', 'execute')
     or has_function_privilege('anon', 'public.scrim_post(timestamptz, integer, text)', 'execute')
     or not has_function_privilege('anon', 'public.scrim_board()', 'execute') then raise exception 'FAIL: grants'; end if;
  v_checks := v_checks + 1;

  -- 2. Who can post: not a player, someone without a team, or a pending team. A co-captain can.
  foreach x in array array[u[4], u[7], u[8]] loop
    v_msg := null;
    begin perform public.scrim_post_as(x, v_at, 5, null); exception when others then v_msg := sqlstate; end;
    if v_msg is null or v_msg not in ('42501', 'P0001') then raise exception 'FAIL: % posted (%)', x, v_msg; end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_s := public.scrim_post(v_at, 5, E'  Main maps \n only ');
  reset role;
  if (select note from public.scrims where id = v_s) <> 'Main maps only' then raise exception 'FAIL: note'; end if;
  v_checks := v_checks + 1;

  -- 3. Times and formats that aren't allowed, and duplicates.
  foreach v_msg in array array['soon', 'late', 'format', 'note', 'same'] loop
    begin
      perform public.scrim_post_as(u[1],
        case v_msg when 'soon' then now() + interval '10 minutes' when 'late' then now() + interval '15 days' when 'same' then v_at + interval '30 minutes' else v_at + interval '1 day' end,
        case v_msg when 'format' then 2 else 5 end, case v_msg when 'note' then repeat('x', 201) end);
      raise exception 'FAIL: % was accepted', v_msg using errcode = 'XX000';
    exception when sqlstate 'P0001' then null; end;
  end loop;
  v_checks := v_checks + 1;

  -- 4. Up to 3 open posts per team.
  perform public.scrim_post_as(u[1], v_at + interval '1 day', 3, null);
  perform public.scrim_post_as(u[1], v_at + interval '2 days', 3, null);
  begin
    perform public.scrim_post_as(u[1], v_at + interval '3 days', 3, null);
    raise exception 'FAIL: a 4th post' using errcode = 'XX000';
  exception when sqlstate 'P0001' then null; end;
  v_checks := v_checks + 1;

  -- 5. The board: everyone sees the posts; only another team's captain gets no problem.
  perform set_config('request.jwt.claims', '', true);
  v_board := public.scrim_board();
  if v_board ->> 'can_manage' <> 'false' or v_board -> 'team_id' <> 'null'::jsonb
     or not exists (select 1 from jsonb_array_elements(v_board -> 'scrims') e where e ->> 'id' = v_s::text and e -> 'channel_id' = 'null'::jsonb) then
    raise exception 'FAIL: signed-out board %', v_board; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  v_board := public.scrim_board();
  if v_board ->> 'can_manage' <> 'true' or v_board ->> 'team_id' <> t[2]::text then raise exception 'FAIL: captain board'; end if;
  v_checks := v_checks + 1;

  -- 6. Not your own post, and not next to a league match.
  begin
    perform public.scrim_accept_as(u[1], v_s);
    raise exception 'FAIL: accepted their own' using errcode = 'XX000';
  exception when sqlstate 'P0001' then null; end;
  perform set_config('hal.internal', 'on', true);
  perform set_config('request.jwt.claims', '', true);
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, scheduled_at, default_at)
  values (v_season, 1, 'regular', t[3], t[2], v_at + interval '90 minutes', v_at + interval '90 minutes') returning id into v_m;
  begin
    perform public.scrim_accept_as(u[3], v_s);
    raise exception 'FAIL: accepted next to a league match' using errcode = 'XX000';
  exception when sqlstate 'P0001' then if sqlerrm not like '%league match%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  select e into v_row from jsonb_array_elements(public.scrim_board() -> 'scrims') e where e ->> 'id' = v_s::text;
  if v_row ->> 'problem' not like '%league match%' then raise exception 'FAIL: the board does not say why: %', v_row; end if;
  perform set_config('request.jwt.claims', '', true);
  update public.matches set status = 'cancelled' where id = v_m;
  perform set_config('hal.internal', '', true);
  v_checks := v_checks + 1;

  -- 7. The first to accept gets it; nobody else. Both rosters hear it once, and close posts of theirs go.
  v_s2 := public.scrim_post_as(u[2], v_at + interval '1 hour', 3, null);
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.scrim_accept(v_s);
  reset role;
  if (select status || opponent_team_id::text from public.scrims where id = v_s) <> 'set' || t[2]::text then raise exception 'FAIL: not set'; end if;
  if (select status from public.scrims where id = v_s2) <> 'canceled' then raise exception 'FAIL: the clashing post stayed up'; end if;
  begin
    perform public.scrim_accept_as(u[3], v_s);
    raise exception 'FAIL: taken twice' using errcode = 'XX000';
  exception when sqlstate 'P0001' then if sqlerrm not like 'Another team%' then raise; end if; end;
  select count(*) into v_n from public.notifications where kind = 'scrim_set' and ref_key = format('scrim:%s:set', v_s);
  if v_n <> 5 then raise exception 'FAIL: % notices', v_n; end if;
  v_checks := v_checks + 1;

  -- 8. The room is only for the two teams, and neither can book another scrim around it.
  update public.scrims set room_channel_id = '123' where id = v_s;
  for i in 1..3 loop
    perform set_config('request.jwt.claims', json_build_object('sub', u[i], 'role', 'authenticated')::text, true);
    select e into v_row from jsonb_array_elements(public.scrim_board() -> 'scrims') e where e ->> 'id' = v_s::text;
    if (v_row ->> 'channel_id') is distinct from (case when i < 3 then '123' end) then raise exception 'FAIL: channel for %', i; end if;
  end loop;
  begin
    perform public.scrim_post_as(u[2], v_at + interval '110 minutes', 5, null);
    raise exception 'FAIL: double-booked' using errcode = 'XX000';
  exception when sqlstate 'P0001' then null; end;
  v_checks := v_checks + 1;

  -- 9. Calling it off: not a third team or a player; the other team is told, not the one who did it.
  foreach x in array array[u[3], u[4]] loop
    begin
      perform public.scrim_cancel_as(x, v_s);
      raise exception 'FAIL: % called it off', x using errcode = 'XX000';
    exception when insufficient_privilege then null; end;
  end loop;
  if not exists (select 1 from public.cancelable_scrims_for(u[2]) c where c.scrim_id = v_s and c.opponent_tag = 'SC1') then raise exception 'FAIL: cancel list'; end if;
  perform public.scrim_cancel_as(u[2], v_s);
  if (select canceled_team_id from public.scrims where id = v_s) <> t[2] then raise exception 'FAIL: who called it off'; end if;
  if (select array_agg(user_id order by user_id) from public.notifications where kind = 'scrim_canceled' and ref_key = format('scrim:%s:off', v_s))
     <> (select array_agg(y order by y) from unnest(array[u[1], u[4], u[9]]) y) then raise exception 'FAIL: who was told'; end if;
  v_checks := v_checks + 1;

  -- 10. Staff: a reason, recusal, one readable audit line. Captains' own actions aren't in the log.
  v_s := public.scrim_post_as(u[2], v_at, 5, 'bad words');
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  begin
    perform public.admin_remove_scrim(v_s, 'Bad note');
    raise exception 'FAIL: not recused' using errcode = 'XX000';
  exception when insufficient_privilege then if sqlerrm not like 'Recused%' then raise; end if; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  begin
    perform public.admin_remove_scrim(v_s, 'Bad note');
    raise exception 'FAIL: a captain removed it' using errcode = 'XX000';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  begin
    perform public.admin_remove_scrim(v_s, ' ');
    raise exception 'FAIL: no reason' using errcode = 'XX000';
  exception when sqlstate 'P0001' then null; end;
  perform public.admin_remove_scrim(v_s, 'Bad note');
  if (select count(*) from public.audit_log where table_name = 'scrims') <> 1
     or not exists (select 1 from public.audit_log_public where action = 'scrim_removed' and row_id = v_s::text
                     and summary like 'Staff % took down the scrim post of SC2. Reason: Bad note') then
    raise exception 'FAIL: audit %', (select summary from public.audit_log_public where row_id = v_s::text); end if;
  v_checks := v_checks + 1;

  -- 11. A removed team's scrims disappear at once, then get called off; past ones are left alone.
  perform set_config('request.jwt.claims', '', true);
  v_s := public.scrim_post_as(u[3], v_at + interval '5 hours', 5, null);
  perform public.scrim_accept_as(u[2], v_s);
  insert into public.scrims (team_id, opponent_team_id, starts_at, status) values (t[3], t[2], now() - interval '1 hour', 'set') returning id into v_s2;
  perform set_config('hal.internal', 'on', true);
  update public.teams set status = 'removed' where id = t[3];
  perform set_config('hal.internal', '', true);
  if exists (select 1 from jsonb_array_elements(public.scrim_board() -> 'scrims') e where e ->> 'id' in (v_s::text, v_s2::text)) then raise exception 'FAIL: still listed'; end if;
  v_n := public.scrims_tidy();
  if v_n <> 1 or (select status from public.scrims where id = v_s) <> 'canceled' or (select status from public.scrims where id = v_s2) <> 'set' then
    raise exception 'FAIL: tidy (%)', v_n; end if;
  if public.scrims_tidy() <> 0 then raise exception 'FAIL: tidy twice'; end if;
  v_checks := v_checks + 1;

  -- 12. Banned captains can't, and nothing touched the league's own numbers.
  update public.profiles set banned_until = now() + interval '1 day' where id = u[1];
  begin
    perform public.scrim_post_as(u[1], v_at + interval '4 days', 5, null);
    raise exception 'FAIL: a banned captain posted' using errcode = 'XX000';
  exception when insufficient_privilege then null; end;
  if (select count(*) from public.matches where t[1] in (home_team_id, away_team_id)) <> 0 then raise exception 'FAIL: a scrim made a match'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
