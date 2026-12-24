-- Transactions feed (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Migration team_transactions: roster moves on approved teams only, who did it, the public feed and
-- the Discord claim.
do $test$
declare
  a uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  b uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  st uuid := gen_random_uuid();
  v_season uuid; v_ta uuid; v_tb uuid; v_inv uuid; v_checks int := 0; x uuid; v_n int; v_row record;
  v_max bigint;
begin
  foreach x in array a || b || array[st] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'tx-' || x, 'full_name', 'tx' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'tx' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id = any (a || b || array[st]);
  insert into public.staff_roles (user_id, role) values (st, 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('TX ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', team_applications_required = false, roster_lock_at = null, max_roster = 7, max_starters = 4, max_subs = 3 where id = v_season;
  select coalesce(max(id), 0) into v_max from public.team_transactions;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TX A ' || left(gen_random_uuid()::text, 4), 'TXA', a[1], 'pending') returning id into v_ta;
  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'TX B ' || left(gen_random_uuid()::text, 4), 'TXB', b[1], 'approved') returning id into v_tb;
  insert into public.team_members (team_id, user_id) values (v_ta, a[2]), (v_ta, a[3]);
  perform set_config('hal.internal', '', true);

  -- 1. Joins on a pending team aren't transactions.
  if exists (select 1 from public.team_transactions where id > v_max and team_id = v_ta) then
    raise exception 'FAIL: pending team join logged';
  end if;
  v_checks := v_checks + 1;

  -- 2. A player accepting an invite to an approved team: joined, as a starter.
  perform set_config('request.jwt.claims', json_build_object('sub', b[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_inv := public.invite_player(v_tb, b[2]);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', b[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.respond_to_invite(v_inv, true);
  reset role;
  select * into v_row from public.team_transactions where id > v_max and team_id = v_tb order by id desc limit 1;
  if v_row.kind is distinct from 'joined' or v_row.user_id <> b[2] or v_row.role <> 'starter' or v_row.by_staff then
    raise exception 'FAIL: join not logged (%, %)', v_row.kind, v_row.role;
  end if;
  v_checks := v_checks + 1;

  -- 3. The player leaving on their own: left. The captain removing one: released (not by Staff).
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id, role) values (v_tb, b[3], 'starter'), (v_tb, b[4], 'sub'), (v_tb, b[5], 'sub');
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', b[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.leave_team(v_tb);
  reset role;
  if not exists (select 1 from public.team_transactions where id > v_max and team_id = v_tb and kind = 'left' and user_id = b[2]) then
    raise exception 'FAIL: leave not logged';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', b[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.remove_player(v_tb, b[3]);
  reset role;
  if not exists (select 1 from public.team_transactions where id > v_max and team_id = v_tb and kind = 'released' and user_id = b[3] and not by_staff) then
    raise exception 'FAIL: captain release not logged';
  end if;
  v_checks := v_checks + 2;

  -- 4. Staff removing a player: released by Staff.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.remove_player(v_tb, b[5]);
  reset role;
  if not exists (select 1 from public.team_transactions where id > v_max and team_id = v_tb and kind = 'released' and user_id = b[5] and by_staff) then
    raise exception 'FAIL: Staff release not marked';
  end if;
  v_checks := v_checks + 1;

  -- 5. Captain change and a new manager.
  perform set_config('request.jwt.claims', json_build_object('sub', b[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.transfer_captaincy(v_tb, b[4]);
  reset role;
  if not exists (select 1 from public.team_transactions where id > v_max and team_id = v_tb and kind = 'captain' and user_id = b[4] and prev_user_id = b[1]) then
    raise exception 'FAIL: captain change not logged';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', b[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.team_members set role = 'manager' where team_id = v_tb and user_id = b[1] and left_at is null;
  reset role;
  if not exists (select 1 from public.team_transactions where id > v_max and team_id = v_tb and kind = 'manager' and user_id = b[1]) then
    raise exception 'FAIL: manager switch not logged';
  end if;
  v_checks := v_checks + 2;

  -- 6. Approval: one row with the captain; the joins before it weren't logged.
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id) values (v_ta, a[4]);
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_set_team_paid(v_ta, true);
  update public.teams set status = 'approved' where id = v_ta;
  reset role;
  select count(*) into v_n from public.team_transactions where id > v_max and team_id = v_ta;
  if v_n <> 1 or not exists (select 1 from public.team_transactions where id > v_max and team_id = v_ta and kind = 'approved' and user_id = a[1] and by_staff) then
    raise exception 'FAIL: approval not logged as one row (%)', v_n;
  end if;
  v_checks := v_checks + 1;

  -- 7. Emergency subs and the import claim flag are left out.
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_ta, v_tb, now() + interval '1 day', now() + interval '1 day') returning id into x;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id, is_emergency, emergency_match_id) values (v_ta, b[6], true, x);
  perform set_config('hal.import_claim', 'on', true);
  insert into public.team_members (team_id, user_id, role) values (v_ta, a[5], 'sub');
  perform set_config('hal.import_claim', '', true);
  perform set_config('hal.internal', '', true);
  if exists (select 1 from public.team_transactions where id > v_max and user_id in (b[6], a[5])) then
    raise exception 'FAIL: emergency sub or import claim logged';
  end if;
  v_checks := v_checks + 1;

  -- 8. The public feed works signed out, with Activision IDs; the table and the claim don't.
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  select count(*) into v_n from public.team_transactions_feed(v_season, v_tb, 100, null) f where f.user_name like 'tx%';
  if v_n < 5 then raise exception 'FAIL: feed returned % rows', v_n; end if;
  begin
    perform 1 from public.team_transactions limit 1;
    raise exception 'FAIL: anon read the table';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.transactions_feed_claim(5);
    raise exception 'FAIL: anon claimed';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- 9. The claim stamps rows once; a release puts them back.
  update public.team_transactions set discord_posted_at = now() where id <= v_max and discord_posted_at is null;
  select count(*) into v_n from public.transactions_feed_claim(50);
  if v_n < 7 then raise exception 'FAIL: claim returned % rows', v_n; end if;
  select count(*) into v_n from public.transactions_feed_claim(50);
  if v_n <> 0 then raise exception 'FAIL: claimed twice'; end if;
  perform public.transactions_feed_release(array(select id from public.team_transactions where id > v_max and kind = 'approved'));
  select * into v_row from public.transactions_feed_claim(50);
  if v_row.kind is distinct from 'approved' or jsonb_array_length(v_row.roster) < 4 then
    raise exception 'FAIL: approval claim has no roster';
  end if;
  v_checks := v_checks + 3;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
