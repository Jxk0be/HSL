-- Admin account actions (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- admin_remove_account / admin_kick_from_discord: admin only, never self, staff or a teammate
-- (recusal), never a current captain, never an account with league history; audited; the Discord
-- side is queued for discord-sync (pg_net requests are only sent on commit, so nothing goes out).
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
                    gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  -- u1 admin A, u2 admin B (plays on team T), u3 free agent, u4 player on T, u5 captain of T2,
  -- u6 captain of a removed team (history), u7 plain player (the caller in the "not admin" check)
  v_season uuid;
  v_t uuid; v_t2 uuid; v_t3 uuid;
  v_checks int := 0;
  v_json jsonb;
  x uuid;
begin
  -- Discord sync calls are queued only when the Vault secrets exist (set up in build step 3). Without
  -- them, add dummy ones here; they and the queued requests roll back with the test, so nothing is sent.
  if not exists (select 1 from vault.secrets where name = 'discord_sync_url') then
    perform vault.create_secret('https://example.invalid/discord-sync', 'discord_sync_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'discord_sync_secret') then
    perform vault.create_secret('test-only', 'discord_sync_secret');
  end if;

  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '9' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'aa' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'aa' || left(id::text, 6) || '#1234567', platform = 'xbox',
                             age_confirmed_at = now(), controller_confirmed_at = now(), cod_rank = 'gold'
   where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[1], 'admin'), (u[2], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then insert into public.seasons (name, status) values ('AA ' || gen_random_uuid(), 'signups') returning id into v_season; end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'AA T ' || left(gen_random_uuid()::text, 4), 'AAT', u[2], 'approved') returning id into v_t;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'AA T2 ' || left(gen_random_uuid()::text, 4), 'AAU', u[5], 'approved') returning id into v_t2;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'AA T3 ' || left(gen_random_uuid()::text, 4), 'AAV', u[6], 'approved') returning id into v_t3;
  insert into public.team_members (team_id, user_id, role) values (v_t, u[4], 'sub');
  update public.teams set status = 'removed' where id = v_t3;

  -- 1. Not an admin.
  perform set_config('request.jwt.claims', json_build_object('sub', u[7], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_account(u[3]);
    raise exception 'FAIL: a player removed an account';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    perform public.admin_kick_from_discord(u[3]);
    raise exception 'FAIL: a player kicked someone';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 2. Admin A: not self, not staff, not a current captain, not someone with history.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_account(u[1]);
    raise exception 'FAIL: removed own account';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%your own account%' then raise exception 'FAIL: self: %', sqlerrm; end if;
  end;
  begin
    perform public.admin_kick_from_discord(u[2]);
    raise exception 'FAIL: kicked another admin';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%staff role%' then raise exception 'FAIL: staff: %', sqlerrm; end if;
  end;
  begin
    perform public.admin_remove_account(u[5]);
    raise exception 'FAIL: removed a current captain';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%Transfer the captaincy%' then raise exception 'FAIL: captain: %', sqlerrm; end if;
  end;
  begin
    perform public.admin_remove_account(u[6]);
    raise exception 'FAIL: removed an account with history';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%league history%Ban them instead%' then raise exception 'FAIL: history: %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 4;

  -- 3. Recusal: admin B plays on team T, so can't act on u4 (also on T).
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_account(u[4]);
    raise exception 'FAIL: recused admin removed a teammate';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like 'Recused%' then raise exception 'FAIL: recusal: %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 4. Admin A removes a free agent: account gone, audit line written, roles stripped (queued).
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_json := public.admin_remove_account(u[3], false, 'Duplicate account');
  reset role;
  if exists (select 1 from auth.users where id = u[3]) or exists (select 1 from public.profiles where id = u[3]) then
    raise exception 'FAIL: removed account still exists';
  end if;
  if not exists (select 1 from public.audit_log_public where row_id = u[3]::text and action = 'account_removed'
                  and summary like '%removed the site account of aa%(Duplicate account)') then
    raise exception 'FAIL: no readable audit line for the removal';
  end if;
  if not exists (select 1 from net.http_request_queue q where convert_from(q.body, 'utf8')::jsonb ->> 'action' = 'user_removed') then
    raise exception 'FAIL: role strip not queued';
  end if;
  v_checks := v_checks + 3;

  -- 5. Admin A removes a rostered player with a kick: roster spot gone, kick queued.
  set local role authenticated;
  v_json := public.admin_remove_account(u[4], true);
  reset role;
  if (v_json ->> 'kicked')::boolean is not true then raise exception 'FAIL: kick not reported: %', v_json; end if;
  if exists (select 1 from public.team_members where user_id = u[4]) then
    raise exception 'FAIL: removed player still on a roster';
  end if;
  v_checks := v_checks + 2;

  -- 6. Kick only: account stays, audit line, kick queued with the site user id.
  set local role authenticated;
  perform public.admin_kick_from_discord(u[5], 'Left the league');
  reset role;
  if not exists (select 1 from public.profiles where id = u[5]) then raise exception 'FAIL: kick removed the account'; end if;
  if not exists (select 1 from public.audit_log_public where row_id = u[5]::text and action = 'discord_kicked'
                  and summary like '%kicked from Discord: aa%(Left the league)') then
    raise exception 'FAIL: no readable audit line for the kick';
  end if;
  if not exists (select 1 from net.http_request_queue q
                  where convert_from(q.body, 'utf8')::jsonb @> jsonb_build_object('action', 'kick_member', 'user_id', u[5])) then
    raise exception 'FAIL: kick not queued';
  end if;
  v_checks := v_checks + 3;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
