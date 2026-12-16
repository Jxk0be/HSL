-- Match comments (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- The word filter, sign-in and ban checks, the 3-comment limit, no replies to yourself, length,
-- rate limits, edit/delete by the author only, "[deleted]" placeholders, Staff removal with
-- recusal, restore, audit lines, privacy of Discord names and the realtime ping table.
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  st uuid := gen_random_uuid(); rec uuid := gen_random_uuid(); ban uuid := gen_random_uuid();
  x uuid; i int := 0; v_checks int := 0;
  v_season uuid; v_home uuid; v_away uuid; v_m uuid;
  c1 uuid; c2 uuid; c3 uuid; c4 uuid; c5 uuid; r1 uuid; r2 uuid; v_id uuid;
  v_err text; v_n int; v_line text;
begin
  -- 1. The filter: slurs in disguise are caught, swearing and innocent words are not.
  if not (public.comment_blocked('N i g g e r') and public.comment_blocked('n1gg3r lol') and public.comment_blocked('you f.a.g')
          and public.comment_blocked('$pic!') and public.comment_blocked('ＦＡＧ') and public.comment_blocked('nіgger')
          and public.comment_blocked('niiiiggggaaa') and public.comment_blocked('𝗳𝗮𝗴𝗴𝗼𝘁') and public.comment_blocked('fags')) then
    raise exception 'FAIL: filter missed a slur';
  end if;
  if public.comment_blocked('what the fuck, that was shit') or public.comment_blocked('spicy food in Niger and Nigeria')
     or public.comment_blocked('capture the flag') or public.comment_blocked('Pakistan') or public.comment_blocked('GG ez 6-2')
     or public.comment_blocked('raccoon city') then
    raise exception 'FAIL: filter blocked normal text';
  end if;
  v_checks := v_checks + 1;

  -- Setup (as the database, no signed-in user).
  foreach x in array array[a, b, c, st, rec, ban] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '76' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'mc' || left(x::text, 6)), now(), now());
  end loop;
  perform set_config('hal.internal', 'on', true);
  update public.profiles set activision_id = 'mc' || left(id::text, 6) || '#1234567' where id in (a, b, c, st, rec, ban);
  update public.profiles set banned_until = now() + interval '7 days' where id = ban;
  perform set_config('hal.internal', '', true);
  insert into public.staff_roles (user_id, role) values (st, 'admin'), (rec, 'admin');
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Comments ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Cmt Home ' || left(gen_random_uuid()::text, 4), 'CMH', rec, 'approved') returning id into v_home;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Cmt Away ' || left(gen_random_uuid()::text, 4), 'CMA', c, 'approved') returning id into v_away;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_home, v_away, now() + interval '1 day', now() + interval '1 day') returning id into v_m;

  -- 2. Signed out and banned players can't post.
  set local role anon;
  begin
    perform public.post_match_comment(v_m, 'hello');
    raise exception 'FAIL: anon posted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ban, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.post_match_comment(v_m, 'hello');
    raise exception 'FAIL: banned player posted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%banned%' then raise exception 'FAIL: ban message: %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 3. Three top-level comments, no fourth; length and slur checks; swearing is fine.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  c1 := public.post_match_comment(v_m, '  First! This is going to be a fucking bloodbath  ');
  c2 := public.post_match_comment(v_m, 'Second take');
  c3 := public.post_match_comment(v_m, 'Third take');
  begin
    perform public.post_match_comment(v_m, 'Fourth take');
    raise exception 'FAIL: a fourth top-level comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%up to 3%' then raise exception 'FAIL: limit message: %', sqlerrm; end if;
  end;
  begin
    perform public.post_match_comment(v_m, 'these guys are f a g s', c1);
    raise exception 'FAIL: slur posted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%hate speech%' then raise exception 'FAIL: slur message: %', sqlerrm; end if;
  end;
  begin
    perform public.post_match_comment(v_m, repeat('a', 1001));
    raise exception 'FAIL: 1001 characters posted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.post_match_comment(v_m, '   ');
    raise exception 'FAIL: empty comment posted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  if (select body from public.match_comments where id = c1) <> 'First! This is going to be a fucking bloodbath' then
    raise exception 'FAIL: body not trimmed';
  end if;
  v_checks := v_checks + 1;

  -- 4. No replies to yourself; replies to others nest, both ways.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.post_match_comment(v_m, 'replying to me', c1);
    raise exception 'FAIL: replied to own comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%your own comment%' then raise exception 'FAIL: own reply message: %', sqlerrm; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r1 := public.post_match_comment(v_m, 'No chance', c1);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r2 := public.post_match_comment(v_m, 'Watch and see', r1);
  reset role;
  if (select parent_id from public.match_comments where id = r2) <> r1 then
    raise exception 'FAIL: nested reply';
  end if;
  v_checks := v_checks + 1;

  -- 5. Edits: the author only, same checks, marked edited.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.edit_match_comment(c2, 'hijacked');
    raise exception 'FAIL: edited someone else''s comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.delete_match_comment(c2);
    raise exception 'FAIL: deleted someone else''s comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.edit_match_comment(c2, 'Second take, edited');
  begin
    perform public.edit_match_comment(c2, 'n1gg@');
    raise exception 'FAIL: slur edit';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  if (select body || ':' || (edited_at is not null)::text from public.match_comments where id = c2) <> 'Second take, edited:true' then
    raise exception 'FAIL: edit saved';
  end if;
  v_checks := v_checks + 1;

  -- 6. Deletes: with a reply it stays as [deleted]; without, it disappears; either frees a spot.
  -- (A's earlier comments are moved back in time so the 5-a-minute limit doesn't get in the way.)
  update public.match_comments set created_at = created_at - interval '5 minutes' where author_id = a;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.delete_match_comment(c1);
  perform public.delete_match_comment(c2);
  c4 := public.post_match_comment(v_m, 'Fresh take');
  c5 := public.post_match_comment(v_m, 'Another fresh take');
  reset role;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  if not exists (select 1 from public.match_comment_thread(v_m) t where t.id = c1 and t.deleted and t.body is null and t.author_id is null)
     or exists (select 1 from public.match_comment_thread(v_m) t where t.id = c2)
     or not exists (select 1 from public.match_comment_thread(v_m) t where t.id = r2 and t.body = 'Watch and see')
     or exists (select 1 from public.match_comment_thread(v_m) t where t.author_discord_username is not null) then
    raise exception 'FAIL: thread for anon';
  end if;
  reset role;
  if (select body from public.match_comments where id = c1) <> '' then
    raise exception 'FAIL: deleted text kept';
  end if;
  v_checks := v_checks + 1;

  -- 7. Staff removal: recused Staff can't; neutral Staff can, with a public reason; it still counts.
  perform set_config('request.jwt.claims', json_build_object('sub', rec, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_match_comment(c3, 'Abusive');
    raise exception 'FAIL: recused Staff removed a comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like 'Recused%' then raise exception 'FAIL: recusal message: %', sqlerrm; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_remove_match_comment(c3, 'Abusive');
    raise exception 'FAIL: a player removed a comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_remove_match_comment(c3, 'Targeted abuse');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not exists (select 1 from public.match_comment_thread(v_m) t
                  where t.id = c3 and t.removed_by_staff and t.mine and t.removed_reason = 'Targeted abuse' and t.body is null) then
    raise exception 'FAIL: author sees their removed comment';
  end if;
  begin
    perform public.post_match_comment(v_m, 'Trying again');
    raise exception 'FAIL: a removed comment freed a spot';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  if exists (select 1 from public.match_comment_thread(v_m) t where t.id = c3) then
    raise exception 'FAIL: removed comment without replies shown to others';
  end if;
  reset role;
  select public.audit_summary(l.actor_role, 'tester', l.action, l.table_name, l.row_id, l.old_data, l.new_data) into v_line
    from public.audit_log l where l.action = 'comment_removed' and l.row_id = c3::text;
  if v_line is null or v_line not like 'Staff tester removed a comment by mc%' or v_line not like '%(Targeted abuse)' then
    raise exception 'FAIL: audit line %', v_line;
  end if;
  v_checks := v_checks + 1;

  -- 8. Restore (Staff only, removed comments only), audited.
  perform set_config('request.jwt.claims', json_build_object('sub', st, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_restore_match_comment(c4);
    raise exception 'FAIL: restored a live comment';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  perform public.admin_restore_match_comment(c3);
  reset role;
  if (select deleted_at is not null from public.match_comments where id = c3)
     or not exists (select 1 from public.audit_log where action = 'comment_restored' and row_id = c3::text) then
    raise exception 'FAIL: restore';
  end if;
  v_checks := v_checks + 1;

  -- 9. Rate limits: the same text twice, and 5 a minute.
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.post_match_comment(v_m, 'reply one', c3);
  begin
    perform public.post_match_comment(v_m, 'reply one', c4);
    raise exception 'FAIL: duplicate posted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  perform public.post_match_comment(v_m, 'reply two', c4);
  perform public.post_match_comment(v_m, 'reply three', c5);
  perform public.post_match_comment(v_m, 'reply four', r2);
  perform public.post_match_comment(v_m, 'reply five', c3);
  begin
    perform public.post_match_comment(v_m, 'reply six', c3);
    raise exception 'FAIL: sixth comment in a minute';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%too fast%' then raise exception 'FAIL: rate message: %', sqlerrm; end if;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- 10. Signed-in readers get Discord names; tables stay closed; realtime row is touched.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if not exists (select 1 from public.match_comment_thread(v_m) t where t.author_discord_username is not null) then
    raise exception 'FAIL: signed-in names';
  end if;
  begin
    perform 1 from public.match_comments limit 1;
    raise exception 'FAIL: table readable';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    insert into public.match_comments (match_id, author_id, body) values (v_m, b, 'direct');
    raise exception 'FAIL: direct insert';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  if not exists (select 1 from public.match_comment_activity where match_id = v_m) then
    raise exception 'FAIL: activity row';
  end if;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
