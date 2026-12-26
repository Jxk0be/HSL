-- Flyers on recruiting posts (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 5));  -- 1 captain, 2 player on the team (Staff), 3 stranger, 4 Staff, 5 Admin
  x uuid;
  v_season uuid;
  v_team uuid;
  v_post uuid;
  v_a text;
  v_b text;
  v_bad text;
  v_n int;
  v_checks int := 0;
  v_ok boolean;
  r record;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'rf ' || left(x::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'rf' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[2], 'admin'), (u[4], 'admin'), (u[5], 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('RF Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false where id = v_season;
  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id, banner_url)
  values (v_season, 'RF ' || left(gen_random_uuid()::text, 6), 'RFA', u[1], 'https://x.test/banner.webp') returning id into v_team;
  insert into public.team_members (team_id, season_id, user_id, role) values (v_team, v_season, u[2], 'starter');
  perform set_config('hal.internal', '', true);
  v_a := v_team || '/flyer-1.webp';
  v_b := v_team || '/flyer-2.jpg';
  v_bad := gen_random_uuid() || '/flyer-1.webp';
  insert into storage.objects (bucket_id, name) values ('team-logos', v_a), ('team-logos', v_b), ('team-logos', v_bad), ('team-logos', v_team || '/logo-1.webp');

  -- 1. The captain adds one; it's on the board with the banner, and Discord hears about it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_post := public.recruit_save(v_team, 'any', array[]::text[], null, null);
  select * into r from public.recruit_board() b where b.post_id = v_post;
  if r.flyer_path is not null or r.banner_url <> 'https://x.test/banner.webp' then raise exception 'FAIL: a new post: %', r; end if;
  if public.recruit_set_flyer(v_post, v_a) is not null then raise exception 'FAIL: there was no old file'; end if;
  select * into r from public.recruit_board() b where b.post_id = v_post;
  if r.flyer_path <> v_a then raise exception 'FAIL: the flyer is not on the board'; end if;
  reset role;
  select count(*) into v_n from public.notifications_outbox where type = 'recruit_changed' and payload ->> 'post_id' = v_post::text;
  if v_n <> 2 then raise exception 'FAIL: % Discord updates', v_n; end if;
  v_checks := v_checks + 1;

  -- 2. Only this team's uploaded flyers: not another folder, another image, a missing file or a link.
  set local role authenticated;
  foreach v_bad in array array[v_bad, v_team || '/logo-1.webp', v_team || '/flyer-9.webp', 'https://evil.test/' || v_a] loop
    v_ok := false;
    begin perform public.recruit_set_flyer(v_post, v_bad); exception when sqlstate 'P0001' then v_ok := true; end;
    if not v_ok then raise exception 'FAIL: accepted %', v_bad; end if;
  end loop;
  v_checks := v_checks + 1;

  -- 3. Replacing it hands back the old file; editing the post's text keeps the flyer.
  if public.recruit_set_flyer(v_post, v_b) is distinct from v_a then raise exception 'FAIL: the old file is not returned'; end if;
  perform public.recruit_save(v_team, 'any', array['AR'], null, 'New text');
  if (select flyer_path from public.team_recruit_posts where id = v_post) <> v_b then raise exception 'FAIL: editing lost the flyer'; end if;
  v_checks := v_checks + 1;

  -- 4. Strangers can't touch it, and nobody signed out can call it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  foreach v_bad in array array[null, v_a] loop
    v_ok := false;
    begin perform public.recruit_set_flyer(v_post, v_bad); exception when insufficient_privilege then v_ok := true; end;
    if not v_ok then raise exception 'FAIL: a stranger changed the flyer'; end if;
  end loop;
  v_ok := false;
  begin update public.team_recruit_posts set flyer_path = v_a where id = v_post; get diagnostics v_n = row_count; v_ok := v_n = 0; exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a direct write went through'; end if;
  reset role;
  if has_function_privilege('anon', 'public.recruit_set_flyer(uuid, text)', 'execute') then raise exception 'FAIL: anon can call it'; end if;
  v_checks := v_checks + 1;

  -- 5. Staff on the team are recused; Staff can't add one either.
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform public.recruit_set_flyer(v_post); exception when insufficient_privilege then v_ok := sqlerrm like 'Recused%'; end;
  if not v_ok then raise exception 'FAIL: Staff on the team removed the flyer'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform public.recruit_set_flyer(v_post, v_a); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: Staff added a flyer'; end if;
  v_checks := v_checks + 1;

  -- 6. Staff remove it: the post stays, with one readable audit line. A captain's own change writes none.
  if public.recruit_set_flyer(v_post) is distinct from v_b then raise exception 'FAIL: Staff did not get the file to delete'; end if;
  if not exists (select 1 from public.team_recruit_posts where id = v_post and active and flyer_path is null) then raise exception 'FAIL: the post should stay up'; end if;
  perform public.recruit_set_flyer(v_post);
  reset role;
  select count(*) into v_n from public.audit_log where action = 'flyer_removed' and row_id = v_team::text;
  if v_n <> 1 then raise exception 'FAIL: % audit rows', v_n; end if;
  if not exists (select 1 from public.audit_log_public where action = 'flyer_removed' and row_id = v_team::text and summary like 'Staff % removed the recruiting flyer of RF %[RFA]') then
    raise exception 'FAIL: audit line: %', (select summary from public.audit_log_public where action = 'flyer_removed' and row_id = v_team::text);
  end if;
  v_checks := v_checks + 1;

  -- 7. A closed post takes no flyer and keeps its path for the bot to clean up; a deleted one passes it on.
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  perform public.recruit_set_flyer(v_post, v_a);
  perform public.recruit_remove(v_post);
  v_ok := false;
  begin perform public.recruit_set_flyer(v_post, v_b); exception when sqlstate 'P0001' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a closed post took a flyer'; end if;
  reset role;
  if (select flyer_path from public.team_recruit_posts where id = v_post) <> v_a then raise exception 'FAIL: the bot can''t find the file'; end if;
  delete from public.team_recruit_posts where id = v_post;
  if not exists (select 1 from public.notifications_outbox where type = 'recruit_deleted' and payload ->> 'flyer_path' = v_a) then raise exception 'FAIL: the deleted post''s flyer is not queued'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
