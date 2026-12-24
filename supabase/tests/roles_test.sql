-- HSL roles tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Labels: owner = Admin, admin = Staff, caster = Caster. Admin does everything; Staff everything except
-- seasons, season settings, divisions, user roles and app/Discord settings; Caster only casting.
do $test$
declare
  v_adm uuid := gen_random_uuid();   -- Admin (owner row)
  v_adm2 uuid := gen_random_uuid();  -- a second Admin
  v_stf uuid := gen_random_uuid();   -- Staff (admin row)
  v_cas uuid := gen_random_uuid();   -- Caster
  v_cap_a uuid := gen_random_uuid();
  v_cap_b uuid := gen_random_uuid();
  v_player uuid := gen_random_uuid();
  v_mates uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_season uuid;
  v_div uuid;
  v_a uuid;
  v_b uuid;
  v_m uuid;
  v_n int;
  v_mode uuid;
  v_payload jsonb;
  v_checks int := 0;
  u uuid;
begin
  foreach u in array array[v_adm, v_adm2, v_stf, v_cas, v_cap_a, v_cap_b, v_player] || v_mates loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u, 'authenticated', 'authenticated', u || '@test.hal', jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'r' || left(u::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'r' || left(id::text, 8) || '#1234567'
   where id = any (array[v_adm, v_adm2, v_stf, v_cas, v_cap_a, v_cap_b, v_player] || v_mates);
  update public.profiles set cod_rank = 'iridescent' where id = v_player;
  insert into public.staff_roles (user_id, role) values (v_adm, 'owner'), (v_adm2, 'owner'), (v_stf, 'admin'), (v_cas, 'caster');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Roles ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set team_applications_required = false, status = 'signups' where id = v_season;
  insert into public.divisions (season_id, name) values (v_season, 'Roles div ' || left(gen_random_uuid()::text, 6)) returning id into v_div;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'RA ' || left(gen_random_uuid()::text, 5), 'RA', v_cap_a, 'pending') returning id into v_a;
  insert into public.team_members (team_id, user_id) select v_a, x from unnest(v_mates) x;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'RB ' || left(gen_random_uuid()::text, 5), 'RB', v_cap_b, 'approved') returning id into v_b;

  -- 1. Labels.
  if public.role_label('owner') <> 'Admin' or public.role_label('admin') <> 'Staff'
     or public.role_label('caster') <> 'Caster' or public.role_label('system') <> 'HSL bot' then
    raise exception 'FAIL: role_label mapping';
  end if;
  v_checks := v_checks + 1;

  -- 2. Helper semantics (the bot's gates): Staff is is_admin_for but not an owner; Caster is neither.
  if not public.is_admin_for(v_stf) or public.has_role_for(v_stf, 'owner')
     or not public.is_admin_for(v_adm) or not public.has_role_for(v_adm, 'owner')
     or public.is_admin_for(v_cas) then
    raise exception 'FAIL: is_admin_for / has_role_for semantics';
  end if;
  v_checks := v_checks + 1;

  -- ===== Staff must NOT =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_stf, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- 3. Seasons: no create, edit (incl. settings) or delete.
  begin
    insert into public.seasons (name, status) values ('Staff season', 'draft');
    raise exception 'FAIL: Staff created a season';
  exception when insufficient_privilege then null;
  end;
  update public.seasons set regular_weeks = regular_weeks where id = v_season;
  if found then raise exception 'FAIL: Staff edited season settings'; end if;
  delete from public.seasons where id = v_season;
  if found then raise exception 'FAIL: Staff deleted a season'; end if;
  v_checks := v_checks + 3;

  -- 4. Divisions.
  begin
    insert into public.divisions (season_id, name) values (v_season, 'Staff div');
    raise exception 'FAIL: Staff created a division';
  exception when insufficient_privilege then null;
  end;
  update public.divisions set name = name || 'x' where id = v_div;
  if found then raise exception 'FAIL: Staff renamed a division'; end if;
  delete from public.divisions where id = v_div;
  if found then raise exception 'FAIL: Staff deleted a division'; end if;
  v_checks := v_checks + 1;

  -- 5. User roles.
  begin
    insert into public.staff_roles (user_id, role) values (v_player, 'caster');
    raise exception 'FAIL: Staff granted a role';
  exception when insufficient_privilege then null;
  end;
  delete from public.staff_roles where user_id = v_cas;
  if found then raise exception 'FAIL: Staff revoked a role'; end if;
  begin
    update public.profiles set is_player = false where id = v_player;
    raise exception 'FAIL: Staff made an account staff-only';
  exception when insufficient_privilege then null;
  end;
  v_checks := v_checks + 1;

  -- 6. App settings (Discord channels etc.) and the announcements auto toggle. Reading is fine.
  begin
    insert into public.app_settings (key, value) values ('roles_test_' || left(gen_random_uuid()::text, 6), '{}');
    raise exception 'FAIL: Staff added an app setting';
  exception when insufficient_privilege then null;
  end;
  update public.app_settings set value = value;
  if found then raise exception 'FAIL: Staff changed app settings'; end if;
  perform 1 from public.app_settings;
  update public.announcement_settings set auto = not auto;
  if found then raise exception 'FAIL: Staff toggled automatic announcements'; end if;
  v_checks := v_checks + 1;

  -- ===== Staff MUST =====
  -- 7. Roster approvals (team approval) and content edits.
  perform public.admin_set_team_paid(v_a, true);
  update public.teams set status = 'approved' where id = v_a;
  if not found then raise exception 'FAIL: Staff could not approve a team'; end if;
  v_checks := v_checks + 1;

  -- 8. Schedule, preseason and playoff generation and Health are Admin-only (Dec 8, 2026).
  v_payload := jsonb_build_array(
    jsonb_build_object('week', 1, 'home_team_id', v_a, 'away_team_id', v_b, 'default_at', '2027-01-06T02:00:00Z'));
  begin
    perform public.create_matches(v_season, v_payload);
    raise exception 'FAIL: Staff generated a schedule';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.playoff_generate(v_season, array[]::uuid[], '{}'::jsonb, false);
    raise exception 'FAIL: Staff set up the playoffs';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.preseason_generate(v_season, false);
    raise exception 'FAIL: Staff made the preseason schedule';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.admin_health();
    raise exception 'FAIL: Staff read Health';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_n := public.create_matches(v_season, v_payload);
  if v_n <> 1 then raise exception 'FAIL: Admin could not generate a schedule'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_stf, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_checks := v_checks + 4;
  select id into v_m from public.matches where season_id = v_season and home_team_id = v_a and away_team_id = v_b;
  v_checks := v_checks + 1;

  -- 9. Match edits and forfeits.
  update public.matches set scheduled_at = scheduled_at + interval '1 hour' where id = v_m;
  if not found then raise exception 'FAIL: Staff could not edit a match'; end if;
  perform public.admin_forfeit(v_m, v_b);
  if (select status from public.matches where id = v_m) <> 'forfeit' then raise exception 'FAIL: Staff could not forfeit'; end if;
  v_checks := v_checks + 1;

  -- 10. Bans, rank exceptions, map pool.
  perform public.ban_player(v_player, now() + interval '1 day', 'roles test');
  perform public.set_rank_exception(v_player, true);
  if (select rank_exception_at from public.profiles where id = v_player) is null then
    raise exception 'FAIL: Staff could not approve a rank exception';
  end if;
  insert into public.game_modes (name) values ('Roles mode ' || gen_random_uuid()) returning id into v_mode;
  v_checks := v_checks + 1;
  reset role;

  -- 11. The audit feed labels Staff as "Staff".
  if not exists (select 1 from public.audit_log_public where actor_id = v_stf)
     or exists (select 1 from public.audit_log_public where actor_id = v_stf and summary not like 'Staff %') then
    raise exception 'FAIL: Staff not labeled in the audit feed';
  end if;
  v_checks := v_checks + 1;

  -- ===== Caster =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_cas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- 12. No staff writes.
  begin
    perform public.create_matches(v_season, v_payload, true);
    raise exception 'FAIL: Caster generated a schedule';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  update public.teams set name = name where id = v_a;
  if found then raise exception 'FAIL: Caster edited a team'; end if;
  begin
    perform public.ban_player(v_cap_a, null, 'caster');
    raise exception 'FAIL: Caster banned a player';
  exception when others then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  v_checks := v_checks + 1;
  reset role;

  -- ===== Admin =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- 13. Seasons, divisions, roles, settings, announcements toggle.
  update public.seasons set regular_weeks = regular_weeks where id = v_season;
  if not found then raise exception 'FAIL: Admin could not edit the season'; end if;
  insert into public.divisions (season_id, name) values (v_season, 'Admin div ' || left(gen_random_uuid()::text, 6));
  insert into public.staff_roles (user_id, role) values (v_player, 'caster');
  update public.announcement_settings set auto = not auto where key = 'playoffs';
  if not found then raise exception 'FAIL: Admin could not toggle an announcement'; end if;
  insert into public.app_settings (key, value) values ('roles_test_' || left(gen_random_uuid()::text, 6), '{}');
  v_checks := v_checks + 1;

  -- 13b. Image files: Staff delete map art but not season banners, Casters neither, Admins both.
  -- (allow_delete_query is what the Storage API sets; it deletes as the signed-in user, so RLS decides.)
  reset role;
  insert into storage.objects (bucket_id, name) values
    ('season-media', v_season || '/banner-1.webp'), ('map-media', v_season || '/art-1.webp'), ('map-media', v_season || '/art-2.webp');
  perform set_config('storage.allow_delete_query', 'true', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v_cas, 'role', 'authenticated')::text, true);
  set local role authenticated;
  delete from storage.objects where bucket_id in ('season-media', 'map-media') and name like v_season || '/%-_.webp';
  if found then raise exception 'FAIL: Caster deleted season or map files'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_stf, 'role', 'authenticated')::text, true);
  set local role authenticated;
  delete from storage.objects where bucket_id = 'season-media' and name = v_season || '/banner-1.webp';
  if found then raise exception 'FAIL: Staff deleted a season banner file'; end if;
  delete from storage.objects where bucket_id = 'map-media' and name = v_season || '/art-1.webp';
  if not found then raise exception 'FAIL: Staff could not delete a map art file'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_adm, 'role', 'authenticated')::text, true);
  set local role authenticated;
  delete from storage.objects where bucket_id in ('season-media', 'map-media') and name like v_season || '/%-_.webp';
  get diagnostics v_n = row_count;
  if v_n <> 2 then raise exception 'FAIL: Admin should delete the banner and map art files, deleted %', v_n; end if;
  v_checks := v_checks + 4;

  -- 14. Several Admins: one can remove another, but the last one stays.
  delete from public.staff_roles where user_id = v_adm2 and role = 'owner';
  if not found then raise exception 'FAIL: Admin could not remove a second Admin'; end if;
  reset role;
  if not exists (select 1 from public.audit_log_public where actor_id = v_adm and summary like 'Admin %'
                   and table_name = 'staff_roles' and summary like '%Admin role for%') then
    raise exception 'FAIL: Admin role removal not labeled in the audit feed';
  end if;
  begin
    delete from public.staff_roles where role = 'owner';
    raise exception 'FAIL: removed every Admin';
  exception when sqlstate 'P0001' then
    if sqlerrm not like '%at least one Admin%' then raise; end if;
  end;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
