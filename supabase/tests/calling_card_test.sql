-- Calling cards (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Players equip and clear their own card; not someone else's; only known ids (retired built-ins refused); visitors can read it.
-- Built-in cards can need a level.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid()];
  v_checks int := 0;
  x uuid;
  v_msg text;
begin
  -- Staff set real levels, so start from 1 here.
  update public.builtin_calling_cards set min_level = 1 where min_level <> 1;
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'cc' || left(x::text, 6)), now(), now());
  end loop;

  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set calling_card = 'the-order' where id = u[1];
  update public.profiles set calling_card = 'zeroed-in' where id = u[2]; -- RLS: no row for someone else
  begin
    update public.profiles set calling_card = 'not-a-card' where id = u[1];
    raise exception 'FAIL: unknown card accepted';
  exception when check_violation then null;
  end;
  begin
    update public.profiles set calling_card = 'night-shift' where id = u[1];
    raise exception 'FAIL: retired card accepted';
  exception when check_violation then null;
  end;
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'the-order' then raise exception 'FAIL: could not equip'; end if;
  if (select calling_card from public.profiles where id = u[2]) is not null then raise exception 'FAIL: equipped someone else''s card'; end if;
  v_checks := v_checks + 4;

  set local role authenticated;
  update public.profiles set calling_card = null where id = u[1];
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is not null then raise exception 'FAIL: could not clear'; end if;
  update public.profiles set calling_card = 'contour' where id = u[1];
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'contour' then raise exception 'FAIL: visitors cannot read it'; end if;
  reset role;
  v_checks := v_checks + 2;

  ---- Levels. u2 becomes Staff; u1 has 'contour' on and no progress row (level 1).
  insert into public.staff_roles (user_id, role) values (u[2], 'admin');
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.builtin_calling_cards set min_level = 9, rarity = 'epic', name = 'Hacked';
  reset role;
  if exists (select 1 from public.builtin_calling_cards where min_level = 9 or name = 'Hacked') then raise exception 'FAIL: player changed a level'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.builtin_calling_cards set min_level = case id when 'contour' then 7 else 4 end where id in ('contour', 'the-order');
  begin
    update public.builtin_calling_cards set min_level = 51 where id = 'contour';
    raise exception 'FAIL: level 51 accepted';
  exception when check_violation then null;
  end;
  begin
    delete from public.builtin_calling_cards where id = 'contour';
    raise exception 'FAIL: Staff deleted a built-in card';
  exception when insufficient_privilege then null;
  end;
  update public.builtin_calling_cards set name = 'Test Card', rarity = 'epic', description = null where id = 'zeroed-in';
  begin
    update public.builtin_calling_cards set rarity = 'mythic' where id = 'zeroed-in';
    raise exception 'FAIL: unknown rarity accepted';
  exception when check_violation then null;
  end;
  reset role;
  if not exists (select 1 from public.audit_log_public where table_name = 'builtin_calling_cards' and summary like '%calling card The Order%') then
    raise exception 'FAIL: built-in level not audited with a label';
  end if;
  if (select (name, rarity) from public.builtin_calling_cards where id = 'zeroed-in') is distinct from ('Test Card'::text, 'epic'::text)
     or not exists (select 1 from public.audit_log_public where table_name = 'builtin_calling_cards' and summary like '%calling card Test Card%') then
    raise exception 'FAIL: Staff could not edit a built-in card';
  end if;
  v_checks := v_checks + 6;

  -- Raised to 7 while u1 has it on: they keep it and other saves work. No progress row counts as level 1.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set calling_card = 'contour', bio = 'still here' where id = u[1];
  begin
    update public.profiles set calling_card = 'the-order' where id = u[1];
    raise exception 'FAIL: built-in card above the level equipped';
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
    if v_msg <> 'That calling card needs level 4. You''re level 1.' then raise exception 'FAIL: message: %', v_msg; end if;
  end;
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'contour' then raise exception 'FAIL: raising the level took the card off'; end if;
  insert into public.player_progress (user_id, xp, level) values (u[1], 0, 4)
    on conflict (user_id) do update set level = 4;
  set local role authenticated;
  update public.profiles set calling_card = 'the-order' where id = u[1]; -- exactly the level
  begin
    update public.profiles set calling_card = 'contour' where id = u[1]; -- switched away, so it needs the level now
    raise exception 'FAIL: got a higher card back after switching away';
  exception when raise_exception then
    get stacked diagnostics v_msg = message_text;
    if v_msg not like '%needs level 7. You''re level 4.' then raise exception 'FAIL: message: %', v_msg; end if;
  end;
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'the-order' then raise exception 'FAIL: the exact level was refused'; end if;
  -- Their level drops: the card stays on, and taking it off works.
  update public.player_progress set level = 1 where user_id = u[1];
  set local role authenticated;
  update public.profiles set calling_card = 'the-order', bio = null where id = u[1];
  if (select calling_card from public.profiles where id = u[1]) is distinct from 'the-order' then raise exception 'FAIL: lost the card with the level'; end if;
  update public.profiles set calling_card = null where id = u[1];
  reset role;
  if (select calling_card from public.profiles where id = u[1]) is not null then raise exception 'FAIL: could not take it off'; end if;
  v_checks := v_checks + 6;

  ---- The one-time "your card was swapped" banner: only its player reads or dismisses it.
  reset role;
  insert into public.calling_card_resets (user_id, card_name, min_level) values (u[1], 'Test', 9), (u[2], 'Test', 9);
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if (select array_agg(user_id) from public.calling_card_resets) is distinct from array[u[1]] then raise exception 'FAIL: banner rows are not private'; end if;
  begin
    insert into public.calling_card_resets (user_id, card_name, min_level) values (u[1], 'Mine', 1);
    raise exception 'FAIL: player added a banner';
  exception when insufficient_privilege then null;
  end;
  delete from public.calling_card_resets;
  reset role;
  if (select array_agg(user_id) from public.calling_card_resets where user_id = any (u)) is distinct from array[u[2]] then raise exception 'FAIL: dismissing'; end if;
  v_checks := v_checks + 3;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
