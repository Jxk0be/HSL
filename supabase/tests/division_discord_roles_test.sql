-- Discord division roles: what queues a sync (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  v_cap uuid := gen_random_uuid();
  v_season uuid;
  v_draft uuid;
  v_a uuid;
  v_b uuid;
  v_c uuid;
  v_team uuid;
  v_before bigint;
  v_audit bigint;
  v_checks int := 0;
begin
  -- Sync calls are queued only when the Vault secrets exist; dummy ones roll back with the test.
  if not exists (select 1 from vault.secrets where name = 'discord_sync_url') then
    perform vault.create_secret('https://example.invalid/discord-sync', 'discord_sync_url');
  end if;
  if not exists (select 1 from vault.secrets where name = 'discord_sync_secret') then
    perform vault.create_secret('test-only', 'discord_sync_secret');
  end if;
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (v_cap, 'authenticated', 'authenticated', v_cap || '@test.hal', jsonb_build_object('provider_id', 'd-' || v_cap, 'full_name', 'dr'), now(), now());
  update public.profiles set activision_id = 'dr' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = v_cap;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('DR Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', crimson_tiers_required = false where id = v_season;
  insert into public.seasons (name, status) values ('DR Draft ' || gen_random_uuid(), 'draft') returning id into v_draft;

  -- A division added to a season that isn't running: nothing to do on Discord.
  select coalesce(max(id), 0) into v_before from net.http_request_queue;
  insert into public.divisions (season_id, name, tier) values (v_draft, 'DR Draft division', 1);
  if exists (select 1 from net.http_request_queue q where q.id > v_before) then
    raise exception 'FAIL: a draft season''s division must not queue a sync';
  end if;
  v_checks := v_checks + 1;

  -- Added to a running season: synced.
  insert into public.divisions (season_id, name, tier) values (v_season, 'DR A ' || left(v_cap::text, 4), 90) returning id into v_a;
  insert into public.divisions (season_id, name, tier) values (v_season, 'DR B ' || left(v_cap::text, 4), 91) returning id into v_b;
  insert into public.divisions (season_id, name, tier) values (v_season, 'DR C ' || left(v_cap::text, 4), 92) returning id into v_c;
  if (select count(*) from net.http_request_queue q where q.id > v_before
         and convert_from(q.body, 'utf8')::jsonb ->> 'action' = 'divisions_sync') <> 3 then
    raise exception 'FAIL: each division added to a running season should queue divisions_sync';
  end if;
  v_checks := v_checks + 1;

  -- The sync saving a role id, or a change of ranks, queues nothing and isn't in the audit log.
  select max(id) into v_before from net.http_request_queue;
  select coalesce(max(id), 0) into v_audit from public.audit_log;
  update public.divisions set discord_role_id = '777' where id = v_b;
  if exists (select 1 from public.audit_log a where a.id > v_audit) then
    raise exception 'FAIL: storing a role id must not be audited';
  end if;
  update public.divisions set tier = 93 where id = v_c;
  if exists (select 1 from net.http_request_queue q where q.id > v_before) then
    raise exception 'FAIL: storing a role id or a tier must not queue a sync';
  end if;
  v_checks := v_checks + 2;

  -- A rename is synced.
  update public.divisions set name = name || ' x' where id = v_b;
  if not exists (select 1 from net.http_request_queue q where q.id > v_before
                    and convert_from(q.body, 'utf8')::jsonb ->> 'action' = 'divisions_sync') then
    raise exception 'FAIL: renaming a division should queue divisions_sync';
  end if;
  v_checks := v_checks + 1;

  -- A pending team moved between divisions: nothing yet. An approved one: its players swap roles.
  insert into public.teams (season_id, name, tag, captain_id, division_id, requested_division_id)
  values (v_season, 'DR ' || left(v_cap::text, 6), 'DRT', v_cap, v_a, v_a) returning id into v_team;
  select max(id) into v_before from net.http_request_queue;
  update public.teams set division_id = v_b where id = v_team;
  if exists (select 1 from net.http_request_queue q where q.id > v_before) then
    raise exception 'FAIL: moving a pending team must not queue a sync';
  end if;
  perform set_config('hal.internal', 'on', true);
  alter table public.teams disable trigger teams_approval_guard;
  update public.teams set status = 'approved' where id = v_team;
  alter table public.teams enable trigger teams_approval_guard;
  select max(id) into v_before from net.http_request_queue;
  update public.teams set division_id = v_a where id = v_team;
  if not exists (select 1 from net.http_request_queue q where q.id > v_before
                    and convert_from(q.body, 'utf8')::jsonb @> jsonb_build_object('action', 'team_sync', 'team_id', v_team)) then
    raise exception 'FAIL: moving an approved team should queue team_sync';
  end if;
  v_checks := v_checks + 2;

  -- Deleting a division sends its role along.
  select max(id) into v_before from net.http_request_queue;
  delete from public.divisions where id = v_b;
  if not exists (select 1 from net.http_request_queue q where q.id > v_before
                    and convert_from(q.body, 'utf8')::jsonb @> '{"action": "divisions_sync", "removed_role_id": "777"}') then
    raise exception 'FAIL: deleting a division should send its role id';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
