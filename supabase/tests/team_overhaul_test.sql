-- Team overhaul tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- admin_overhaul_team: Admins only, clears the roster after the lock, keeps the team and its matches, then a new
-- captain and players take over and rebrand it.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
                    gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_owner uuid;
  v_staff uuid;
  v_season uuid;
  v_a uuid; v_b uuid;
  v_match uuid;
  v_json jsonb;
  v_checks int := 0;
  x uuid;
begin
  if not exists (select 1 from vault.secrets where name = 'discord_sync_url') then
    perform vault.create_secret('https://example.invalid/discord-sync', 'discord_sync_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'discord_sync_secret') then
    perform vault.create_secret('test-only', 'discord_sync_secret');
  end if;

  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'to' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'to' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id = any (u);
  v_owner := u[7];
  v_staff := u[8];
  insert into public.staff_roles (user_id, role) values (v_owner, 'owner'), (v_staff, 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Overhaul ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;

  -- A: captain u1, co-captain u2, manager u3. B: captain u4. u5 and u6 are the new blood.
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Over A ' || left(gen_random_uuid()::text, 4), 'TOA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Over B ' || left(gen_random_uuid()::text, 4), 'TOB', u[4], 'approved') returning id into v_b;
  insert into public.team_members (team_id, user_id, role) values (v_a, u[2], 'starter'), (v_a, u[3], 'manager');
  update public.teams set co_captain_id = u[2], forfeit_count = 1 where id = v_a;
  insert into public.imported_players (external_key, name, team_id, role) values ('test:' || v_a, 'Held Spot', v_a, 'sub');
  insert into public.team_invites (team_id, user_id, invited_by, status) values (v_a, u[5], u[1], 'pending');
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_a, v_b, now() + interval '3 days', now() + interval '3 days') returning id into v_match;
  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at) values (v_match, v_a, u[1], now() + interval '2 days');
  -- Rosters are locked: an overhaul still works.
  update public.seasons set status = 'regular', roster_lock_at = now() - interval '1 day' where id = v_season;

  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_overhaul_team(v_a, 'New ownership', 'TOA');
    raise exception 'FAIL: Staff overhauled a team';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm <> 'Admins only' then raise exception 'FAIL: wrong message %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_overhaul_team(v_a, 'New ownership', 'nope');
    raise exception 'FAIL: wrong tag accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'Type the team tag%' then raise exception 'FAIL: wrong message %', sqlerrm; end if;
  end;
  begin
    perform public.admin_overhaul_team(v_a, ' ', 'TOA');
    raise exception 'FAIL: no reason accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'Give a reason%' then raise exception 'FAIL: wrong message %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- Refused while a match is under way.
  perform set_config('request.jwt.claims', '', true);
  update public.matches set status = 'live' where id = v_match;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_overhaul_team(v_a, 'New ownership', 'TOA');
    raise exception 'FAIL: overhauled during a match';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%match under way%' then raise exception 'FAIL: wrong message %', sqlerrm; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.matches set status = 'scheduled' where id = v_match;
  v_checks := v_checks + 1;

  -- The overhaul.
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_json := public.admin_overhaul_team(v_a, 'New ownership', ' toa ');
  if (v_json ->> 'released')::int <> 3 or (v_json ->> 'imported')::int <> 1 then
    raise exception 'FAIL: result %', v_json;
  end if;
  begin
    perform public.admin_overhaul_team(v_a, 'Again', 'TOA');
    raise exception 'FAIL: overhauled an empty roster';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm <> 'This roster is already empty' then raise exception 'FAIL: wrong message %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  if exists (select 1 from public.team_members where team_id = v_a and left_at is null) or public.imported_spots(v_a) <> 0 then
    raise exception 'FAIL: roster not empty';
  end if;
  if not exists (select 1 from public.teams where id = v_a and captain_id is null and co_captain_id is null
                  and status = 'approved' and forfeit_count = 1 and banned_at is null) then
    raise exception 'FAIL: the team changed more than its captains';
  end if;
  if exists (select 1 from public.profiles where id in (u[1], u[2], u[3]) and (banned_until is not null or not is_free_agent)) then
    raise exception 'FAIL: old players should be free agents and not banned';
  end if;
  if not exists (select 1 from public.matches where id = v_match and status = 'scheduled' and home_team_id = v_a) then
    raise exception 'FAIL: the schedule changed';
  end if;
  if exists (select 1 from public.team_invites where team_id = v_a and status = 'pending')
     or exists (select 1 from public.match_time_proposals where team_id = v_a and status = 'pending') then
    raise exception 'FAIL: the old captain left something open';
  end if;
  if (select count(*) from public.team_transactions where team_id = v_a and kind = 'released' and by_staff) <> 3 then
    raise exception 'FAIL: Transactions feed is missing the releases';
  end if;
  if not exists (select 1 from public.audit_log_public where action = 'team_overhauled' and row_id = v_a::text
                  and summary like '%cleared the roster of Over A%for an overhaul: 4 players released. Reason: New ownership') then
    raise exception 'FAIL: audit line: %', (select summary from public.audit_log_public where action = 'team_overhauled' and row_id = v_a::text);
  end if;
  v_checks := v_checks + 7;

  -- The new roster: the first player is captain, and an old player may come back.
  set local role authenticated;
  perform public.admin_add_player(v_a, u[5], null);
  perform public.admin_add_player(v_a, u[6], null);
  perform public.admin_add_player(v_a, u[2], null);
  perform public.admin_set_team_captain(v_a, u[6]);
  reset role;
  if (select captain_id from public.teams where id = v_a) <> u[6]
     or (select count(*) from public.team_members where team_id = v_a and left_at is null) <> 3 then
    raise exception 'FAIL: new roster';
  end if;
  v_checks := v_checks + 1;

  -- The new captain rebrands it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.teams set name = 'Rebrand ' || left(v_a::text, 4), tag = 'TOZ' where id = v_a;
  reset role;
  if (select tag from public.teams where id = v_a) <> 'TOZ' then
    raise exception 'FAIL: the new captain can''t rebrand';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
