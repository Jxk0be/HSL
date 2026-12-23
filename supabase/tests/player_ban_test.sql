-- Banning one player takes them off their team (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- Team A: u1 captain, u2 co-captain, u3 u4 starters, u5 sub, u6 manager, u7 Staff (sub).
  -- Team B: u8 captain (no co-captain), u9–u11 starters. Team C, pending: u12 captain. Team D, banned: u13 captain, u14.
  -- u15 Staff on no team, u16 Admin, u17 free agent (B's approved emergency sub), u18 free agent (next emergency sub).
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 18));
  v_season uuid; v_past uuid; v_a uuid; v_b uuid; v_c uuid; v_d uuid; v_old uuid; v_old2 uuid;
  v_m uuid; v_done uuid; v_req uuid; v_req2 uuid;
  x uuid; i int := 0;
  v_checks int := 0;
begin
  if not exists (select 1 from vault.secrets where name = 'discord_sync_url') then
    perform vault.create_secret('https://example.invalid/discord-sync', 'discord_sync_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'discord_sync_secret') then
    perform vault.create_secret('test-only', 'discord_sync_secret');
  end if;
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'pb' || i || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'pb' || left(id::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[7], 'admin'), (u[15], 'admin'), (u[16], 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('PB ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.seasons (name, status) values ('PB past ' || gen_random_uuid(), 'draft') returning id into v_past;

  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PB A ' || left(u[1]::text, 4), 'PBA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PB B ' || left(u[1]::text, 4), 'PBB', u[8], 'approved') returning id into v_b;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PB C ' || left(u[1]::text, 4), 'PBC', u[12], 'pending') returning id into v_c;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PB D ' || left(u[1]::text, 4), 'PBD', u[13], 'approved') returning id into v_d;
  -- Last season: u5 (now a sub on A) and Staff u15 were on different teams; u4 was on Staff u15's team.
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_past, 'PB Old ' || left(u[1]::text, 4), 'PBO', u[5], 'approved') returning id into v_old;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_past, 'PB Old2 ' || left(u[1]::text, 4), 'PBP', u[15], 'approved') returning id into v_old2;
  insert into public.team_members (team_id, user_id, role)
  values (v_a, u[2], 'starter'), (v_a, u[3], 'starter'), (v_a, u[4], 'starter'), (v_a, u[5], 'sub'), (v_a, u[6], 'manager'), (v_a, u[7], 'sub'),
         (v_b, u[9], 'starter'), (v_b, u[10], 'starter'), (v_b, u[11], 'starter'), (v_d, u[14], 'starter'), (v_old2, u[4], 'starter');
  update public.teams set co_captain_id = u[2] where id = v_a;
  update public.seasons set status = 'complete' where id = v_past;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, play_by, schedule_by)
  values (v_season, 1, v_a, v_b, now() + interval '1 day', now() + interval '1 day', now() + interval '3 days', now() + interval '12 hours') returning id into v_m;
  -- Started an hour ago, nobody has reported yet.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, play_by, schedule_by)
  values (v_season, 2, v_a, v_b, now() - interval '1 hour', now() - interval '1 hour', now() + interval '3 days', now() - interval '1 day') returning id into v_done;
  insert into public.player_checkins (match_id, user_id, team_id) values (v_m, u[5], v_a), (v_done, u[5], v_a), (v_m, u[3], v_a);
  perform set_config('hal.internal', '', true);

  -- 1. Staff still can't ban a teammate, this season's or an earlier one's, and nothing changes when refused.
  perform set_config('request.jwt.claims', json_build_object('sub', u[7], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.ban_player(u[5], now() + interval '7 days', 'Teammate');
    raise exception 'FAIL: banned a teammate';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.ban_player(u[4], now() + interval '7 days', 'Old teammate');
    raise exception 'FAIL: banned an old teammate who is on another team now';
  exception when insufficient_privilege then null;
  end;
  reset role;
  if (select count(*) from public.team_members where team_id = v_a and left_at is null) <> 7
     or exists (select 1 from public.profiles where id in (u[4], u[5]) and banned_until is not null) then
    raise exception 'FAIL: a refused ban changed something';
  end if;
  v_checks := v_checks + 3;

  -- 2. After the roster lock, a short ban takes a sub off the current team only.
  perform set_config('request.jwt.claims', '', true);
  update public.seasons set status = 'regular', roster_lock_at = now() - interval '1 day' where id = v_season;
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.ban_player(u[5], now() + interval '2 days', 'Threats in chat');
  reset role;
  if exists (select 1 from public.team_members where team_id = v_a and user_id = u[5] and left_at is null) then raise exception 'FAIL: still on the team'; end if;
  if not exists (select 1 from public.team_members where team_id = v_old and user_id = u[5] and left_at is null)
     or (select captain_id from public.teams where id = v_old) <> u[5] then raise exception 'FAIL: last season''s roster changed'; end if;
  if not exists (select 1 from public.team_transactions where team_id = v_a and user_id = u[5] and kind = 'released' and by_staff) then raise exception 'FAIL: not in Transactions'; end if;
  if not exists (select 1 from public.audit_log where actor_id = u[15] and table_name = 'team_members' and new_data ? 'left_at'
                  and row_id = (select id::text from public.team_members where team_id = v_a and user_id = u[5])) then raise exception 'FAIL: removal not in the audit log'; end if;
  if (select banned_until from public.profiles where id = u[5]) is null
     or (select count(*) from public.penalties where user_id = u[5] and type = 'ban') <> 1 then raise exception 'FAIL: no ban or penalty'; end if;
  v_checks := v_checks + 5;

  -- 3. Their check-in is taken back for the next match, not for the one that started; a teammate's stays.
  if (select withdrawn_at from public.player_checkins where match_id = v_m and user_id = u[5]) is null
     or (select withdrawn_at from public.player_checkins where match_id = v_done and user_id = u[5]) is not null
     or (select withdrawn_at from public.player_checkins where match_id = v_m and user_id = u[3]) is not null then raise exception 'FAIL: check-ins'; end if;
  v_checks := v_checks + 1;

  -- 4. Lifting a ban puts nobody back and takes nobody off.
  set local role authenticated;
  perform public.ban_player(u[5], null, 'Appeal accepted');
  perform public.ban_player(u[3], null, 'Never banned');
  reset role;
  if exists (select 1 from public.team_members where team_id = v_a and user_id = u[5] and left_at is null)
     or not exists (select 1 from public.team_members where team_id = v_a and user_id = u[3] and left_at is null)
     or (select banned_until from public.profiles where id = u[5]) is not null then raise exception 'FAIL: lifting a ban'; end if;
  v_checks := v_checks + 1;

  -- 5. Captain: the co-captain takes over. Then that one too: no captain, the team stays.
  set local role authenticated;
  perform public.ban_player(u[1], '9999-12-31', 'Cheating');
  reset role;
  if not exists (select 1 from public.teams where id = v_a and captain_id = u[2] and co_captain_id is null and status = 'approved') then raise exception 'FAIL: the co-captain didn''t take over'; end if;
  if not exists (select 1 from public.team_transactions where team_id = v_a and kind = 'captain' and user_id = u[2] and prev_user_id = u[1]) then raise exception 'FAIL: new captain not in Transactions'; end if;
  set local role authenticated;
  perform public.ban_player(u[2], '9999-12-31', 'Cheating too');
  perform public.ban_player(u[6], now() + interval '30 days', 'Manager');
  perform public.ban_player(u[12], now() + interval '30 days', 'Pending captain');
  reset role;
  if not exists (select 1 from public.teams where id = v_a and captain_id is null and status = 'approved' and banned_at is null) then raise exception 'FAIL: captainless team'; end if;
  if exists (select 1 from public.team_members where team_id = v_a and user_id in (u[1], u[2], u[6]) and left_at is null) then raise exception 'FAIL: captain, co-captain or manager stayed'; end if;
  if not exists (select 1 from public.teams where id = v_c and captain_id is null and status = 'pending')
     or exists (select 1 from public.team_members where team_id = v_c and left_at is null) then raise exception 'FAIL: pending team'; end if;
  v_checks := v_checks + 5;

  -- 6. A co-captain leaves the slot empty; the captain stays.
  perform set_config('request.jwt.claims', '', true);
  update public.teams set captain_id = u[3] where id = v_a;
  update public.teams set co_captain_id = u[4] where id = v_a;
  perform set_config('request.jwt.claims', json_build_object('sub', u[16], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.ban_player(u[4], now() + interval '1 day', 'Co-captain');
  reset role;
  if not exists (select 1 from public.teams where id = v_a and captain_id = u[3] and co_captain_id is null) then raise exception 'FAIL: co-captain'; end if;
  v_checks := v_checks + 1;

  -- 7. A team ban keeps its roster, and so does banning one of its players again or changing the length.
  set local role authenticated;
  perform public.admin_ban_team(v_d, 'Cheating as a team', 'PBD');
  perform public.ban_player(u[14], now() + interval '90 days', 'Shorter');
  perform public.ban_player(u[13], '9999-12-31', 'Captain again');
  reset role;
  if (select count(*) from public.team_members where team_id = v_d and left_at is null) <> 2
     or (select captain_id from public.teams where id = v_d) is distinct from u[13]
     or (select cardinality(user_ids) from public.banned_teams() where team_id = v_d) <> 2 then raise exception 'FAIL: the banned team''s roster changed'; end if;
  v_checks := v_checks + 1;

  -- 8. A free agent's post, invites and emergency sub spots close; the team can ask someone else.
  perform set_config('request.jwt.claims', '', true);
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.free_agent_posts (user_id, platform, preferred_role, active) values (u[17], 'xbox', 'AR', true);
  perform set_config('hal.internal', 'on', true);
  insert into public.team_invites (team_id, user_id, invited_by, status) values (v_b, u[17], u[8], 'pending');
  perform set_config('hal.internal', '', true);
  insert into public.match_absences (match_id, team_id, user_id, created_by) values (v_m, v_b, u[11], u[8]);
  insert into public.roster_requests (type, team_id, user_id, match_id, requested_by) values ('emergency_sub', v_b, u[17], v_m, u[8]) returning id into v_req;
  perform public.respond_emergency_sub_as(u[17], v_req, true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.roster_requests set status = 'approved' where id = v_req;
  begin
    update public.roster_requests set status = 'denied' where id = v_req;
    raise exception 'FAIL: an approved request was changed by hand';
  exception when others then
    if sqlerrm <> 'This request has already been reviewed' then raise; end if;
  end;
  reset role;
  if not exists (select 1 from public.team_members where user_id = u[17] and is_emergency and left_at is null) then raise exception 'FAIL: test setup, no emergency spot'; end if;
  insert into public.bot_events (match_id, team_id, kind) values (v_m, v_b, 'esub_done:' || v_req);
  set local role authenticated;
  perform public.ban_player(u[17], now() + interval '7 days', 'Free agent');
  reset role;
  if exists (select 1 from public.free_agent_posts where user_id = u[17] and active)
     or exists (select 1 from public.team_invites where user_id = u[17] and status = 'pending') then raise exception 'FAIL: post or invite still open'; end if;
  if exists (select 1 from public.team_members where user_id = u[17] and left_at is null)
     or (select status from public.roster_requests where id = v_req) <> 'denied'
     or exists (select 1 from public.match_checked_in(v_m) where user_id = u[17]) then raise exception 'FAIL: emergency sub spot still open'; end if;
  if exists (select 1 from public.bot_events where kind = 'esub_done:' || v_req)
     or not exists (select 1 from public.notifications_outbox where type = 'emergency_sub_reviewed' and payload ->> 'request_id' = v_req::text) then raise exception 'FAIL: the team isn''t told'; end if;
  perform set_config('request.jwt.claims', '', true);
  insert into public.roster_requests (type, team_id, user_id, match_id, requested_by) values ('emergency_sub', v_b, u[18], v_m, u[8]) returning id into v_req2;
  perform public.respond_emergency_sub_as(u[18], v_req2, true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.roster_requests set status = 'approved' where id = v_req2;
  reset role;
  v_checks := v_checks + 5;

  -- 9. An emergency sub spot in a match that has started stays as history.
  perform set_config('request.jwt.claims', '', true);
  update public.matches set scheduled_at = now() - interval '5 minutes' where id = v_m;
  perform set_config('request.jwt.claims', json_build_object('sub', u[15], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.ban_player(u[18], now() + interval '7 days', 'After the match');
  reset role;
  if (select status from public.roster_requests where id = v_req2) <> 'approved'
     or not exists (select 1 from public.team_members where user_id = u[18] and is_emergency and left_at is null) then raise exception 'FAIL: a started match''s sub was removed'; end if;
  v_checks := v_checks + 1;

  -- 10. A captain with no co-captain, and a ban on someone with no team at all, both work; the flags are put back.
  set local role authenticated;
  perform public.ban_player(u[8], now() + interval '7 days', 'Only captain');
  perform public.ban_player(u[8], now() + interval '70 days', 'Longer');
  reset role;
  if (select captain_id from public.teams where id = v_b) is not null
     or exists (select 1 from public.team_members where team_id = v_b and user_id = u[8] and left_at is null) then raise exception 'FAIL: captain with no co-captain'; end if;
  if coalesce(current_setting('hal.internal', true), '') <> '' or coalesce(current_setting('hal.no_audit', true), '') <> '' then raise exception 'FAIL: flags left on'; end if;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
