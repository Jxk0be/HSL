-- No-show reports (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- Team A: u1 captain, u2–u4. Team B: u5 captain, u6–u8, u9 Staff on B. u10 Staff on no team, u11 nobody, u12 A's manager.
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 12));
  v_season uuid; v_a uuid; v_b uuid; v_m uuid; v_old uuid;
  v_res jsonb; v_text text;
  v_outbox bigint; v_audit bigint;
  x uuid; i int := 0; r record;
  v_checks int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '8' || lpad((floor(random() * 1e14))::bigint::text, 15, '0') || lpad(i::text, 2, '0'), 'full_name', 'ns' || i || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'ns' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[9], 'admin'), (u[10], 'admin');
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('NS ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'NS A ' || left(gen_random_uuid()::text, 4), 'NSA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'NS B ' || left(gen_random_uuid()::text, 4), 'NSB', u[5], 'approved') returning id into v_b;
  insert into public.team_members (team_id, season_id, user_id, role)
  values (v_a, v_season, u[2], 'starter'), (v_a, v_season, u[3], 'starter'), (v_a, v_season, u[4], 'starter'), (v_a, v_season, u[12], 'manager'),
         (v_b, v_season, u[6], 'starter'), (v_b, v_season, u[7], 'starter'), (v_b, v_season, u[8], 'starter'), (v_b, v_season, u[9], 'sub');
  insert into public.matches (season_id, week, stage, best_of, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by, schedule_by)
  values (v_season, 1, 'regular', 5, v_a, v_b, now() + interval '4 days', now() - interval '20 minutes', false, now() + interval '4 days', now() - interval '1 day') returning id into v_m;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, v_a, v_b, now() - interval '20 minutes', now() - interval '20 minutes') returning id into v_old;
  insert into public.player_checkins (match_id, user_id, team_id) select v_m, u[n], v_a from generate_series(1, 3) n;

  -- 1. Refused: 3 checked in, someone who isn't a captain, a match with the older rules, a stranger.
  for r in select * from (values (u[1], v_m, 'Your team needs 4%'), (u[2], v_m, 'Only a captain%'), (u[11], v_m, 'Only a captain%'),
                                 (u[5], v_m, 'Your team needs 4%'), (u[1], v_old, 'In this match only Staff%')) t(who, match, msg) loop
    begin
      perform public.report_no_show_as(r.who, r.match);
      raise exception 'FAIL: reported (%)', r.msg;
    exception when others then
      if sqlerrm not like r.msg then raise exception 'FAIL: expected %, got %', r.msg, sqlerrm; end if;
    end;
    v_checks := v_checks + 1;
  end loop;
  insert into public.player_checkins (match_id, user_id, team_id) values (v_m, u[4], v_a);

  -- 2. From 15 minutes to an hour after the start, both ends exact, and only with an agreed time.
  for r in select * from (values (interval '14 minutes 59 seconds', 'You can report a no-show from 15%'), (interval '1 hour', 'A no-show can be reported until%'),
                                 (interval '15 minutes', null), (interval '59 minutes', null)) t(ago, msg) loop
    perform set_config('hal.internal', 'on', true);
    alter table public.matches disable trigger zz_matches_clear_player_checkins;
    update public.matches set scheduled_at = now() - r.ago where id = v_m;
    alter table public.matches enable trigger zz_matches_clear_player_checkins;
    v_text := public.no_show_check(u[1], v_m) ->> 'problem';
    if v_text is distinct from r.msg and coalesce(v_text, '') not like coalesce(r.msg, '-') then raise exception 'FAIL: % after: %', r.ago, v_text; end if;
    v_checks := v_checks + 1;
  end loop;

  -- 3. Not once anything is scored.
  insert into public.report_submissions (match_id, team_id, submitted_by, home_series, away_series, maps) values (v_m, v_b, u[5], 3, 0, '[]');
  if public.no_show_check(u[1], v_m) ->> 'problem' not like 'This match already has scores%' then raise exception 'FAIL: reported over a score report'; end if;
  delete from public.report_submissions where match_id = v_m;
  update public.matches set status = 'scheduled' where id = v_m;
  v_checks := v_checks + 1;

  -- 4. The bot finds the match by itself; the manager can report too; nobody reads the table or runs the inner functions.
  if public.no_show_check(u[12]) ->> 'match_id' is distinct from v_m::text or public.no_show_check(u[12]) ->> 'problem' is not null
     or public.no_show_check(u[11]) is not null then raise exception 'FAIL: no_show_check'; end if;
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform 1 from public.no_show_reports;
    raise exception 'FAIL: the table is readable';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.report_no_show_as(u[5], v_m);
    raise exception 'FAIL: acted as someone else';
  exception when insufficient_privilege then null;
  end;
  v_res := public.match_no_show(v_m);
  if not (v_res ->> 'may_report')::boolean or v_res -> 'report' <> 'null'::jsonb then raise exception 'FAIL: state before: %', v_res; end if;
  reset role;
  v_checks := v_checks + 4;

  -- 5. Reported: a series forfeit at once, on the count, logged and sent.
  select coalesce(max(id), 0) into v_outbox from public.notifications_outbox;
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  set local role authenticated;
  v_res := public.report_no_show(v_m);
  reset role;
  if v_res <> jsonb_build_object('absent_team_id', v_b, 'forfeits', 1) then raise exception 'FAIL: result %', v_res; end if;
  if not exists (select 1 from public.matches where id = v_m and status = 'forfeit' and forfeit_team_id = v_b and winner_team_id = v_a and result_source = 'forfeit') then
    raise exception 'FAIL: not a forfeit'; end if;
  if (select forfeit_count from public.teams where id = v_b) <> 1 or (select forfeit_count from public.teams where id = v_a) <> 0 then raise exception 'FAIL: forfeit counts'; end if;
  if (select maps_won from public.match_results_v where match_id = v_m and team_id = v_a) <> 3 then raise exception 'FAIL: not 3-0'; end if;
  if (select string_agg(type, ',' order by type) from public.notifications_outbox where id > v_outbox) <> 'match_result,no_show' then raise exception 'FAIL: outbox'; end if;
  select string_agg(public.audit_summary(a.actor_role::text, null, a.action, a.table_name, a.row_id, a.old_data, a.new_data), ' | ') into v_text from public.audit_log a where a.id > v_audit;
  if v_text not like 'NSA reported NSB as a no-show in %: series forfeit' then raise exception 'FAIL: audit: %', v_text; end if;
  v_checks := v_checks + 6;

  -- 6. The other captain is too late, and visitors see what happened (not who pressed it).
  begin
    perform public.report_no_show_as(u[5], v_m);
    raise exception 'FAIL: reported twice';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  v_res := public.match_no_show(v_m);
  reset role;
  if (v_res ->> 'may_report')::boolean or not (v_res #>> '{report,stands}')::boolean or v_res #>> '{report,absent_team_id}' <> v_b::text or v_res::text like '%' || u[1] || '%' then
    raise exception 'FAIL: public state %', v_res; end if;
  v_checks := v_checks + 2;

  -- 7. Overturned by Staff only (recused on their own team, a reason needed): match, count and check-ins are back.
  for r in select * from (values (u[1], 'they came', 'Only Admin and Staff%'), (u[9], 'they came', 'Recused%'), (u[10], ' ', 'Give a reason%')) t(who, why, msg) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.who, 'role', 'authenticated')::text, true);
    begin
      perform public.admin_overturn_no_show(v_m, r.why);
      raise exception 'FAIL: overturned (%)', r.msg;
    exception when others then
      if sqlerrm not like r.msg then raise exception 'FAIL: expected %, got %', r.msg, sqlerrm; end if;
    end;
    v_checks := v_checks + 1;
  end loop;
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  set local role authenticated;
  v_res := public.admin_overturn_no_show(v_m, 'They were in the lobby');
  reset role;
  if not exists (select 1 from public.matches where id = v_m and status = 'scheduled' and forfeit_team_id is null and winner_team_id is null and confirmed_at is null and result_source is null)
     or (select forfeit_count from public.teams where id = v_b) <> 0 or exists (select 1 from public.match_results_v where match_id = v_m)
     or not public.team_checked_in(v_m, v_a) or v_res <> '{"bracket_exists": false}' then raise exception 'FAIL: not put back (%)', v_res; end if;
  select string_agg(public.audit_summary(a.actor_role::text, 'jo', a.action, a.table_name, a.row_id, a.old_data, a.new_data), ' | ') into v_text from public.audit_log a where a.id > v_audit;
  if v_text not like 'Staff jo overturned the no-show of NSB in %. Reason: They were in the lobby' then raise exception 'FAIL: audit: %', v_text; end if;
  begin
    perform public.admin_overturn_no_show(v_m, 'again');
    raise exception 'FAIL: overturned twice';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  v_checks := v_checks + 3;

  -- 8. The same match time can't be reported again; a new time can.
  if public.no_show_check(u[1], v_m) ->> 'problem' not like 'A no-show was already reported%' then raise exception 'FAIL: reported again after an overturn'; end if;
  perform set_config('hal.internal', 'on', true);
  update public.matches set scheduled_at = now() - interval '16 minutes' where id = v_m;
  insert into public.player_checkins (match_id, user_id, team_id) select v_m, u[n], v_a from generate_series(1, 4) n;
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', '', true);
  perform public.report_no_show_as(u[12], v_m, 'discord');
  v_checks := v_checks + 2;

  -- 9. A forfeit Staff replaced with another result has nothing left to overturn.
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  perform public.admin_forfeit_match(v_m, 'home', 'Other way around');
  if (public.match_no_show(v_m) #>> '{report,stands}')::boolean or (select forfeit_count from public.teams where id = v_b) <> 0 then raise exception 'FAIL: still stands'; end if;
  begin
    perform public.admin_overturn_no_show(v_m, 'x');
    raise exception 'FAIL: overturned a Staff forfeit';
  exception when sqlstate 'P0001' then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
