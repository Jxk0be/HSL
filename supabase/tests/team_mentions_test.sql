-- Team @mentions in match comments (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); s uuid := gen_random_uuid();
  x uuid; i int := 0; v_checks int := 0;
  v_tag text := 'z' || left(replace(gen_random_uuid()::text, '-', ''), 7);
  v_home_tag text := 'Q' || upper(left(md5(random()::text), 4));
  v_away_tag text := 'Y' || upper(left(md5(random()::text), 4));
  v_season uuid; v_home uuid; v_away uuid; v_m uuid; c1 uuid; c2 uuid; v_j jsonb;
begin
  foreach x in array array[a, b, c, s] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '78' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'tm' || left(x::text, 6)), now(), now());
  end loop;
  perform set_config('hal.internal', 'on', true);
  update public.profiles set activision_id = v_tag || 'a#1111111' where id = a;
  update public.profiles set activision_id = v_tag || 'b#2222222' where id = b;
  update public.profiles set activision_id = v_tag || 'c#3333333' where id = c;
  -- A player whose short name is the away team's tag.
  update public.profiles set activision_id = lower(v_away_tag) || '#4444444' where id = s;
  perform set_config('hal.internal', '', true);

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('Team mentions ' || gen_random_uuid(), 'regular') returning id into v_season;
  end if;
  update public.seasons set roster_lock_at = now() + interval '30 days' where id = v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Tm Home ' || v_home_tag, v_home_tag, a, 'approved') returning id into v_home;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Tm Away ' || v_away_tag, v_away_tag, b, 'approved') returning id into v_away;
  perform set_config('hal.internal', 'on', true);
  insert into public.team_members (team_id, season_id, user_id, role) values (v_home, v_season, c, 'starter');
  perform set_config('hal.internal', '', true);
  insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 1, v_home, v_away, now() + interval '3 days', now() + interval '3 days') returning id into v_m;

  -- 1. "@tag" (any case) tells the whole roster once, and someone named directly hears "you".
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  c1 := public.post_match_comment(v_m, format('gg @%s, especially @%sa', lower(v_home_tag), v_tag));
  select t.mentions into v_j from public.match_comment_thread(v_m) t where t.id = c1;
  reset role;
  if (select count(*) from public.notifications where ref_key = 'comment:' || c1 || ':mention') <> 2
     or not exists (select 1 from public.notifications where user_id = c and ref_key = 'comment:' || c1 || ':mention'
                     and title = v_tag || 'b mentioned ' || v_home_tag || ' in a comment')
     or not exists (select 1 from public.notifications where user_id = a and title = v_tag || 'b mentioned you in a comment')
     or not v_j @> jsonb_build_array(jsonb_build_object('id', v_home, 'handle', lower(v_home_tag), 'kind', 'team'))
     or not v_j @> jsonb_build_array(jsonb_build_object('id', a, 'kind', 'player')) then
    raise exception 'FAIL: team mention notices (%)', v_j;
  end if;
  v_checks := v_checks + 1;

  -- 2. Your own team: the author isn't told; the tag beats the player named like it.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  c2 := public.post_match_comment(v_m, format('we got this @%s', v_away_tag));
  reset role;
  if exists (select 1 from public.notifications where ref_key = 'comment:' || c2 || ':mention')
     or exists (select 1 from public.match_comment_mentions where comment_id = c2)
     or not exists (select 1 from public.match_comment_team_mentions where comment_id = c2 and team_id = v_away) then
    raise exception 'FAIL: own team / tag over player';
  end if;
  v_checks := v_checks + 1;

  -- 3. Deleting takes team mentions and their notices away.
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.delete_match_comment(c1);
  reset role;
  if exists (select 1 from public.notifications where ref_key like 'comment:' || c1 || ':%')
     or exists (select 1 from public.match_comment_team_mentions where comment_id = c1) then
    raise exception 'FAIL: delete cleanup';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
