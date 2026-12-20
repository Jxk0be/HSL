-- Self-service claims for imported (Season 1) players (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- claimable list (signed in only, no Discord ids), claim / one pending per player / cancel, RLS
-- (own claims only, no direct writes), staff review (players can't; deny needs a reason), approval
-- links like "Link account" (roster spot + stats) and denies other claims on the row, outbox
-- events, audit lines, recusal (Staff on the team) with Admins exempt, overview count.
do $test$
declare
  -- u1 Admin, u2 Staff, u3 / u4 / u5 players
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_tag text := upper(substr(md5(random()::text), 1, 3));
  v_season uuid;
  v_batch uuid;
  v_payload jsonb;
  v_res jsonb;
  v_outbox bigint;
  v_pending int;
  t1 uuid; p1 uuid; p2 uuid; p3 uuid; p4 uuid; m1 uuid; v_note text;
  c3 uuid; c4 uuid; c5 uuid; c4b uuid; c5b uuid;
  v_n int;
  v_checks int := 0;
  x uuid;
  i int := 0;
begin
  foreach x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'ic' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set activision_id = 'ic' || left(id::text, 6) || '#1234567', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[1], 'owner'), (u[2], 'admin');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('CI ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular', roster_lock_at = null where id = v_season;
  insert into public.import_batches (source, checksum) values ('test seed', 'seed-' || gen_random_uuid()) returning id into v_batch;
  insert into public.import_keys (key, kind, row_id, batch_id) values ('season:ic-' || v_tag, 'season', v_season, v_batch);

  v_payload := jsonb_build_object(
    'source', 'test', 'checksum', 'ic-' || gen_random_uuid(),
    'season', jsonb_build_object('key', 'season:ic-' || v_tag),
    'division', jsonb_build_object('key', 'division:ic-' || v_tag, 'name', 'IC ' || v_tag),
    'teams', jsonb_build_array(
      jsonb_build_object('key', 'team:ic1-' || v_tag, 'name', 'IC One ' || v_tag, 'tag', v_tag || '1', 'status', 'approved', 'forfeit_count', 0),
      jsonb_build_object('key', 'team:ic2-' || v_tag, 'name', 'IC Two ' || v_tag, 'tag', v_tag || '2', 'status', 'approved', 'forfeit_count', 0)),
    'players', jsonb_build_array(
      jsonb_build_object('key', 'player:ic1-' || v_tag, 'name', 'Alpha', 'activision_id', 'Alpha#1111111', 'team_key', 'team:ic1-' || v_tag, 'role', 'starter', 'captain', true),
      jsonb_build_object('key', 'player:ic2-' || v_tag, 'name', 'Bravo', 'discord_id', '999999999999999999', 'team_key', 'team:ic1-' || v_tag, 'role', 'sub'),
      jsonb_build_object('key', 'player:ic3-' || v_tag, 'name', 'Charlie', 'team_key', 'team:ic1-' || v_tag, 'role', 'starter'),
      jsonb_build_object('key', 'player:ic4-' || v_tag, 'name', 'Delta', 'team_key', 'team:ic1-' || v_tag, 'role', 'starter')),
    'matches', jsonb_build_array(
      jsonb_build_object('key', 'match:ic1-' || v_tag, 'week', 1, 'home_key', 'team:ic1-' || v_tag, 'away_key', 'team:ic2-' || v_tag,
        'scheduled_at', now() - interval '10 days', 'play_by', now() - interval '8 days', 'confirmed_at', now() - interval '10 days',
        'forfeit', null, 'home_series', 2, 'away_series', 0,
        'maps', jsonb_build_array(
          jsonb_build_object('number', 1, 'mode', 'Hardpoint', 'map', 'Sentry', 'home_score', 250, 'away_score', 200),
          jsonb_build_object('number', 2, 'mode', 'Search & Destroy', 'map', 'Coal', 'home_score', 6, 'away_score', 3)))),
    'stats', jsonb_build_array(
      jsonb_build_object('key', 'stat:ic1-' || v_tag, 'match_key', 'match:ic1-' || v_tag, 'map_number', 1, 'team_key', 'team:ic1-' || v_tag, 'player_key', 'player:ic1-' || v_tag, 'kills', 30, 'deaths', 20)));
  v_res := public.import_apply(v_payload, true);
  if v_res ->> 'status' <> 'applied' then
    raise exception 'FAIL: setup import %', v_res;
  end if;
  select row_id into t1 from public.import_keys where key = 'team:ic1-' || v_tag;
  select row_id into p1 from public.import_keys where key = 'player:ic1-' || v_tag;
  select row_id into p2 from public.import_keys where key = 'player:ic2-' || v_tag;
  select row_id into p3 from public.import_keys where key = 'player:ic3-' || v_tag;
  select row_id into p4 from public.import_keys where key = 'player:ic4-' || v_tag;
  select row_id into m1 from public.import_keys where key = 'match:ic1-' || v_tag;
  select coalesce(max(id), 0) into v_outbox from public.notifications_outbox;
  select count(*) into v_pending from public.imported_player_claims where status = 'pending';

  -- 1. Signed out: no list, no claim.
  set local role anon;
  begin
    perform * from public.claimable_imported_players(null);
    raise exception 'FAIL: anon listed imported players';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.claim_imported_player(p1, null);
    raise exception 'FAIL: anon claimed';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 2. The list: unclaimed rows, search by name/team, never a Discord id.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not exists (select 1 from public.claimable_imported_players('IC One ' || v_tag) where id = p1 and team_tag = v_tag || '1' and is_captain and activision_id = 'Alpha#1111111')
     or (select count(*) from public.claimable_imported_players('IC One ' || v_tag)) <> 4
     or exists (select 1 from public.claimable_imported_players('alpha') where id <> p1 and team_id = t1) then
    raise exception 'FAIL: claimable list';
  end if;
  reset role;
  if pg_get_function_result('public.claimable_imported_players(text)'::regprocedure) ilike '%discord%' then
    raise exception 'FAIL: claimable list exposes Discord';
  end if;
  v_checks := v_checks + 2;

  -- 3. Claim: pending row, outbox event; a second pending claim is refused; no direct writes.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  c3 := public.claim_imported_player(p1, '  I was the captain  ');
  begin
    perform public.claim_imported_player(p2, null);
    raise exception 'FAIL: two pending claims';
  exception when raise_exception then
    if sqlerrm not like 'You already have a claim waiting%' then raise; end if;
  end;
  begin
    insert into public.imported_player_claims (imported_player_id, user_id) values (p3, u[3]);
    raise exception 'FAIL: direct insert';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.imported_player_claims set status = 'approved' where id = c3;
    raise exception 'FAIL: direct update';
  exception when insufficient_privilege then null;
  end;
  reset role;
  if not exists (select 1 from public.imported_player_claims where id = c3 and status = 'pending' and note = 'I was the captain' and user_id = u[3])
     or not exists (select 1 from public.notifications_outbox where id > v_outbox and type = 'imported_claim_opened' and payload ->> 'claim_id' = c3::text) then
    raise exception 'FAIL: claim row / outbox';
  end if;
  v_checks := v_checks + 3;

  -- 4. Others: u4 claims the same row (allowed), u5 claims Bravo. RLS: each sees only their own.
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  c4 := public.claim_imported_player(p1, null);
  if (select count(*) from public.imported_player_claims) <> 1 then
    raise exception 'FAIL: RLS lets a player read other claims';
  end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  set local role authenticated;
  c5 := public.claim_imported_player(p2, null);
  begin
    perform public.cancel_imported_claim(c4);
    raise exception 'FAIL: canceled someone else''s claim';
  exception when raise_exception then
    if sqlerrm <> 'Claim not found' then raise; end if;
  end;
  -- Players can't review.
  begin
    perform public.admin_review_imported_claim(c5, true, null);
    raise exception 'FAIL: player reviewed a claim';
  exception when insufficient_privilege then null;
  end;
  begin
    perform * from public.admin_imported_claims();
    raise exception 'FAIL: player read the claim queue';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 3;

  -- 5. Staff queue: both claims, Discord check, other pending count, overview count.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not exists (select 1 from public.admin_imported_claims() where id = c3 and other_pending = 1 and discord_check = 'none'
                    and imported_activision_id = 'Alpha#1111111' and user_activision_id like 'ic%#1234567' and maps = 1 and not recused)
     or not exists (select 1 from public.admin_imported_claims() where id = c5 and discord_check = 'mismatch')
     or (public.admin_overview() ->> 'pending_imported_claims')::int <> v_pending + 3 then
    raise exception 'FAIL: staff queue';
  end if;
  -- Deny needs a reason.
  begin
    perform public.admin_review_imported_claim(c5, false, '   ');
    raise exception 'FAIL: denied without a reason';
  exception when raise_exception then
    if sqlerrm not like 'Give a reason%' then raise; end if;
  end;

  -- 6. Approve u3's claim on Alpha: linked, rostered, captain, stats move; u4's claim auto-denied.
  v_res := public.admin_review_imported_claim(c3, true, null);
  reset role;
  if v_res ->> 'status' <> 'approved' or v_res ->> 'result' <> 'claimed'
     or not exists (select 1 from public.imported_players where id = p1 and user_id = u[3])
     or not exists (select 1 from public.team_members where team_id = t1 and user_id = u[3] and left_at is null and role = 'starter')
     or not exists (select 1 from public.teams where id = t1 and captain_id = u[3])
     or not exists (select 1 from public.stat_lines() where match_id = m1 and player_key = u[3]::text and kills = 30)
     or not exists (select 1 from public.imported_player_claims where id = c3 and status = 'approved' and reviewed_by = u[2] and reviewed_at is not null)
     or not exists (select 1 from public.imported_player_claims where id = c4 and status = 'denied' and review_note like 'Staff confirmed another account%')
     or (select count(*) from public.notifications_outbox where id > v_outbox and type = 'imported_claim_reviewed'
           and payload ->> 'claim_id' in (c3::text, c4::text)) <> 2
     or not exists (select 1 from public.audit_log_public where row_id = p1::text and action = 'imported_player_linked'
                      and summary like 'Staff % linked imported player Alpha to % (approved their claim)')
     or exists (select 1 from public.audit_log where table_name = 'imported_player_claims' and row_id in (c3::text, c4::text) and action = 'update') then
    raise exception 'FAIL: approve %', v_res;
  end if;
  v_checks := v_checks + 4;

  -- 7. Already reviewed; linked players can't claim again; claimed rows leave the list.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_review_imported_claim(c3, false, 'oops');
    raise exception 'FAIL: reviewed twice';
  exception when raise_exception then
    if sqlerrm not like 'This claim was already reviewed%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.claim_imported_player(p3, null);
    raise exception 'FAIL: linked player claimed again';
  exception when raise_exception then
    if sqlerrm not like 'Your account is already linked%' then raise; end if;
  end;
  if (public.my_imported_claims() -> 'linked' ->> 'name') <> 'Alpha'
     or jsonb_array_length(public.my_imported_claims() -> 'claims') <> 1 then
    raise exception 'FAIL: my_imported_claims %', public.my_imported_claims();
  end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.claim_imported_player(p1, null);
    raise exception 'FAIL: claimed a linked row';
  exception when raise_exception then
    if sqlerrm not like 'That player is already linked%' then raise; end if;
  end;
  if exists (select 1 from public.claimable_imported_players(null) where id = p1) then
    raise exception 'FAIL: linked row still listed';
  end if;
  if (public.my_imported_claims() -> 'claims' -> 0 ->> 'status') <> 'denied' then
    raise exception 'FAIL: u4 sees the auto-denial';
  end if;
  reset role;
  v_checks := v_checks + 3;

  -- 8. Deny u5's claim with a reason; u5 then claims again and cancels.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_res := public.admin_review_imported_claim(c5, false, 'Bravo''s Discord id is someone else''s');
  reset role;
  if v_res ->> 'status' <> 'denied'
     or not exists (select 1 from public.imported_player_claims where id = c5 and status = 'denied' and review_note like 'Bravo%')
     or exists (select 1 from public.imported_players where id = p2 and user_id is not null)
     or not exists (select 1 from public.audit_log_public where row_id = c5::text and action = 'imported_claim_denied'
                      and summary like 'Staff % denied the claim of ic% to imported player Bravo (Bravo%') then
    raise exception 'FAIL: deny';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  set local role authenticated;
  c5b := public.claim_imported_player(p2, 'it is me, really');
  perform public.cancel_imported_claim(c5b);
  begin
    perform public.cancel_imported_claim(c5b);
    raise exception 'FAIL: canceled twice';
  exception when raise_exception then null;
  end;
  reset role;
  if not exists (select 1 from public.imported_player_claims where id = c5b and status = 'cancelled') then
    raise exception 'FAIL: cancel';
  end if;
  v_checks := v_checks + 2;

  -- 9. Recusal: Staff rostered on team 1 can't review a team-1 claim; an Admin can.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_link_imported_player(p3, u[2]); -- u2 (Staff) joins team 1
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  set local role authenticated;
  c4b := public.claim_imported_player(p4, null);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not exists (select 1 from public.admin_imported_claims() where id = c4b and recused) then
    raise exception 'FAIL: queue should flag the recused claim';
  end if;
  begin
    perform public.admin_review_imported_claim(c4b, true, null);
    raise exception 'FAIL: recused Staff reviewed a claim';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_res := public.admin_review_imported_claim(c4b, true, 'Matches the old roster');
  reset role;
  if v_res ->> 'status' <> 'approved'
     or not exists (select 1 from public.team_members where team_id = t1 and user_id = u[4] and left_at is null)
     or not exists (select 1 from public.audit_log_public where row_id = p4::text and action = 'imported_player_linked'
                      and summary like 'Admin % (approved their claim: Matches the old roster)') then
    raise exception 'FAIL: Admin approve %', v_res;
  end if;
  v_checks := v_checks + 2;

  -- Once the season is over a claim links the account (stats) but adds nobody to the old roster.
  perform set_config('request.jwt.claims', '', true);
  perform set_config('hal.season_ending', 'on', true);
  update public.seasons set status = 'complete' where id = (select season_id from public.teams where id = t1);
  insert into public.imported_players (external_key, name, team_id, role, imported_at) values ('test:late', 'Late Claim', t1, 'sub', now()) returning id into p4;
  v_note := public.import_claim_player(p4, u[5]);
  if v_note <> 'claimed'
     or exists (select 1 from public.team_members where team_id = t1 and user_id = u[5] and left_at is null)
     or not exists (select 1 from public.imported_players where id = p4 and user_id = u[5] and note is null) then
    raise exception 'FAIL: a claim after the season should only link the account';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
