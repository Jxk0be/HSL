-- CSV import (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- import_apply: dry run writes nothing, apply writes teams/players/matches/maps/stats with no
-- Discord sync or outbox events, a second run (same or changed checksum) adds nothing; stats count
-- in stat_lines/match_caster_stats and stay off the casters' queue; signing in with an imported
-- Discord id claims the player (rostered, not a roster change, designated captain made captain);
-- unclaimed players hold roster spots; admin link (with recusal), merge and set captain; privacy.
do $test$
declare
  -- u1 Admin (rostered on team 2 after linking test), u2 Staff, u3 plain player, u4 signs in as imported player 1
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  u4 uuid := gen_random_uuid();
  u5 uuid := gen_random_uuid();
  v_tag text := upper(substr(md5(random()::text), 1, 3));
  v_discord text := '9' || lpad((floor(random() * 1e15))::bigint::text, 17, '0');
  v_season uuid;
  v_batch uuid;
  v_payload jsonb;
  v_res jsonb;
  v_outbox bigint;
  t1 uuid; t2 uuid; p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid; m1 uuid;
  v_n int;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'ci' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'ci' || left(id::text, 6) || '#1234567', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[1], 'owner'), (u[2], 'admin');

  -- Reuse the running season (or make one) through pre-seeded import keys.
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('CI ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular', roster_lock_at = null where id = v_season;
  insert into public.import_batches (source, checksum) values ('test seed', 'seed-' || gen_random_uuid()) returning id into v_batch;
  insert into public.import_keys (key, kind, row_id, batch_id) values ('season:ci-' || v_tag, 'season', v_season, v_batch);

  v_payload := jsonb_build_object(
    'source', 'test', 'checksum', 'ci-' || gen_random_uuid(),
    'season', jsonb_build_object('key', 'season:ci-' || v_tag),
    'division', jsonb_build_object('key', 'division:ci-' || v_tag, 'name', 'CI ' || v_tag),
    'teams', jsonb_build_array(
      jsonb_build_object('key', 'team:ci1-' || v_tag, 'name', 'CI One ' || v_tag, 'tag', v_tag || '1', 'status', 'approved', 'forfeit_count', 0),
      jsonb_build_object('key', 'team:ci2-' || v_tag, 'name', 'CI Two ' || v_tag, 'tag', v_tag || '2', 'status', 'approved', 'forfeit_count', 2)),
    'players', jsonb_build_array(
      jsonb_build_object('key', 'player:ci1-' || v_tag, 'name', 'Alpha', 'discord_id', v_discord, 'team_key', 'team:ci1-' || v_tag, 'role', 'starter', 'captain', true),
      jsonb_build_object('key', 'player:ci2-' || v_tag, 'name', 'Bravo', 'team_key', 'team:ci1-' || v_tag, 'role', 'sub'),
      jsonb_build_object('key', 'player:ci3-' || v_tag, 'name', 'Charlie', 'team_key', 'team:ci2-' || v_tag, 'role', 'starter'),
      jsonb_build_object('key', 'player:ci4-' || v_tag, 'name', 'Delta', 'note', 'dupe?'),
      jsonb_build_object('key', 'player:ci5-' || v_tag, 'name', 'Echo')),
    'matches', jsonb_build_array(
      jsonb_build_object('key', 'match:ci1-' || v_tag, 'week', 1, 'home_key', 'team:ci1-' || v_tag, 'away_key', 'team:ci2-' || v_tag,
        'scheduled_at', now() - interval '10 days', 'play_by', now() - interval '8 days', 'confirmed_at', now() - interval '10 days',
        'forfeit', null, 'home_series', 2, 'away_series', 0,
        'maps', jsonb_build_array(
          jsonb_build_object('number', 1, 'mode', 'Hardpoint', 'map', 'Sentry', 'home_score', 250, 'away_score', 200),
          jsonb_build_object('number', 2, 'mode', 'Search & Destroy', 'map', 'Coal', 'home_score', 6, 'away_score', 3))),
      jsonb_build_object('key', 'match:ci2-' || v_tag, 'week', 2, 'home_key', 'team:ci2-' || v_tag, 'away_key', 'team:ci1-' || v_tag,
        'scheduled_at', now() - interval '3 days', 'play_by', now() - interval '1 day', 'confirmed_at', now() - interval '3 days',
        'forfeit', 'home', 'maps', '[]'::jsonb)),
    'stats', jsonb_build_array(
      jsonb_build_object('key', 'stat:ci1-' || v_tag, 'match_key', 'match:ci1-' || v_tag, 'map_number', 1, 'team_key', 'team:ci1-' || v_tag, 'player_key', 'player:ci1-' || v_tag, 'kills', 30, 'deaths', 20),
      jsonb_build_object('key', 'stat:ci2-' || v_tag, 'match_key', 'match:ci1-' || v_tag, 'map_number', 2, 'team_key', 'team:ci1-' || v_tag, 'player_key', 'player:ci1-' || v_tag, 'kills', 10, 'deaths', 5),
      jsonb_build_object('key', 'stat:ci3-' || v_tag, 'match_key', 'match:ci1-' || v_tag, 'map_number', 1, 'team_key', 'team:ci2-' || v_tag, 'player_key', 'player:ci3-' || v_tag, 'kills', 20, 'deaths', 30),
      jsonb_build_object('key', 'stat:ci4-' || v_tag, 'match_key', 'match:ci1-' || v_tag, 'map_number', 1, 'team_key', 'team:ci2-' || v_tag, 'player_key', 'player:ci4-' || v_tag, 'kills', 5, 'deaths', 9),
      jsonb_build_object('key', 'stat:ci5-' || v_tag, 'match_key', 'match:ci1-' || v_tag, 'map_number', 2, 'team_key', 'team:ci2-' || v_tag, 'player_key', 'player:ci5-' || v_tag, 'kills', 4, 'deaths', 7)));
  select coalesce(max(id), 0) into v_outbox from public.notifications_outbox;

  -- 1. Dry run: counts, nothing written.
  v_res := public.import_apply(v_payload, false);
  if v_res ->> 'status' <> 'dry_run' or (v_res ->> 'teams')::int <> 2 or (v_res ->> 'players')::int <> 5
     or (v_res ->> 'matches')::int <> 2 or (v_res ->> 'match_maps')::int <> 2 or (v_res ->> 'stats')::int <> 5
     or exists (select 1 from public.teams where name = 'CI One ' || v_tag)
     or exists (select 1 from public.import_keys where key = 'team:ci1-' || v_tag)
     or exists (select 1 from public.import_batches where checksum = v_payload ->> 'checksum') then
    raise exception 'FAIL: dry run %', v_res;
  end if;
  v_checks := v_checks + 1;

  -- 2. Apply: rows, no captain, forfeit result and counts, no outbox events.
  v_res := public.import_apply(v_payload, true);
  select row_id into t1 from public.import_keys where key = 'team:ci1-' || v_tag;
  select row_id into t2 from public.import_keys where key = 'team:ci2-' || v_tag;
  select row_id into p1 from public.import_keys where key = 'player:ci1-' || v_tag;
  select row_id into p2 from public.import_keys where key = 'player:ci2-' || v_tag;
  select row_id into p3 from public.import_keys where key = 'player:ci3-' || v_tag;
  select row_id into p4 from public.import_keys where key = 'player:ci4-' || v_tag;
  select row_id into p5 from public.import_keys where key = 'player:ci5-' || v_tag;
  select row_id into m1 from public.import_keys where key = 'match:ci1-' || v_tag;
  if v_res ->> 'status' <> 'applied'
     or not exists (select 1 from public.teams where id = t1 and captain_id is null and imported_at is not null and status = 'approved')
     or not exists (select 1 from public.teams where id = t2 and forfeit_count = 2)
     or exists (select 1 from public.team_members where team_id in (t1, t2))
     or not exists (select 1 from public.matches where id = m1 and status = 'confirmed' and home_series = 2 and winner_team_id = t1 and result_source = 'admin' and not time_tbd)
     or not exists (select 1 from public.matches m join public.import_keys k on k.row_id = m.id
                     where k.key = 'match:ci2-' || v_tag and m.status = 'forfeit' and m.forfeit_team_id = t2 and m.winner_team_id = t1 and not m.double_forfeit)
     or (select count(*) from public.match_maps where match_id = m1) <> 2
     or exists (select 1 from public.notifications_outbox where id > v_outbox)
     or not exists (select 1 from public.audit_log_public where action = 'csv_import' and summary like 'HSL bot imported % 2 teams, 5 players, 2 matches, 5 stat lines') then
    raise exception 'FAIL: apply %', v_res;
  end if;
  v_checks := v_checks + 1;

  -- 3. Same payload again, then a changed checksum: nothing new.
  v_res := public.import_apply(v_payload, true);
  if v_res ->> 'status' <> 'already_applied' then
    raise exception 'FAIL: second run %', v_res;
  end if;
  v_res := public.import_apply(jsonb_set(v_payload, '{checksum}', to_jsonb('ci2-' || gen_random_uuid())), true);
  if v_res ->> 'status' <> 'applied' or (v_res ->> 'teams_existing')::int <> 2 or (v_res ->> 'stats_existing')::int <> 5
     or v_res ? 'teams' or v_res ? 'stats'
     or (select count(*) from public.imported_players where external_key like 'player:ci%-' || v_tag) <> 5 then
    raise exception 'FAIL: re-run with a new checksum %', v_res;
  end if;
  v_checks := v_checks + 2;

  -- 4. Stats: stat_lines and match_caster_stats include them; the casters' queue skips the match.
  if (select count(*) from public.stat_lines() where match_id = m1) <> 5
     or not exists (select 1 from public.stat_lines() where player_key = 'i:' || p1 and name = 'Alpha' and kills = 30 and map_won)
     or (select count(*) from public.match_caster_stats(m1)) <> 5
     or exists (select 1 from public.match_caster_stats(m1) where player_key not like 'i:%') then
    raise exception 'FAIL: imported stats not counted';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if exists (select 1 from public.caster_stats_queue() where match_id = m1) then
    raise exception 'FAIL: imported match in the stats queue';
  end if;
  reset role;
  v_checks := v_checks + 2;

  -- 5. Unclaimed players hold their spots.
  select open into v_n from public.team_open_spots(t1);
  if v_n <> (select max_roster from public.seasons where id = v_season) - 2 then
    raise exception 'FAIL: open spots ignore imported players (%)', v_n;
  end if;
  v_checks := v_checks + 1;

  -- 6. Signing in with the imported Discord id claims the player: rostered (not a roster change),
  --    made captain, stats now under the profile.
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u4, 'authenticated', 'authenticated', u4 || '@test.hal',
          jsonb_build_object('provider_id', v_discord, 'full_name', 'alpha'), now(), now());
  if not exists (select 1 from public.imported_players where id = p1 and user_id = u4 and claimed_at is not null)
     or not exists (select 1 from public.team_members where team_id = t1 and user_id = u4 and role = 'starter' and left_at is null)
     or not exists (select 1 from public.teams where id = t1 and captain_id = u4 and roster_changes_used = 0)
     or not exists (select 1 from public.stat_lines() where player_key = u4::text and match_id = m1)
     or exists (select 1 from public.stat_lines() where player_key = 'i:' || p1)
     or (select open from public.team_open_spots(t1)) <> (select max_roster from public.seasons where id = v_season) - 2
     or not exists (select 1 from public.audit_log_public where row_id = p1::text and action = 'imported_player_linked' and summary like 'HSL bot linked imported player Alpha%') then
    raise exception 'FAIL: claim on sign-in';
  end if;
  v_checks := v_checks + 1;

  -- 7. Privacy: players can't read imported rows or the admin list; the public list shows the unclaimed only.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if exists (select 1 from public.imported_players) or exists (select 1 from public.imported_map_stats) then
    raise exception 'FAIL: a player read imported rows';
  end if;
  begin
    perform 1 from public.admin_imported_players();
    raise exception 'FAIL: a player opened the imported players list';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_link_imported_player(p2, u[3]);
    raise exception 'FAIL: a player linked an imported player';
  exception when insufficient_privilege then null;
  end;
  reset role;
  set local role anon;
  if (select count(*) from public.team_imported_players(t1)) <> 1
     or not exists (select 1 from public.team_imported_players(t1) where name = 'Bravo' and role = 'sub') then
    raise exception 'FAIL: public waiting list';
  end if;
  reset role;
  v_checks := v_checks + 2;

  -- 8. Staff link Charlie to u1 (an Admin); Staff picks the captain of team 2; u1 is then recused on team 2.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.admin_link_imported_player(p3, u[1]) <> 'claimed'
     or (select count(*) from public.admin_imported_players() where id in (p1, p2, p3, p4, p5)) <> 5 then
    raise exception 'FAIL: Staff link';
  end if;
  begin
    perform public.admin_link_imported_player(p3, u[3]);
    raise exception 'FAIL: linked a claimed player twice';
  exception when raise_exception then null;
  end;
  begin
    perform public.admin_set_team_captain(t2, u[3]);
    raise exception 'FAIL: captain not on the roster';
  exception when raise_exception then null;
  end;
  perform public.admin_set_team_captain(t2, u[1]);
  reset role;
  if not exists (select 1 from public.teams where id = t2 and captain_id = u[1])
     or not exists (select 1 from public.team_members where team_id = t2 and user_id = u[1] and left_at is null)
     or not exists (select 1 from public.audit_log_public where row_id = t2::text and action = 'captain_set' and summary like 'Staff % made % captain of CI Two%') then
    raise exception 'FAIL: set captain';
  end if;
  -- The import's duplicate warning about Echo goes away once they're merged.
  update public.imported_players set note = 'dupe? · Maybe the same person as Echo (similar names)' where id = p4;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- u1 is now on team 2 but, as an Admin, never recused (owner decision, Dec 5, 2026): team 2's
  -- captain change is refused only because u3 isn't on its roster. Merging teamless players
  -- (p4 map 1, p5 map 2) is fine.
  begin
    perform public.admin_link_imported_player(p2, u[3]); -- p2 is on team 1: fine
    perform public.admin_set_team_captain(t2, u[3]);
    raise exception 'FAIL: set a captain who is not on the roster';
  exception when raise_exception then
    if sqlerrm not like 'The captain must be on the roster%' then raise; end if;
  end;
  perform public.admin_merge_imported_players(p4, p5);
  reset role;
  v_checks := v_checks + 3;

  -- 9. Merge: same map refused; different maps moves the stats and the key.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_merge_imported_players(p1, p3);
    raise exception 'FAIL: merged two players who played the same map';
  exception when raise_exception then null;
  end;
  reset role;
  if exists (select 1 from public.imported_players where id = p5) then
    raise exception 'FAIL: merge p4 <- p5 did not happen';
  end if;
  if (select count(*) from public.imported_map_stats where imported_player_id = p4) <> 2
     or (select row_id from public.import_keys where key = 'player:ci5-' || v_tag) <> p4
     or not exists (select 1 from public.audit_log_public where row_id = p4::text and action = 'imported_players_merged') then
    raise exception 'FAIL: merge result';
  end if;
  if (select note from public.imported_players where id = p4) <> 'dupe? · Merged with Echo' then
    raise exception 'FAIL: merge note should drop the warning about Echo: %', (select note from public.imported_players where id = p4);
  end if;
  v_checks := v_checks + 3;

  -- 10. A teamless imported player linked to someone already on a team: linked, no roster change.
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (u5, 'authenticated', 'authenticated', u5 || '@test.hal',
          jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'echo'), now(), now());
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.admin_link_imported_player(p4, u5) <> 'claimed'
     or exists (select 1 from public.team_members where user_id = u5) then
    raise exception 'FAIL: teamless link';
  end if;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
