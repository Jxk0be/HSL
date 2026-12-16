-- Notifications and @mentions (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Mention parsing (full ID, unique short name, ambiguous names, yourself, the cap), reply and
-- mention notices without doubles, edits, deletes, own-rows-only reads, mark read, the thread's
-- mentions, and the job's match reminders (roster + approved emergency sub, 24h then 1h, no repeats).
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid(); sub uuid := gen_random_uuid();
  x uuid; i int := 0; v_checks int := 0; v_tag text := 'z' || left(replace(gen_random_uuid()::text, '-', ''), 7);
  v_season uuid; v_home uuid; v_away uuid; v_m uuid; v_soon uuid;
  c1 uuid; r1 uuid; v_n int; v_j jsonb;
begin
  foreach x in array array[a, b, c, t1, t2, sub] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '77' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'nt' || left(x::text, 6)), now(), now());
  end loop;
  perform set_config('hal.internal', 'on', true);
  update public.profiles set activision_id = v_tag || 'a#1111111' where id = a;
  update public.profiles set activision_id = v_tag || 'b#2222222' where id = b;
  update public.profiles set activision_id = v_tag || 'c#3333333' where id = c;
  update public.profiles set activision_id = v_tag || 'twin#4444444' where id = t1;
  update public.profiles set activision_id = v_tag || 'twin#5555555' where id = t2;
  update public.profiles set activision_id = v_tag || 's#6666666' where id = sub;
  update public.profiles set cod_rank = 'gold', platform = 'xbox', is_free_agent = true where id = sub;
  perform set_config('hal.internal', '', true);

  -- 1. Mention parsing.
  select count(*) into v_n from public.comment_mentions(
    format('hey @%sB, @%sTWIN and @%stwin#5555555. Also @%sa and @nobody_here.', v_tag, v_tag, v_tag, v_tag), a);
  if v_n <> 2
     or not exists (select 1 from public.comment_mentions(format('@%sb!', v_tag), a) m where m.user_id = b and m.handle = v_tag || 'b')
     or not exists (select 1 from public.comment_mentions(format('@%stwin#5555555', v_tag), a) m where m.user_id = t2)
     or exists (select 1 from public.comment_mentions(format('@%stwin', v_tag), a))
     or exists (select 1 from public.comment_mentions(format('@%sa', v_tag), a)) then
    raise exception 'FAIL: mention parsing (% found)', v_n;
  end if;
  v_checks := v_checks + 1;

  -- Setup: two teams (a and c captain them; sub is an approved emergency sub), a match in 3 hours.
  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Notices ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Ntc Home ' || left(gen_random_uuid()::text, 4), 'NTH', a, 'approved') returning id into v_home;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Ntc Away ' || left(gen_random_uuid()::text, 4), 'NTA', c, 'approved') returning id into v_away;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_home, v_away, now() + interval '3 hours', now() + interval '3 hours') returning id into v_m;

  -- 2. A reply tells the parent's author; mentions tell the others; nobody gets both.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  c1 := public.post_match_comment(v_m, 'Who wins this?');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r1 := public.post_match_comment(v_m, format('@%sa you lose, ask @%sc', v_tag, v_tag), c1);
  reset role;
  if (select count(*) from public.notifications where user_id = a and ref_key like 'comment:' || r1 || ':%') <> 1
     or not exists (select 1 from public.notifications where user_id = a and kind = 'comment_reply'
                     and link = '/matches/' || v_m || '#comment-' || r1 and title = v_tag || 'b replied to your comment')
     or not exists (select 1 from public.notifications where user_id = c and kind = 'comment_mention' and ref_key = 'comment:' || r1 || ':mention')
     or exists (select 1 from public.notifications where user_id = b) then
    raise exception 'FAIL: reply and mention notices';
  end if;
  v_checks := v_checks + 1;

  -- 3. An edit tells newly mentioned people once; the thread lists the mentions.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.edit_match_comment(r1, format('@%sa you lose, ask @%sc or @%stwin#4444444', v_tag, v_tag, v_tag));
  perform public.edit_match_comment(r1, format('@%sa you lose, ask @%sc or @%stwin#4444444!', v_tag, v_tag, v_tag));
  select t.mentions into v_j from public.match_comment_thread(v_m) t where t.id = r1;
  reset role;
  if (select count(*) from public.notifications where user_id = t1 and kind = 'comment_mention') <> 1
     or (select count(*) from public.notifications where user_id = c) <> 1
     or jsonb_array_length(v_j) <> 3
     or not v_j @> jsonb_build_array(jsonb_build_object('id', t1, 'handle', v_tag || 'twin#4444444')) then
    raise exception 'FAIL: edit mentions (%)', v_j;
  end if;
  v_checks := v_checks + 1;

  -- 4. Own rows only; no writes; mark read touches only your own.
  perform set_config('request.jwt.claims', json_build_object('sub', c, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if exists (select 1 from public.notifications where user_id <> c) or (select count(*) from public.notifications) <> 1 then
    raise exception 'FAIL: read someone else''s notices';
  end if;
  begin
    insert into public.notifications (user_id, kind, ref_key, title) values (c, 'champion', 'fake', 'Fake');
    raise exception 'FAIL: inserted a notice';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  if public.mark_notifications_read(null) <> 1 then
    raise exception 'FAIL: mark read';
  end if;
  reset role;
  if exists (select 1 from public.notifications where user_id = a and read_at is not null)
     or not exists (select 1 from public.notifications where user_id = c and read_at is not null) then
    raise exception 'FAIL: mark read scope';
  end if;
  v_checks := v_checks + 1;

  -- 5. Deleting the reply takes its notices and mentions away.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.delete_match_comment(r1);
  reset role;
  if exists (select 1 from public.notifications where ref_key like 'comment:' || r1 || ':%')
     or exists (select 1 from public.match_comment_mentions where comment_id = r1) then
    raise exception 'FAIL: delete cleanup';
  end if;
  v_checks := v_checks + 1;

  -- 6. Match reminders: rosters and the approved emergency sub, once; within the hour, again.
  perform set_config('request.jwt.claims', '', true);
  -- Rosters may be locked in the live season (no new emergency subs): move the lock out for this
  -- rolled-back test.
  update public.seasons set roster_lock_at = now() + interval '30 days' where id = v_season;
  perform set_config('hal.internal', 'on', true);
  insert into public.roster_requests (team_id, user_id, type, match_id, status, player_confirmed_at, requested_by)
  values (v_away, sub, 'emergency_sub', v_m, 'approved', now(), c);
  perform set_config('hal.internal', '', true);
  perform public.notifications_tick();
  perform public.notifications_tick();
  if (select count(*) from public.notifications where kind = 'match_reminder' and link = '/matches/' || v_m) <> 3
     or not exists (select 1 from public.notifications where user_id = sub and kind = 'match_reminder'
                     and title = 'Match coming up: NTH vs NTA' and ref_key like 'match:' || v_m || ':24h:%') then
    raise exception 'FAIL: 24h reminders';
  end if;
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, v_home, v_away, now() + interval '30 minutes', now() + interval '30 minutes') returning id into v_soon;
  perform public.notifications_tick();
  if (select count(*) from public.notifications where kind = 'match_reminder' and ref_key like 'match:' || v_soon || ':1h:%') <> 2
     or exists (select 1 from public.notifications where ref_key like 'match:' || v_soon || ':24h:%') then
    raise exception 'FAIL: 1h reminders';
  end if;
  v_checks := v_checks + 1;

  -- 7. Playoffs: when the running season has a bracket, seed 1's roster is told.
  if exists (select 1 from public.playoff_brackets pb where pb.season_id = v_season)
     and exists (select 1 from public.playoff_brackets pb cross join lateral public.notice_team_members(pb.seeds[1]) where pb.season_id = v_season) then
    if not exists (select 1 from public.notifications n
                     join public.playoff_brackets pb on pb.season_id = v_season
                    where n.kind = 'playoff_seeded' and n.ref_key = 'playoffs:' || v_season || ':seeded'
                      and n.user_id in (select public.notice_team_members(pb.seeds[1]))
                      and n.body like '% is seed 1. Quarterfinal vs %') then
      raise exception 'FAIL: playoff seeded';
    end if;
    -- It shows the team's own quarterfinal time (teams can move it), not just the playoff night.
    if exists (select 1 from public.notifications n
                 join public.playoff_brackets pb on pb.season_id = v_season
                 cross join lateral public.notice_quarterfinal(v_season, pb.seeds[1]) qf
                where n.ref_key = 'playoffs:' || v_season || ':seeded'
                  and n.user_id in (select public.notice_team_members(pb.seeds[1]))
                  and (n.event_at is distinct from qf.at or n.link <> '/matches/' || qf.id)) then
      raise exception 'FAIL: playoff seeded time';
    end if;
    v_checks := v_checks + 1;
  end if;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
