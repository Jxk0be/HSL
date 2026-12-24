-- Entry fee: marking teams paid and the approval gate (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 6));  -- 1-4 the team, 5 Staff, 6 Admin
  x uuid;
  v_season uuid;
  v_team uuid;
  v_checks int := 0;
  v_ok boolean;
  v_msg text;
  v_paid timestamptz;
  r record;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'tp ' || left(x::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'tp' || left(id::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[5], 'admin'), (u[6], 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('TP Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false, team_applications_required = false
   where id = v_season;
  perform set_config('hal.internal', 'on', true);
  insert into public.teams (season_id, name, tag, captain_id) values (v_season, 'TP ' || left(gen_random_uuid()::text, 6), 'TPA', u[1]) returning id into v_team;
  insert into public.team_members (team_id, season_id, user_id, role)
  values (v_team, v_season, u[2], 'starter'), (v_team, v_season, u[3], 'starter'), (v_team, v_season, u[4], 'starter');
  perform set_config('hal.internal', '', true);

  -- 1. The captain can't mark it, list payments or read the table.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin perform public.admin_set_team_paid(v_team, true, null); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a captain marked the team paid'; end if;
  v_ok := false;
  begin perform 1 from public.admin_team_payments(v_season); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a captain listed payments'; end if;
  v_ok := false;
  begin perform 1 from public.team_payments; exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: team_payments is readable'; end if;
  if public.my_team_payment(v_team) is not null then raise exception 'FAIL: the captain sees an unpaid team as paid'; end if;
  v_checks := v_checks + 1;

  -- 2. Not approved before it's paid, by Staff or by an Admin, also not with the application skipped.
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  v_msg := null;
  begin update public.teams set status = 'approved' where id = v_team; exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like '%marked as paid%' then raise exception 'FAIL: Staff approved an unpaid team: %', v_msg; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  v_msg := null;
  begin perform public.admin_approve_without_application(v_team, null, 'Known team'); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like '%marked as paid%' then raise exception 'FAIL: an Admin approved an unpaid team: %', v_msg; end if;
  v_checks := v_checks + 1;

  -- 3. Marked paid with a comment: dated, with who marked it.
  perform set_config('request.jwt.claims', json_build_object('sub', u[5], 'role', 'authenticated')::text, true);
  perform public.admin_set_team_paid(v_team, true, '  Jay sent it on Cash App  ');
  select * into r from public.admin_team_payments(v_season) p where p.team_id = v_team;
  if r.paid_at is null or r.note <> 'Jay sent it on Cash App' or r.marked_by is null then raise exception 'FAIL: wrong payment: %', r; end if;
  v_checks := v_checks + 1;

  -- 4. Changing the comment keeps the date; a too long one is refused.
  reset role;
  update public.team_payments set paid_at = now() - interval '3 days' where team_id = v_team returning paid_at into v_paid;
  set local role authenticated;
  perform public.admin_set_team_paid(v_team, true, null);
  select * into r from public.admin_team_payments(v_season) p where p.team_id = v_team;
  if r.paid_at <> v_paid or r.note is not null then raise exception 'FAIL: the comment change: %', r; end if;
  v_ok := false;
  begin perform public.admin_set_team_paid(v_team, true, repeat('x', 501)); exception when sqlstate 'P0001' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a too long comment'; end if;
  v_checks := v_checks + 1;

  -- 5. Taken back: the gate closes again. Paid: approved.
  perform public.admin_set_team_paid(v_team, false);
  v_ok := false;
  begin update public.teams set status = 'approved' where id = v_team; exception when sqlstate 'P0001' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: approved after the payment was taken back'; end if;
  perform public.admin_set_team_paid(v_team, true, 'Secret note');
  update public.teams set status = 'approved' where id = v_team;
  reset role;
  if (select status from public.teams where id = v_team) <> 'approved' then raise exception 'FAIL: a paid team wasn''t approved'; end if;
  v_checks := v_checks + 1;

  -- 6. The public audit log has the marks, never the comment.
  if not exists (select 1 from public.audit_log_public where row_id = v_team::text and summary like 'Staff % marked TP % [TPA] as paid')
     or not exists (select 1 from public.audit_log_public where row_id = v_team::text and summary like '% as not paid')
     or not exists (select 1 from public.audit_log_public where row_id = v_team::text and summary like '% changed the payment comment of %') then
    raise exception 'FAIL: audit lines missing';
  end if;
  if exists (select 1 from public.audit_log a where a.row_id = v_team::text and (a.new_data::text || coalesce(a.old_data::text, '')) ~ 'Secret note|Cash App') then
    raise exception 'FAIL: the comment is in the audit log';
  end if;
  v_checks := v_checks + 1;

  -- The captain sees the date; a player doesn't.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.my_team_payment(v_team) is null then raise exception 'FAIL: the captain should see it as paid'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[3], 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform public.my_team_payment(v_team); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a player sees the payment'; end if;
  reset role;
  v_checks := v_checks + 1;

  -- 7. Staff on the team: recused, and the comment is hidden. Admins aren't.
  insert into public.staff_roles (user_id, role) values (u[2], 'admin');
  perform set_config('request.jwt.claims', json_build_object('sub', u[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin perform public.admin_set_team_paid(v_team, false); exception when insufficient_privilege then v_ok := sqlerrm like 'Recused%'; end;
  if not v_ok then raise exception 'FAIL: Staff changed their own team''s payment'; end if;
  select * into r from public.admin_team_payments(v_season) p where p.team_id = v_team;
  if r.paid_at is null or r.note is not null then raise exception 'FAIL: recused Staff see the comment: %', r; end if;
  reset role;
  v_checks := v_checks + 1;

  -- 8. A removed team of an ended season can be restored without a payment.
  perform set_config('request.jwt.claims', '', true);
  delete from public.team_payments where team_id = v_team;
  update public.teams set status = 'removed' where id = v_team;
  update public.seasons set status = 'complete' where id = v_season;
  perform set_config('request.jwt.claims', json_build_object('sub', u[6], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.teams set status = 'approved' where id = v_team;
  reset role;
  if (select status from public.teams where id = v_team) <> 'approved' then raise exception 'FAIL: restoring in an ended season'; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
