-- Team role colors (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 5));  -- 1 captain, 2 player on the team, 3 stranger, 4 Staff, 5 co-captain
  x uuid;
  c text;
  v_season uuid;
  v_team uuid;
  v_before bigint;
  v_n int;
  v_checks int := 0;
  v_ok boolean;
begin
  if not exists (select 1 from vault.secrets where name = 'discord_sync_url') then
    perform vault.create_secret('https://example.invalid/discord-sync', 'discord_sync_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'discord_sync_secret') then
    perform vault.create_secret('test-only', 'discord_sync_secret');
  end if;
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'rc ' || left(x::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'rc' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[4], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('RC Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false where id = v_season;

  -- 1. The color rule: readable ones pass; dark ones, staff lookalikes and anything that isn't #rrggbb don't.
  foreach c in array array['#c99400', '#4d9dff', '#f2f2f2', '#ff7f6a'] loop
    if not public.team_role_color_ok(c) then raise exception 'FAIL: % should be fine', c; end if;
  end loop;
  foreach c in array array['#000000', '#313338', '#0000ff', '#d5a945', '#d8ad4a', '#d91f2b', '#e03038', '#FFFFFF', 'ffffff', '#fff', 'red', ''] loop
    if public.team_role_color_ok(c) then raise exception 'FAIL: % should be refused', c; end if;
  end loop;
  v_checks := v_checks + 2;

  -- 2. A captain picks one while creating the team; a pending team queues nothing for a new color.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.teams (season_id, name, tag, captain_id, role_color)
  values (v_season, 'RC ' || left(u[1]::text, 6), 'RCQ', u[1], '#4d9dff') returning id into v_team;
  reset role;
  select coalesce(max(id), 0) into v_before from net.http_request_queue;
  set local role authenticated;
  update public.teams set role_color = '#5cc8ff' where id = v_team;
  reset role;
  if (select role_color from public.teams where id = v_team) is distinct from '#5cc8ff' then raise exception 'FAIL: captain change'; end if;
  if exists (select 1 from net.http_request_queue q where q.id > v_before) then raise exception 'FAIL: a pending team has no role to color'; end if;
  v_checks := v_checks + 2;

  -- 3. A refused color can't be saved.
  set local role authenticated;
  v_ok := false;
  begin update public.teams set role_color = '#d91f2b' where id = v_team; exception when check_violation then v_ok := true; end;
  reset role;
  if not v_ok then raise exception 'FAIL: staff red was saved'; end if;
  v_checks := v_checks + 1;

  -- 4. Approved: a new color queues one team sync, the same color none.
  perform set_config('request.jwt.claims', '', true);
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, season_id, user_id, role) values (v_team, v_season, u[2], 'starter'), (v_team, v_season, u[5], 'starter');
  alter table public.teams disable trigger teams_approval_guard;
  update public.teams set status = 'approved', co_captain_id = u[5] where id = v_team;
  alter table public.teams enable trigger teams_approval_guard;
  perform set_config('hal.internal', '', true);
  select coalesce(max(id), 0) into v_before from net.http_request_queue;
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.teams set role_color = '#1fb598' where id = v_team;
  update public.teams set role_color = '#1fb598' where id = v_team;
  reset role;
  select count(*) into v_n from net.http_request_queue q
   where q.id > v_before and convert_from(q.body, 'utf8')::jsonb @> jsonb_build_object('action', 'team_sync', 'team_id', v_team);
  if v_n <> 1 then raise exception 'FAIL: % syncs for one new color', v_n; end if;
  v_checks := v_checks + 1;

  -- 5. A player on the team and a stranger can't change it.
  foreach x in array array[u[2], u[3]] loop
    perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.teams set role_color = '#ff6fb5' where id = v_team;
    get diagnostics v_n = row_count;
    reset role;
    if v_n <> 0 then raise exception 'FAIL: % could change the color', x; end if;
  end loop;
  v_checks := v_checks + 1;

  -- 6. Staff can, and it's in the audit log.
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.teams set role_color = '#ff6fb5' where id = v_team;
  reset role;
  if (select role_color from public.teams where id = v_team) <> '#ff6fb5' then raise exception 'FAIL: Staff change'; end if;
  if not exists (select 1 from public.audit_log a where a.actor_id = u[4] and a.new_data ->> 'role_color' = '#ff6fb5') then
    raise exception 'FAIL: Staff change not audited';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
