-- Player Integrity (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Role label and gates, flag scoring shape, Player is valid, Restrict (off the team, captaincy
-- passes on, invites canceled, blocked from joining/invites/posts/lists), recusal, Admin lift with
-- a division placement, audit lines.
do $test$
declare
  dir uuid := gen_random_uuid(); st uuid := gen_random_uuid(); own uuid := gen_random_uuid();
  cap uuid := gen_random_uuid(); co uuid := gen_random_uuid(); p3 uuid := gen_random_uuid();
  cap2 uuid := gen_random_uuid(); mate uuid := gen_random_uuid();
  v_season uuid; v_team uuid; v_team2 uuid; v_div uuid; v_rev uuid; v_rev2 uuid; v_rev3 uuid; v_res uuid;
  v_q jsonb; v_checks int := 0; x uuid; i int := 0; v_line text;
begin
  foreach x in array array[dir, st, own, cap, co, p3, cap2, mate] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '74' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'pi' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'pi' || left(id::text, 6) || '#1234567', platform = 'xbox'
   where id in (dir, st, own, cap, co, p3, cap2, mate);
  insert into public.staff_roles (user_id, role) values (dir, 'integrity'), (st, 'admin'), (own, 'owner');

  -- 1. Labels.
  if public.role_label('integrity') <> 'Integrity Director' then raise exception 'FAIL: label'; end if;
  v_checks := v_checks + 1;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('PI ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set status = 'regular', roster_lock_at = null where id = v_season;
  select id into v_div from public.divisions where season_id = v_season order by tier limit 1;

  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PI A ' || left(gen_random_uuid()::text, 4), 'PIA', cap, 'approved') returning id into v_team;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'PI B ' || left(gen_random_uuid()::text, 4), 'PIB', cap2, 'approved') returning id into v_team2;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id) values (v_team, co), (v_team, p3);
  insert into public.team_members (team_id, user_id) values (v_team2, mate), (v_team2, dir);
  update public.teams set co_captain_id = co where id = v_team;
  perform set_config('hal.internal', '', true);

  -- 2. Scoring runs on the running season; with no lower division nobody gets a low flag.
  if (select count(*) from public.integrity_candidates(v_season) c where c.flagged = 'low' and not c.has_lower) > 0
     or (select count(*) from public.integrity_candidates(v_season) c where c.flagged = 'high' and c.score < 90) > 0
     or (select count(*) from public.integrity_candidates(v_season) c where c.maps < public.integrity_min_maps()) > 0 then
    raise exception 'FAIL: candidate rules';
  end if;
  perform public.integrity_refresh();
  v_checks := v_checks + 1;

  -- Flags for the captain (cap), p3 and the director's teammate (mate), as integrity_refresh would add them.
  delete from public.integrity_reviews where season_id = v_season and user_id in (cap, p3, mate);
  insert into public.integrity_reviews (season_id, user_id, team_id, division_id, direction, maps, kills, deaths, map_wins, kd_pct, win_pct_pct, score, pool_size)
  values (v_season, cap, v_team, null, 'high', 12, 300, 150, 10, 99, 95, 97.6, 40) returning id into v_rev;
  insert into public.integrity_reviews (season_id, user_id, team_id, division_id, direction, maps, kills, deaths, map_wins, kd_pct, win_pct_pct, score, pool_size)
  values (v_season, p3, v_team, null, 'high', 12, 280, 160, 9, 97, 90, 94.6, 40) returning id into v_rev2;
  insert into public.integrity_reviews (season_id, user_id, team_id, division_id, direction, maps, kills, deaths, map_wins, kd_pct, win_pct_pct, score, pool_size)
  values (v_season, mate, v_team2, null, 'high', 12, 280, 160, 9, 97, 90, 94.6, 40) returning id into v_rev3;

  -- 3. Staff and players can't open the tab or act; the Director can.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.integrity_queue();
    raise exception 'FAIL: Staff read the integrity queue';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.integrity_restrict(v_rev, 'x');
    raise exception 'FAIL: Staff restricted';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', dir, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_q := public.integrity_queue();
  reset role;
  if (select count(*) from jsonb_array_elements(v_q -> 'open') e where (e ->> 'id')::uuid in (v_rev, v_rev2, v_rev3)) <> 3
     or (select e -> 'player' ->> 'discord_id' from jsonb_array_elements(v_q -> 'open') e where (e ->> 'id')::uuid = v_rev) is null
     or (select (e -> 'player' ->> 'recused')::boolean from jsonb_array_elements(v_q -> 'open') e where (e ->> 'id')::uuid = v_rev3) is not true then
    raise exception 'FAIL: queue for the Director: %', v_q;
  end if;
  v_checks := v_checks + 2;

  -- 4. Recusal: the Director can't review a teammate.
  set local role authenticated;
  begin
    perform public.integrity_mark_valid(v_rev3, null);
    raise exception 'FAIL: recused review';
  exception when insufficient_privilege then null;
  end;
  -- 5. Player is valid: nothing else changes, and it can't be reviewed twice.
  perform public.integrity_mark_valid(v_rev2, 'Showed a Crimson peak on screen share');
  begin
    perform public.integrity_restrict(v_rev2, 'again');
    raise exception 'FAIL: reviewed twice';
  exception when raise_exception then
    if sqlerrm not like 'This player has already been reviewed%' then raise; end if;
  end;
  -- 6. Restrict needs a reason.
  begin
    perform public.integrity_restrict(v_rev, '  ');
    raise exception 'FAIL: restrict without a reason';
  exception when raise_exception then null;
  end;
  reset role;
  if (select status from public.integrity_reviews where id = v_rev2) <> 'valid'
     or not exists (select 1 from public.team_members where team_id = v_team and user_id = p3 and left_at is null) then
    raise exception 'FAIL: valid';
  end if;
  v_checks := v_checks + 3;

  -- 7. Restrict the captain: off the team, co-captain takes over, invite canceled, post down.
  perform set_config('hal.internal', 'on', true);
  insert into public.team_invites (team_id, user_id, invited_by) values (v_team2, cap, cap2);
  perform set_config('hal.internal', '', true);
  set local role authenticated;
  perform public.integrity_restrict(v_rev, 'Admitted an Iridescent peak last season');
  reset role;
  if exists (select 1 from public.team_members where team_id = v_team and user_id = cap and left_at is null)
     or (select captain_id from public.teams where id = v_team) <> co
     or (select co_captain_id from public.teams where id = v_team) is not null
     or exists (select 1 from public.team_invites where user_id = cap and status = 'pending')
     or not public.integrity_restricted(cap)
     or (select status from public.integrity_reviews where id = v_rev) <> 'restricted' then
    raise exception 'FAIL: restrict effects';
  end if;
  select id into v_res from public.integrity_restrictions where user_id = cap and lifted_at is null;
  v_checks := v_checks + 1;

  -- 8. Restricted: can't join (even added by Staff), be invited, post or show up in lists.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_add_player(v_team2, cap);
    raise exception 'FAIL: restricted player added';
  exception when raise_exception then
    if sqlerrm not like 'This player is restricted%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', cap2, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.invite_player(v_team2, cap);
    raise exception 'FAIL: restricted player invited';
  exception when raise_exception then
    if sqlerrm not like 'This player is restricted%' then raise; end if;
  end;
  if exists (select 1 from public.invitable_players('pi' || left(cap::text, 6), 20) where id = cap) then
    raise exception 'FAIL: restricted player invitable';
  end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.free_agent_posts (user_id, preferred_role, availability) values (cap, 'AR', 'Evenings');
    raise exception 'FAIL: restricted player posted';
  exception when raise_exception then
    if sqlerrm not like 'This account is restricted%' then raise; end if;
  end;
  reset role;
  if public.can_emergency_sub(cap)
     or exists (select 1 from public.free_agent_board('pi' || left(cap::text, 6)) where id = cap) then
    raise exception 'FAIL: restricted player listed';
  end if;
  v_checks := v_checks + 4;

  -- 9. Only Admins lift; the Director can't. A placement must be a division of that season.
  perform set_config('request.jwt.claims', json_build_object('sub', dir, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_lift_integrity_restriction(v_res, null, null);
    raise exception 'FAIL: Director lifted';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_lift_integrity_restriction(v_res, gen_random_uuid(), null);
    raise exception 'FAIL: foreign division';
  exception when raise_exception then null;
  end;
  perform public.admin_lift_integrity_restriction(v_res, v_div, 'Placed after review');
  reset role;
  if public.integrity_restricted(cap) then raise exception 'FAIL: still restricted'; end if;
  v_checks := v_checks + 2;

  -- 10. Placement: with a division, a team in another division (here: none set) is refused; without one, joins are free.
  if v_div is not null then
    if public.integrity_join_block(cap, v_team2) is null then raise exception 'FAIL: placement not enforced'; end if;
    update public.integrity_restrictions set placed_division_id = null where id = v_res;
  end if;
  if public.integrity_join_block(cap, v_team2) is not null then raise exception 'FAIL: lifted player blocked'; end if;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, user_id) values (v_team2, cap);
  perform set_config('hal.internal', '', true);
  v_checks := v_checks + 1;

  -- 11. History: every reviewed flag, Director and Admins only (Staff refused).
  perform set_config('request.jwt.claims', json_build_object('sub', dir, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_q := public.integrity_history();
  reset role;
  if (select count(*) from jsonb_array_elements(v_q) e where (e ->> 'id')::uuid in (v_rev, v_rev2)) <> 2
     or (select e ->> 'review_note' from jsonb_array_elements(v_q) e where (e ->> 'id')::uuid = v_rev2) <> 'Showed a Crimson peak on screen share'
     or (select e ->> 'lifted_at' from jsonb_array_elements(v_q) e where (e ->> 'id')::uuid = v_rev) is null then
    raise exception 'FAIL: history %', v_q;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.integrity_history();
    raise exception 'FAIL: Staff read the history';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 2;

  -- 12. The per-season switch: off = nothing flagged or posted, and the tab reports it.
  update public.seasons set integrity_enabled = false where id = v_season;
  insert into public.integrity_reviews (season_id, user_id, team_id, direction, maps, kills, deaths, map_wins, kd_pct, win_pct_pct, score, pool_size)
  values (v_season, mate, v_team2, 'high', 12, 280, 160, 9, 97, 90, 94.6, 40)
  on conflict (season_id, user_id) do update set status = 'open', discord_message_id = null, discord_claimed_at = null;
  if public.integrity_refresh() <> 0
     or exists (select 1 from public.integrity_feed_claim(25) c where c.player ->> 'user_id' = mate::text) then
    raise exception 'FAIL: disabled season still flags or posts';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', dir, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_q := public.integrity_status();
  reset role;
  if (v_q ->> 'enabled')::boolean then raise exception 'FAIL: status %', v_q; end if;
  v_checks := v_checks + 2;

  -- 13. Audit lines.
  select public.audit_summary(a.actor_role, 'tester', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.action = 'integrity_restricted' and a.new_data ->> 'user_id' = cap::text order by a.id desc limit 1;
  if v_line not like 'Integrity Director tester restricted pi%from%took them off PI A%' then raise exception 'FAIL: restrict line: %', v_line; end if;
  select public.audit_summary(a.actor_role, 'tester', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.action = 'integrity_cleared' and a.new_data ->> 'user_id' = p3::text order by a.id desc limit 1;
  if v_line not like 'Integrity Director tester reviewed pi%: no action' then raise exception 'FAIL: cleared line: %', v_line; end if;
  select public.audit_summary(a.actor_role, 'tester', a.action, a.table_name, a.row_id, a.old_data, a.new_data) into v_line
    from public.audit_log a where a.action = 'integrity_lifted' and a.new_data ->> 'user_id' = cap::text order by a.id desc limit 1;
  if v_line not like 'Admin tester lifted the integrity restriction on pi%' then raise exception 'FAIL: lift line: %', v_line; end if;
  v_checks := v_checks + 3;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
