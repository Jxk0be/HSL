-- Uploaded calling cards (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Admins add, edit, deactivate and delete cards (audited); players and visitors can't write;
-- anyone reads; players equip active uploaded cards only; deleting a card unequips it.
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()]; -- admin, player, player
  v_checks int := 0;
  x uuid;
  v_card uuid := gen_random_uuid();
  v_card2 uuid := gen_random_uuid();
  v_url text := 'https://scyhqkkyuvtdojxyffzj.supabase.co/storage/v1/object/public/calling-cards/';
  v_n int;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal', jsonb_build_object('provider_id', '6' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'ucc' || left(x::text, 6)), now(), now());
  end loop;
  insert into public.staff_roles (user_id, role) values (u[1], 'admin');

  -- A player can't add a card.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.calling_cards (id, name, image_url, image_small_url)
    values (v_card, 'Sneaky', v_url || v_card || '/card-1.webp', v_url || v_card || '/card-1-sm.webp');
    raise exception 'FAIL: player added a card';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 1;

  -- An admin adds two cards; created_by is stamped; the URL must be in the bucket.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.calling_cards (id, name, rarity, description, image_url, image_small_url, created_by)
  values (v_card, '  Ashen Crown ', 'legendary', 'Test card', v_url || v_card || '/card-1.webp', v_url || v_card || '/card-1-sm.webp', u[2]),
         (v_card2, 'Second Card', 'rare', null, v_url || v_card2 || '/card-1.webp', v_url || v_card2 || '/card-1-sm.webp', null);
  begin
    insert into public.calling_cards (name, image_url, image_small_url)
    values ('Elsewhere', 'https://example.com/a.webp', 'https://example.com/b.webp');
    raise exception 'FAIL: image from another host accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.calling_cards (name, image_url, image_small_url)
    values ('ashen crown', v_url || 'x/a.webp', v_url || 'x/b.webp');
    raise exception 'FAIL: duplicate name accepted';
  exception when unique_violation then null;
  end;
  update public.calling_cards set rarity = 'epic' where id = v_card;
  reset role;
  if (select created_by from public.calling_cards where id = v_card) is distinct from u[1] then raise exception 'FAIL: created_by not stamped'; end if;
  if (select name from public.calling_cards where id = v_card) <> 'Ashen Crown' then raise exception 'FAIL: name not trimmed'; end if;
  if (select rarity from public.calling_cards where id = v_card) <> 'epic' then raise exception 'FAIL: admin could not edit'; end if;
  v_checks := v_checks + 5;

  -- Audited, with a readable label.
  if (select count(*) from public.audit_log where table_name = 'calling_cards' and row_id = v_card::text and actor_id = u[1]) < 2 then
    raise exception 'FAIL: card writes not audited';
  end if;
  if not exists (select 1 from public.audit_log_public where table_name = 'calling_cards' and row_id = v_card::text and summary like '%calling card Ashen Crown%') then
    raise exception 'FAIL: audit summary has no card label';
  end if;
  v_checks := v_checks + 2;

  -- Visitors and players read it; players can't edit or delete (no rows).
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  if not exists (select 1 from public.calling_cards where id = v_card) then raise exception 'FAIL: visitors cannot read cards'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.calling_cards set name = 'Hacked' where id = v_card;
  delete from public.calling_cards where id = v_card2;
  reset role;
  if (select name from public.calling_cards where id = v_card) <> 'Ashen Crown' then raise exception 'FAIL: player edited a card'; end if;
  if not exists (select 1 from public.calling_cards where id = v_card2) then raise exception 'FAIL: player deleted a card'; end if;
  v_checks := v_checks + 3;

  -- Players equip an active uploaded card; unknown uuids and junk are refused; built-ins still work.
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set calling_card = v_card::text where id = u[2];
  begin
    update public.profiles set calling_card = gen_random_uuid()::text where id = u[2];
    raise exception 'FAIL: unknown uploaded card accepted';
  exception when check_violation then null;
  end;
  begin
    update public.profiles set calling_card = 'not-a-card' where id = u[2];
    raise exception 'FAIL: junk card accepted';
  exception when check_violation then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set calling_card = 'ashfall' where id = u[3];
  update public.profiles set calling_card = v_card2::text where id = u[3];
  reset role;
  if (select calling_card from public.profiles where id = u[2]) is distinct from v_card::text then raise exception 'FAIL: could not equip an uploaded card'; end if;
  if (select calling_card from public.profiles where id = u[3]) is distinct from v_card2::text then raise exception 'FAIL: could not switch to an uploaded card'; end if;
  v_checks := v_checks + 4;

  -- Deactivated: hidden from new equips, kept by players who have it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.calling_cards set active = false where id = v_card;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.profiles set calling_card = v_card::text where id = u[3];
    raise exception 'FAIL: inactive card equipped';
  exception when check_violation then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set platform = platform where id = u[2]; -- unrelated save still works
  reset role;
  if (select calling_card from public.profiles where id = u[2]) is distinct from v_card::text then raise exception 'FAIL: deactivating unequipped a player'; end if;
  v_checks := v_checks + 2;

  -- Deleting a card unequips it everywhere.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  delete from public.calling_cards where id = v_card;
  get diagnostics v_n = row_count;
  reset role;
  if v_n <> 1 then raise exception 'FAIL: admin could not delete'; end if;
  if (select calling_card from public.profiles where id = u[2]) is not null then raise exception 'FAIL: deleted card still equipped'; end if;
  if (select calling_card from public.profiles where id = u[3]) is distinct from v_card2::text then raise exception 'FAIL: delete touched another card'; end if;
  if not exists (select 1 from public.audit_log where table_name = 'calling_cards' and row_id = v_card::text and action = 'delete') then raise exception 'FAIL: delete not audited'; end if;
  v_checks := v_checks + 4;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
