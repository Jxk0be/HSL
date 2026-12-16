-- Notification DMs (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Which notices are DMed (replies, own mentions, playoff news; not reminders, not team-only
-- mentions, not read ones), the opt-out, grouping, no double claims, release, own-column writes.
do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); x uuid; i int := 0;
  v_checks int := 0; v_n int; v_j jsonb; v_comment uuid := gen_random_uuid(); v_ids uuid[];
begin
  foreach x in array array[a, b, c] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '79' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'dm' || left(x::text, 6)), now(), now());
  end loop;
  -- Older notices from other tests or real use mustn't get in the way: claim only ours.
  update public.notifications set dm_at = coalesce(dm_at, now()) where user_id not in (a, b, c);

  -- a: a reply, a read reply, a reminder and playoff news; b: a team-only mention; c: DMs off.
  insert into public.notifications (user_id, kind, ref_key, title, link, created_at, read_at) values
    (a, 'comment_reply', 'comment:r1:reply', 'x replied to your comment', '/matches/m', now() - interval '5 minutes', null),
    (a, 'comment_reply', 'comment:r2:reply', 'read already', '/matches/m', now() - interval '5 minutes', now()),
    (a, 'match_reminder', 'match:m:24h:1', 'Match coming up', '/matches/m', now() - interval '5 minutes', null),
    (a, 'playoff_seeded', 'playoffs:s:seeded', 'You''re in the playoffs', '/playoffs', now() - interval '4 minutes', null),
    (a, 'comment_reply', 'comment:r3:reply', 'too new', '/matches/m', now(), null),
    (b, 'comment_mention', 'comment:' || v_comment || ':mention', 'x mentioned TAG in a comment', '/matches/m', now() - interval '5 minutes', null),
    (c, 'comment_reply', 'comment:r4:reply', 'x replied to your comment', '/matches/m', now() - interval '5 minutes', null);
  update public.profiles set discord_dms = false where id = c;

  -- 1. One group: a's unread reply and playoff news, oldest first; everything else settled unsent.
  select count(*) over (), t.notices into v_n, v_j from public.notice_dm_claim(25, interval '2 minutes') t limit 1;
  if v_n <> 1 or jsonb_array_length(v_j) <> 2
     or v_j -> 0 ->> 'kind' <> 'comment_reply' or v_j -> 1 ->> 'kind' <> 'playoff_seeded'
     or exists (select 1 from public.notifications where user_id in (a, b, c) and dm_at is null and title <> 'too new') then
    raise exception 'FAIL: claim (% groups, %)', v_n, v_j;
  end if;
  v_checks := v_checks + 1;

  -- 2. Nothing twice; a release puts them back for the next pass.
  if exists (select 1 from public.notice_dm_claim(25, interval '2 minutes')) then
    raise exception 'FAIL: claimed twice';
  end if;
  select array_agg((e ->> 'id')::uuid) into v_ids from jsonb_array_elements(v_j) e;
  perform public.notice_dm_release(v_ids);
  if (select count(*) from public.notice_dm_claim(25, interval '2 minutes')) <> 1 then
    raise exception 'FAIL: release';
  end if;
  v_checks := v_checks + 1;

  -- 3. A player can turn their own DMs off, nobody else's; nobody signed in can claim.
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set discord_dms = false where id = a;
  update public.profiles set discord_dms = false where id = b;
  begin
    perform public.notice_dm_claim(25, interval '0');
    raise exception 'FAIL: claimed as a player';
  exception when insufficient_privilege then null;
  end;
  reset role;
  if (select discord_dms from public.profiles where id = a) or not (select discord_dms from public.profiles where id = b) then
    raise exception 'FAIL: opt-out writes';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
