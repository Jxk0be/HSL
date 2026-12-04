-- Scheduling desk (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Permissions (Staff allowed, caster and players refused), recusal (an Admin on a team), the
-- predicted outcome, set time (cancels proposals, refuses times past the deadline), extend the
-- deadline, forfeit one team / both (refused in playoffs), forfeit counts after overturns, the
-- audit lines and the outbox events.
do $test$
declare
  -- u1 Admin + captain A (recused on A's matches), u2 captain B, u3 Staff (no team), u4 caster
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_season uuid;
  v_a uuid; v_b uuid; v_c uuid;
  m_tbd uuid; m_po uuid; m_done uuid; m_fixed uuid;
  v_prop uuid;
  v_outbox bigint;
  v_res jsonb;
  r record;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '5' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'sd' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'sd' || left(id::text, 6) || '#1234567', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[1], 'owner'), (u[3], 'admin'), (u[4], 'caster');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('SD ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular' where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SD A ' || left(gen_random_uuid()::text, 4), 'SDA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SD B ' || left(gen_random_uuid()::text, 4), 'SDB', u[2], 'approved') returning id into v_b;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'SD C ' || left(gen_random_uuid()::text, 4), 'SDC', u[4], 'approved') returning id into v_c;

  -- A v B, team-scheduled, deadline in 3 days; only A proposed (4 days ago, so it "tried").
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 1, 'regular', v_a, v_b, now() + interval '3 days', now() + interval '3 days', true, now() + interval '3 days')
  returning id into m_tbd;
  perform set_config('hal.internal', 'on', true);
  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at, status, created_at)
  values (m_tbd, v_a, u[1], now() + interval '2 days', 'pending', now() - interval '4 days') returning id into v_prop;
  perform set_config('hal.internal', '', true);
  -- B v C playoff, team-scheduled; B v C regular, confirmed 2-0; B v C fixed time.
  insert into public.matches (season_id, week, stage, playoff_round, home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
  values (v_season, 9, 'playoff', 1, v_b, v_c, now() + interval '5 days', now() + interval '5 days', true, now() + interval '5 days')
  returning id into m_po;
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id, confirmed_at)
  values (v_season, 1, 'regular', v_b, v_c, now() - interval '2 days', now() - interval '2 days', 'confirmed', 2, 0, v_b, now())
  returning id into m_done;
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, 'regular', v_b, v_c, now() + interval '6 days', now() + interval '6 days')
  returning id into m_fixed;
  select coalesce(max(id), 0) into v_outbox from public.notifications_outbox;

  -- 1. A caster and a captain can't open the desk or act.
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform 1 from public.scheduling_desk(v_season);
    raise exception 'FAIL: caster opened the desk';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_forfeit_match(m_po, 'away', 'No show');
    raise exception 'FAIL: caster forfeited a match';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_set_match_time(m_fixed, now() + interval '1 day', 'x');
    raise exception 'FAIL: captain set a time';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- 2. The recused Admin sees A's match flagged and can't touch it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not (select recused from public.scheduling_desk(v_season) where match_id = m_tbd) then
    raise exception 'FAIL: Admin on team A should be recused';
  end if;
  begin
    perform public.admin_set_match_time(m_tbd, now() + interval '1 day', 'Agreed in DMs');
    raise exception 'FAIL: recused Admin set a time';
  exception when insufficient_privilege then
    if sqlerrm not like 'Recused%' then raise exception 'FAIL: recusal message: %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 3. Staff: the desk shows the pending proposal, who tried and the predicted outcome.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  select * into r from public.scheduling_desk(v_season) where match_id = m_tbd;
  if not r.home_tried or r.away_tried or r.predicted_outcome <> 'away_forfeits' or r.proposal_count <> 1
     or (r.pending_proposal ->> 'id')::uuid <> v_prop or r.recused then
    raise exception 'FAIL: desk row wrong %', row_to_json(r);
  end if;
  if (select predicted_outcome from public.scheduling_desk(v_season) where match_id = m_po) <> 'seed'
     or exists (select 1 from public.scheduling_desk(v_season, 1) where match_id = m_po) then
    raise exception 'FAIL: playoff outcome or week filter wrong';
  end if;
  if (select count(*) from public.match_time_history(m_tbd)) <> 1 then
    raise exception 'FAIL: history should list the proposal';
  end if;
  v_checks := v_checks + 3;

  -- 4. Set time: a reason is required, past the deadline is refused, then it works.
  begin
    perform public.admin_set_match_time(m_tbd, now() + interval '1 day', '  ');
    raise exception 'FAIL: no reason accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    perform public.admin_set_match_time(m_tbd, now() + interval '4 days', 'Teams agreed');
    raise exception 'FAIL: a time after the deadline was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%Extend the deadline first%' then raise exception 'FAIL: deadline message: %', sqlerrm; end if;
  end;
  perform public.admin_set_match_time(m_tbd, now() + interval '2 days', 'Teams agreed in their channel');
  reset role;
  if not exists (select 1 from public.matches where id = m_tbd and not time_tbd and scheduled_at > now() + interval '47 hours')
     or (select status from public.match_time_proposals where id = v_prop) <> 'cancelled'
     or not exists (select 1 from public.notifications_outbox where id > v_outbox and type = 'match_staff_action'
                     and payload ->> 'action' = 'time_set' and (payload ->> 'match_id')::uuid = m_tbd)
     or not exists (select 1 from public.notifications_outbox where id > v_outbox and type = 'match_time_proposal'
                     and (payload ->> 'proposal_id')::uuid = v_prop and (payload ->> 'quiet')::boolean) then
    raise exception 'FAIL: set time did not apply, cancel the proposal or queue the posts';
  end if;
  if not exists (select 1 from public.audit_log_public where row_id = m_tbd::text and action = 'time_set'
                  and summary like 'Staff % set the time of %(Teams agreed in their channel)') then
    raise exception 'FAIL: time_set audit line wrong: %', (select summary from public.audit_log_public where row_id = m_tbd::text and action = 'time_set');
  end if;
  v_checks := v_checks + 4;

  -- 5. Extend the deadline: later only, then it moves the placeholder time too.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_extend_deadline(m_po, now() + interval '4 days', 'Earlier');
    raise exception 'FAIL: an earlier deadline was accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform public.admin_extend_deadline(m_po, now() + interval '7 days', 'Server outage');
  begin
    perform public.admin_extend_deadline(m_fixed, now() + interval '7 days', 'x');
    raise exception 'FAIL: extended a fixed-time match';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  if not exists (select 1 from public.matches where id = m_po and play_by > now() + interval '6 days' and scheduled_at = play_by and time_tbd) then
    raise exception 'FAIL: deadline not extended';
  end if;
  v_checks := v_checks + 3;

  -- 6. Forfeits: no double forfeit in the playoffs; counts stay right through overturns.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_forfeit_match(m_po, 'both', 'Neither showed');
    raise exception 'FAIL: double forfeit in the playoffs';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%regular season only%' then raise exception 'FAIL: playoff message: %', sqlerrm; end if;
  end;
  v_res := public.admin_forfeit_match(m_done, 'away', 'Used an ineligible player');      -- overturns 2-0
  if (v_res ->> 'away_forfeits')::int <> 1 or (v_res ->> 'home_forfeits')::int <> 0 then
    raise exception 'FAIL: single forfeit counts %', v_res;
  end if;
  v_res := public.admin_forfeit_match(m_done, 'both', 'Both teams no-showed the replay');
  if (v_res ->> 'away_forfeits')::int <> 1 or (v_res ->> 'home_forfeits')::int <> 1 then
    raise exception 'FAIL: double forfeit after single should be 1 and 1, got %', v_res;
  end if;
  v_res := public.admin_forfeit_match(m_done, 'home', 'Correction');
  reset role;
  if (v_res ->> 'away_forfeits')::int <> 0 or (v_res ->> 'home_forfeits')::int <> 1
     or not exists (select 1 from public.matches where id = m_done and status = 'forfeit' and forfeit_team_id = v_b
                    and winner_team_id = v_c and not double_forfeit and result_source = 'forfeit') then
    raise exception 'FAIL: overturn to home forfeit wrong %', v_res;
  end if;
  if not exists (select 1 from public.audit_log_public where row_id = m_done::text and action = 'forfeit_set'
                  and summary like '%recorded a double forfeit in %(Both teams no-showed the replay)')
     or not exists (select 1 from public.notifications_outbox where id > v_outbox and type = 'match_staff_action'
                     and payload ->> 'action' = 'forfeit' and (payload ->> 'overturned')::boolean) then
    raise exception 'FAIL: forfeit audit line or outbox event missing';
  end if;
  v_checks := v_checks + 5;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
