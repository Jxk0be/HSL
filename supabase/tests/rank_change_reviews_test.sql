-- Rank changes for Player Integrity (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Rules (drop / big jump / ignored), the trigger only on the player's own saves, the tab gate,
-- recusal, "Rank checks out", "Put the old rank back" (profile + signups snapshot), the bot claim
-- and outcomes, audit lines.
do $test$
declare
  dir uuid := gen_random_uuid(); st uuid := gen_random_uuid(); pl uuid := gen_random_uuid(); mate uuid := gen_random_uuid();
  v_checks int := 0; x uuid; i int := 0; v_q jsonb; v_drop uuid; v_jump uuid; v_mate uuid; v_line text; v_n int;
begin
  -- 1. Pure rules.
  if public.rank_change_kind('crimson_3', 'crimson_1') <> 'drop' or public.rank_change_kind('diamond', 'platinum') <> 'drop'
     or public.rank_change_kind('gold', 'platinum') is not null or public.rank_change_kind('crimson_1', 'crimson_2') is not null
     or public.rank_change_kind('gold', 'diamond') <> 'jump' or public.rank_change_kind('crimson', 'crimson_3') is not null
     or public.rank_change_kind('crimson', 'diamond') <> 'drop' or public.rank_change_kind(null, 'gold') is not null
     or public.rank_change_kind('gold', 'gold') is not null then
    raise exception 'FAIL: rank_change_kind';
  end if;
  v_checks := v_checks + 1;

  foreach x in array array[dir, st, pl, mate] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '75' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'rc' || left(x::text, 6)), now(), now());
  end loop;
  perform set_config('hal.internal', 'on', true);
  update public.profiles set cod_rank = 'crimson_3', activision_id = 'rc' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id in (dir, st, pl, mate);
  perform set_config('hal.internal', '', true);
  insert into public.staff_roles (user_id, role) values (dir, 'integrity'), (st, 'admin');
  if exists (select 1 from public.rank_change_reviews where user_id in (dir, st, pl, mate)) then
    raise exception 'FAIL: internal writes flagged';
  end if;
  v_checks := v_checks + 1;

  -- 2. The player's own saves: a one-step rise is ignored, a drop and a big jump are flagged.
  perform set_config('request.jwt.claims', json_build_object('sub', pl, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set cod_rank = 'iridescent' where id = pl;   -- +1: ignored
  update public.profiles set cod_rank = 'crimson_1' where id = pl;    -- drop
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', mate, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set cod_rank = 'diamond' where id = mate;    -- drop
  reset role;
  select count(*) into v_n from public.rank_change_reviews where user_id = pl;
  select id into v_drop from public.rank_change_reviews where user_id = pl and direction = 'drop';
  select id into v_mate from public.rank_change_reviews where user_id = mate;
  if v_n <> 1 or v_drop is null or v_mate is null
     or (select from_rank::text || '>' || to_rank::text || ':' || steps from public.rank_change_reviews where id = v_drop) <> 'iridescent>crimson_1:-3' then
    raise exception 'FAIL: drops flagged (% rows)', v_n;
  end if;
  v_checks := v_checks + 1;

  -- A big jump (Crimson 1 → Iridescent, 3 steps).
  perform set_config('request.jwt.claims', json_build_object('sub', pl, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set cod_rank = 'iridescent' where id = pl;
  reset role;
  select id into v_jump from public.rank_change_reviews where user_id = pl and direction = 'jump';
  if v_jump is null then raise exception 'FAIL: big jump'; end if;
  v_checks := v_checks + 1;

  -- 3. Staff and players can't read or act; the Director can, and sees the teammate as recused.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.integrity_rank_changes();
    raise exception 'FAIL: Staff read rank changes';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.integrity_rank_ok(v_drop, null);
    raise exception 'FAIL: Staff reviewed';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- Make the Director the teammate's teammate in a running or signups season.
  declare
    v_season uuid; v_team uuid;
  begin
    perform set_config('request.jwt.claims', '', true);
    select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
    if v_season is null then
      insert into public.seasons (name, status) values ('RC ' || gen_random_uuid(), 'signups') returning id into v_season;
    end if;
    insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'RC ' || left(gen_random_uuid()::text, 4), 'RCT', dir, 'approved') returning id into v_team;
    perform set_config('hal.internal', 'on', true);
    insert into public.team_members (team_id, user_id) values (v_team, mate);
    perform set_config('hal.internal', '', true);
  end;

  perform set_config('request.jwt.claims', json_build_object('sub', dir, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_q := public.integrity_rank_changes();
  begin
    perform public.integrity_rank_ok(v_mate, null);
    raise exception 'FAIL: recused review';
  exception when insufficient_privilege then null;
  end;
  reset role;
  if (select count(*) from jsonb_array_elements(v_q -> 'open') e where (e ->> 'id')::uuid in (v_drop, v_jump, v_mate)) <> 3
     or (select (e ->> 'other_changes')::int from jsonb_array_elements(v_q -> 'open') e where (e ->> 'id')::uuid = v_drop) <> 1
     or (select (e -> 'player' ->> 'recused')::boolean from jsonb_array_elements(v_q -> 'open') e where (e ->> 'id')::uuid = v_mate) is not true then
    raise exception 'FAIL: tab data %', v_q;
  end if;
  v_checks := v_checks + 2;

  -- 4. Put the old rank back: refused while the profile shows another rank, needs a reason.
  set local role authenticated;
  begin
    perform public.integrity_rank_revert(v_drop, 'x');
    raise exception 'FAIL: reverted a stale change';
  exception when raise_exception then
    if sqlerrm not like 'They''ve changed their rank again since%' then raise; end if;
  end;
  begin
    perform public.integrity_rank_revert(v_jump, '  ');
    raise exception 'FAIL: revert without a reason';
  exception when raise_exception then null;
  end;
  perform public.integrity_rank_ok(v_drop, 'Showed the Crimson 1 placement on screen share');
  perform public.integrity_rank_revert(v_jump, 'Iridescent last season was a boosted account');
  begin
    perform public.integrity_rank_ok(v_jump, null);
    raise exception 'FAIL: reviewed twice';
  exception when raise_exception then
    if sqlerrm not like 'This rank change has already been reviewed%' then raise; end if;
  end;
  reset role;
  if (select cod_rank from public.profiles where id = pl) <> 'crimson_1'
     or (select status from public.rank_change_reviews where id = v_jump) <> 'reverted'
     or (select status from public.rank_change_reviews where id = v_drop) <> 'ok'
     -- The revert itself isn't flagged as a new change.
     or (select count(*) from public.rank_change_reviews where user_id = pl) <> 2 then
    raise exception 'FAIL: revert effects';
  end if;
  v_checks := v_checks + 3;

  -- 5. Audit lines leave the reason out.
  select public.audit_summary(a.actor_role, 'dir', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.action = 'rank_change_reverted' and a.row_id = v_jump::text;
  if v_line is null or v_line not like 'Integrity Director dir put back the old rank of rc%: Crimson 1 (they had changed it to Iridescent)' or v_line like '%boosted%' then
    raise exception 'FAIL: audit line %', v_line;
  end if;
  select public.audit_summary(a.actor_role, 'dir', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.action = 'rank_change_cleared' and a.row_id = v_drop::text;
  if v_line not like '%checked the rank change of rc%(Iridescent → Crimson 1): no action' then
    raise exception 'FAIL: audit line %', v_line;
  end if;
  v_checks := v_checks + 1;

  -- 6. Bot: claims open posts once; reviewed posted ones come back as outcomes.
  update public.rank_change_reviews set discord_message_id = 'm1', discord_channel_id = 'c1' where id = v_drop;
  if (select count(*) from public.integrity_rank_feed_claim(25) j where (j ->> 'id')::uuid = v_mate) <> 1
     or (select count(*) from public.integrity_rank_feed_claim(25) j where (j ->> 'id')::uuid = v_mate) <> 0
     or not exists (select 1 from public.integrity_rank_feed_outcomes(25) o where o.id = v_drop and o.status = 'ok') then
    raise exception 'FAIL: bot feed';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
