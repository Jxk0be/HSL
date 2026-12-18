-- Team ban tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- admin_ban_team: Admins only, typed tag, unplayed matches forfeited, roster banned for good, team frozen.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
                    gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_owner uuid;
  v_staff uuid;
  v_season uuid;
  v_a uuid; v_b uuid; v_c uuid;
  v_match uuid;
  v_json jsonb;
  m public.matches;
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
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'tb' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'tb' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id = any (u);
  v_owner := u[6];
  v_staff := u[7];
  insert into public.staff_roles (user_id, role) values (v_owner, 'owner'), (v_staff, 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Ban ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null where id = v_season;

  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Ban A ' || left(gen_random_uuid()::text, 4), 'TBA', u[1], 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Ban B ' || left(gen_random_uuid()::text, 4), 'TBB', u[3], 'approved') returning id into v_b;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Ban C ' || left(gen_random_uuid()::text, 4), 'TBC', v_staff, 'approved') returning id into v_c;
  insert into public.team_members (team_id, user_id, role) values (v_a, u[2], 'sub');
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_a, v_b, now() + interval '1 day', now() + interval '1 day') returning id into v_match;
  update public.seasons set status = 'regular' where id = v_season;

  -- Staff can't ban a team; a wrong tag is refused.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_ban_team(v_a, 'Cronus on stream', 'TBA');
    raise exception 'FAIL: Staff banned a team';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    perform public.admin_team_ban_preview(v_a);
    raise exception 'FAIL: Staff read the ban preview';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  -- Nobody sets the ban columns by hand.
  begin
    update public.teams set banned_at = now() where id = v_b;
    raise exception 'FAIL: banned_at set by hand';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 3;

  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_ban_team(v_a, 'Cronus on stream', 'nope');
    raise exception 'FAIL: wrong tag accepted';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  -- A roster member with a staff role blocks the ban.
  begin
    perform public.admin_ban_team(v_c, 'Cronus on stream', 'TBC');
    raise exception 'FAIL: banned a team with a Staff member on it';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
    if sqlerrm not like '%staff role%' then raise exception 'FAIL: wrong message %', sqlerrm; end if;
  end;
  v_checks := v_checks + 2;

  -- The preview lists both players and the match to forfeit.
  v_json := public.admin_team_ban_preview(v_a);
  if jsonb_array_length(v_json->'players') <> 2 or jsonb_array_length(v_json->'forfeits') <> 1 then
    raise exception 'FAIL: preview %', v_json;
  end if;
  v_checks := v_checks + 1;

  -- The ban (tag case ignored).
  v_json := public.admin_ban_team(v_a, 'Cronus on stream', ' tba ');
  if (v_json->>'players')::int <> 2 or (v_json->>'forfeits')::int <> 1 then
    raise exception 'FAIL: ban result %', v_json;
  end if;
  begin
    perform public.admin_ban_team(v_a, 'Again', 'TBA');
    raise exception 'FAIL: banned twice';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 2;

  select * into m from public.matches where id = v_match;
  if m.status <> 'forfeit' or m.forfeit_team_id <> v_a or m.winner_team_id <> v_b then
    raise exception 'FAIL: match not forfeited to the opponent (% % %)', m.status, m.forfeit_team_id, m.winner_team_id;
  end if;
  if exists (select 1 from public.profiles where id in (u[1], u[2]) and (banned_until is null or extract(year from banned_until) < 9999)) then
    raise exception 'FAIL: players not banned for good';
  end if;
  if exists (select 1 from public.profiles where id = u[3] and banned_until is not null) then
    raise exception 'FAIL: the opponent was banned';
  end if;
  if (select count(*) from public.penalties where team_id = v_a) <> 3 then
    raise exception 'FAIL: expected 2 player penalties and 1 team penalty';
  end if;
  if (select banned_reason from public.teams where id = v_a) <> 'Cronus on stream' then
    raise exception 'FAIL: reason not saved';
  end if;
  if not exists (select 1 from public.audit_log_public where action = 'team_banned' and row_id = v_a::text
                  and summary like '%banned Ban A%from the league: 2 players banned, 1 unplayed matches forfeited. Reason: Cronus on stream') then
    raise exception 'FAIL: audit line missing: %',
      (select summary from public.audit_log_public where action = 'team_banned' and row_id = v_a::text);
  end if;
  v_checks := v_checks + 5;

  -- Frozen: the captain can't rename, leave or invite; Staff can't add anyone.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.teams set name = 'Renamed' where id = v_a;
    if found then raise exception 'FAIL: banned team renamed'; end if;
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    perform public.remove_player(v_a, u[2]);
    raise exception 'FAIL: banned team roster changed';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_add_player(v_a, u[4], null);
    raise exception 'FAIL: Staff added a player to a banned team';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- Everyone can see the ban and its roster.
  set local role anon;
  if not exists (select 1 from public.banned_teams() b where b.team_id = v_a and cardinality(b.user_ids) = 2
                  and b.reason = 'Cronus on stream') then
    raise exception 'FAIL: banned_teams() missing the team';
  end if;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
