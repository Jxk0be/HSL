-- Team applications (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- One application a team by its captain or manager, proof of rank, the approval gate, notices, and the manager's
-- rank not counting toward the division.
do $test$
declare
  v_cap uuid := gen_random_uuid();   -- Gold captain
  v_mgr uuid := gen_random_uuid();   -- Crimson 3 manager
  v_p2 uuid := gen_random_uuid();
  v_p3 uuid := gen_random_uuid();
  v_p4 uuid := gen_random_uuid();
  v_top uuid := gen_random_uuid();   -- Crimson 3, creates a team as its manager
  v_staff uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_season uuid;
  v_asc uuid;
  v_gen uuid;
  v_team uuid;
  v_team2 uuid;
  v_checks int := 0;
  v_ok boolean;
  v_msg text;
  v_json jsonb;
  v_long text := repeat('We play together every week and talk it out. ', 5);
  v_answers jsonb;
  v_quiz jsonb := '{"checkin": "4_players", "late": "series", "forfeits": "two"}';
  v_path text;
  u uuid;
begin
  if (select count(*) from public.seasons where status <> 'draft' and name = 'Season 1' and team_applications_required) > 0 then
    raise exception 'FAIL: Season 1 must not need applications';
  end if;
  v_checks := v_checks + 1;

  foreach u in array array[v_cap, v_mgr, v_p2, v_p3, v_p4, v_top, v_staff, v_owner] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u, 'authenticated', 'authenticated', u || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || u, 'full_name', 'ta ' || left(u::text, 8)), now(), now());
  end loop;
  update public.profiles set activision_id = 'ta' || left(id::text, 8) || '#1234567', platform = 'xbox',
         cod_rank = case when id in (v_mgr, v_top) then 'crimson_3' else 'gold' end::public.cod_rank
   where id in (v_cap, v_mgr, v_p2, v_p3, v_p4, v_top, v_staff, v_owner);
  insert into public.staff_roles (user_id, role) values (v_staff, 'admin'), (v_owner, 'owner');

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  if v_season is null then
    insert into public.seasons (name, status) values ('TA Test ' || gen_random_uuid(), 'signups') returning id into v_season;
  end if;
  update public.seasons set status = 'signups', roster_lock_at = null, crimson_tiers_required = false, team_applications_required = true
   where id = v_season;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'TA Ascension ' || left(gen_random_uuid()::text, 4), 90, 'crimson_2', 'iridescent') returning id into v_asc;
  insert into public.divisions (season_id, name, tier, min_rank, max_rank)
  values (v_season, 'TA Genesis ' || left(gen_random_uuid()::text, 4), 91, 'gold', 'crimson_1') returning id into v_gen;

  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.teams (season_id, name, tag, captain_id, requested_division_id)
  values (v_season, 'TA ' || left(gen_random_uuid()::text, 6), 'TAA', v_cap, v_gen) returning id into v_team;

  -- A Crimson 3 can manage a Genesis team, but not play on it.
  v_ok := false;
  begin
    perform public.invite_player(v_team, v_mgr);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  if not v_ok then raise exception 'FAIL: a player above the division was invited'; end if;
  perform public.invite_player(v_team, v_mgr, 'manager');
  reset role;
  v_checks := v_checks + 1;
  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.respond_to_invite((select id from public.team_invites where team_id = v_team and user_id = v_mgr and status = 'pending'), true);

  -- Under 4 players there's nothing to fill out yet.
  v_json := public.my_team_application();
  if (v_json ->> 'players_needed')::int <> 3 or v_json ->> 'status' <> 'none' then raise exception 'FAIL: wrong state before 4 players: %', v_json; end if;
  v_ok := false;
  begin
    perform public.start_team_application(v_team);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like 'Your team needs 4 players%';
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: started with too few players'; end if;
  v_checks := v_checks + 1;

  -- The captain switching the manager to a player checks their rank.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    update public.team_members set role = 'starter' where team_id = v_team and user_id = v_mgr;
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  reset role;
  if not v_ok then raise exception 'FAIL: a manager above the division became a player'; end if;
  v_checks := v_checks + 1;

  -- The fourth player: the captain and the manager are told, Staff aren't.
  perform set_config('request.jwt.claims', '', true);
  insert into public.team_members (team_id, season_id, user_id, role) values
    (v_team, v_season, v_p2, 'starter'), (v_team, v_season, v_p3, 'starter'), (v_team, v_season, v_p4, 'starter');
  if (select count(*) from public.notifications where ref_key = 'app:' || v_team || ':open' and user_id in (v_cap, v_mgr)) <> 2 then
    raise exception 'FAIL: the captain and the manager should each get one notice';
  end if;
  if exists (select 1 from public.notifications_outbox where type = 'team_pending' and payload ->> 'team_id' = v_team::text) then
    raise exception 'FAIL: Staff were told before the application came in';
  end if;
  if not public.notice_dm_kind('team_application', 'x', v_cap) then raise exception 'FAIL: application notices should be DMed'; end if;
  v_checks := v_checks + 1;

  -- Anyone else on the roster is refused.
  perform set_config('request.jwt.claims', json_build_object('sub', v_p2, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    perform public.start_team_application(v_team);
  exception when insufficient_privilege then v_ok := true;
  end;
  if public.my_team_application() is not null then raise exception 'FAIL: a player can see the application'; end if;
  reset role;
  if not v_ok then raise exception 'FAIL: a player started the application'; end if;
  v_checks := v_checks + 1;

  -- The captain starts it; the manager can't see or edit it, but can take it over with blank answers.
  select jsonb_object_agg(q, v_long) into v_answers from unnest(array['why','no_reply','conduct','close_loss','roster_loss','wrong','division']) q;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.start_team_application(v_team);
  perform public.save_team_application(v_team, v_answers, v_quiz, '{"pastes": 2}');
  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr, 'role', 'authenticated')::text, true);
  v_json := public.my_team_application();
  if (v_json ->> 'mine')::boolean or v_json -> 'answers' <> '{}'::jsonb or v_json ->> 'writer' is null then
    raise exception 'FAIL: the manager sees the captain''s answers: %', v_json;
  end if;
  v_ok := false;
  begin
    perform public.save_team_application(v_team, '{}');
  exception when sqlstate 'P0001' then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: the manager edited the captain''s application'; end if;
  v_ok := false;
  begin
    perform public.start_team_application(v_team);
  exception when sqlstate 'P0001' then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: taking over needs saying so'; end if;
  perform public.start_team_application(v_team, true);
  v_json := public.my_team_application();
  if not (v_json ->> 'mine')::boolean or v_json -> 'answers' <> '{}'::jsonb then raise exception 'FAIL: a takeover starts blank: %', v_json; end if;
  v_checks := v_checks + 1;

  -- Submitting: every answer, the rules questions, proof for players without stats, the rank confirmation.
  v_msg := null;
  begin perform public.submit_team_application(v_team, true); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like 'Every answer%' then raise exception 'FAIL: blank answers: %', v_msg; end if;
  perform public.save_team_application(v_team, v_answers - 'division', v_quiz);
  v_msg := null;
  begin perform public.submit_team_application(v_team, true); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like 'Every answer%' then raise exception 'FAIL: the division question is required: %', v_msg; end if;
  perform public.save_team_application(v_team, v_answers, v_quiz);
  v_msg := null;
  begin perform public.submit_team_application(v_team, true); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like 'Add proof of rank for%' then raise exception 'FAIL: proof is required: %', v_msg; end if;
  v_checks := v_checks + 1;

  -- Proofs: only uploaded files in the team's folder, a link for CMG and Console Kings.
  foreach u in array array[v_cap, v_p2, v_p3, v_p4] loop
    v_path := 'applications/' || v_team || '/' || u || '-a.webp';
    insert into storage.objects (bucket_id, name, owner_id) values ('screenshots', v_path, v_mgr::text);
    if u = v_cap then
      v_msg := null;
      begin perform public.save_rank_proof(v_team, u, 'cmg', v_path); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
      if v_msg is null or v_msg not like 'Add the link%' then raise exception 'FAIL: CMG proof needs a link: %', v_msg; end if;
      perform public.save_rank_proof(v_team, u, 'cmg', v_path, 'https://example.com/profile/1');
    else
      perform public.save_rank_proof(v_team, u, 'current_cod', v_path);
    end if;
  end loop;
  v_msg := null;
  begin perform public.save_rank_proof(v_team, v_p2, 'current_cod', 'applications/' || v_team || '/nope.webp'); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like 'Upload%' then raise exception 'FAIL: a missing file was accepted: %', v_msg; end if;
  v_ok := false;
  begin
    insert into storage.objects (bucket_id, name, owner_id) values ('screenshots', 'applications/' || gen_random_uuid() || '/x.webp', v_mgr::text);
  exception when insufficient_privilege then v_ok := true;
  end;
  if not v_ok then raise exception 'FAIL: uploaded to another team''s folder'; end if;
  v_msg := null;
  begin perform public.submit_team_application(v_team, false); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like 'Confirm%' then raise exception 'FAIL: ranks must be confirmed: %', v_msg; end if;
  v_checks := v_checks + 1;

  -- Not approved before it's submitted.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  v_msg := null;
  begin update public.teams set status = 'approved' where id = v_team; exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  if v_msg is null or v_msg not like '%application%' then raise exception 'FAIL: approved without an application: %', v_msg; end if;
  select x into v_json from jsonb_array_elements(public.admin_team_applications(v_season)) x where x ->> 'team_id' = v_team::text;
  if v_json ->> 'status' <> 'draft' or v_json -> 'answers' <> 'null'::jsonb then raise exception 'FAIL: Staff read a draft: %', v_json; end if;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr, 'role', 'authenticated')::text, true);
  perform public.submit_team_application(v_team, true);
  v_ok := false;
  begin perform public.save_team_application(v_team, v_answers, v_quiz); exception when sqlstate 'P0001' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a submitted application can be edited'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform public.start_team_application(v_team, true); exception when sqlstate 'P0001' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a submitted application was taken over'; end if;
  reset role;
  if not exists (select 1 from public.notifications_outbox where type = 'team_application_submitted' and payload ->> 'team_id' = v_team::text) then
    raise exception 'FAIL: the bot was not told';
  end if;
  -- The question's new right answer, the old one (applications sent before it changed) and a wrong one.
  if public.application_quiz_score('{"checkin": "each_player"}') <> 1 or public.application_quiz_score('{"checkin": "4_players"}') <> 1
     or public.application_quiz_score('{"checkin": "captain"}') <> 0 then
    raise exception 'FAIL: check-in question score';
  end if;
  v_json := public.team_application_post(v_team);
  if (v_json ->> 'quiz_score')::int <> 2 or jsonb_array_length(v_json -> 'players') <> 4 or v_json ->> 'writer_role' <> 'manager' then
    raise exception 'FAIL: wrong post data: %', v_json;
  end if;
  v_checks := v_checks + 1;

  -- Reminders at 24 and 48 hours, once each.
  if exists (select 1 from public.team_application_nudges() n where n.team_id = v_team) then raise exception 'FAIL: reminded too early'; end if;
  update public.team_applications set submitted_at = now() - interval '25 hours' where team_id = v_team;
  if (select n.hours from public.team_application_nudges() n where n.team_id = v_team) is distinct from 24 then raise exception 'FAIL: no 24-hour reminder'; end if;
  if exists (select 1 from public.team_application_nudges() n where n.team_id = v_team) then raise exception 'FAIL: reminded twice'; end if;
  update public.team_applications set submitted_at = now() - interval '49 hours' where team_id = v_team;
  if (select n.hours from public.team_application_nudges() n where n.team_id = v_team) is distinct from 48 then raise exception 'FAIL: no 48-hour reminder'; end if;
  v_checks := v_checks + 1;

  -- Ask for more: back to the writer with the note; Staff can't approve until it's in again.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select x into v_json from jsonb_array_elements(public.admin_team_applications(v_season)) x where x ->> 'team_id' = v_team::text;
  if v_json -> 'answers' ->> 'why' <> v_long or v_json ->> 'status' <> 'submitted' then raise exception 'FAIL: Staff can''t read it: %', v_json; end if;
  perform public.admin_return_application(v_team, 'Tell us more about question 2');
  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr, 'role', 'authenticated')::text, true);
  v_json := public.my_team_application();
  if v_json ->> 'status' <> 'changes' or v_json ->> 'review_note' is null or v_json -> 'answers' ->> 'why' <> v_long then
    raise exception 'FAIL: the writer should get it back with the note: %', v_json;
  end if;
  perform public.submit_team_application(v_team, true);
  reset role;
  if exists (select 1 from public.audit_log_public where row_id = v_team::text and summary like '%question 2%') then
    raise exception 'FAIL: the note is public';
  end if;
  if not exists (select 1 from public.audit_log_public where row_id = v_team::text and summary like '%asked for more on the application of%') then
    raise exception 'FAIL: no audit line';
  end if;
  v_checks := v_checks + 1;

  -- Nobody reads the tables directly.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin perform 1 from public.team_applications; exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: team_applications is readable'; end if;
  v_ok := false;
  begin perform public.admin_approve_without_application(v_team, null, 'because'); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: Staff skipped the application'; end if;
  v_checks := v_checks + 1;

  -- A writer who no longer runs the team: a new application is needed.
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.team_members set left_at = now() where team_id = v_team and user_id = v_mgr;
  if public.application_ready(v_team) then raise exception 'FAIL: the writer left, so it should start over'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.start_team_application(v_team);
  perform public.save_team_application(v_team, v_answers, v_quiz);
  perform public.submit_team_application(v_team, true);
  v_checks := v_checks + 1;

  -- Approved: the captain is told.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  perform public.admin_set_team_paid(v_team, true);
  update public.teams set status = 'approved' where id = v_team;
  reset role;
  if (select status from public.teams where id = v_team) <> 'approved'
     or not exists (select 1 from public.notifications where user_id = v_cap and ref_key = 'app:' || v_team || ':approved')
     or not exists (select 1 from public.notifications_outbox where type = 'team_application_reviewed' and payload ->> 'team_id' = v_team::text) then
    raise exception 'FAIL: approval didn''t go through or nobody was told';
  end if;
  v_checks := v_checks + 1;

  -- Staff still read the application and every proof after approval, also of someone who left since.
  perform set_config('request.jwt.claims', '', true);
  update public.team_members set left_at = now() where team_id = v_team and user_id = v_p4;
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_json := public.admin_approved_application(v_team);
  if v_json ->> 'status' <> 'submitted' or v_json -> 'answers' ->> 'why' <> v_long
     or (select count(*) from jsonb_array_elements(v_json -> 'players') x where x -> 'proof' ->> 'path' is not null) <> 4
     or (select count(*) from jsonb_array_elements(v_json -> 'players') x where x ->> 'user_id' = v_p4::text and (x ->> 'former')::boolean) <> 1 then
    raise exception 'FAIL: Staff can''t read an approved application: %', v_json;
  end if;
  -- Not the captain, not Staff on the team, and no pending team.
  perform set_config('request.jwt.claims', json_build_object('sub', v_cap, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform public.admin_approved_application(v_team); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: the captain read the Staff view'; end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  insert into public.team_members (team_id, season_id, user_id, role) values (v_team, v_season, v_staff, 'sub');
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin perform public.admin_approved_application(v_team); exception when insufficient_privilege then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: Staff read their own team''s application'; end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.team_members set left_at = now() where team_id = v_team and user_id = v_staff;
  v_checks := v_checks + 1;

  -- Creating a Genesis team above its ranks: refused as a player, fine as its manager.
  perform set_config('request.jwt.claims', json_build_object('sub', v_top, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_ok := false;
  begin
    insert into public.teams (season_id, name, tag, captain_id, requested_division_id)
    values (v_season, 'TB ' || left(gen_random_uuid()::text, 6), 'TAB', v_top, v_gen);
  exception when sqlstate 'P0001' then v_ok := sqlerrm like '%above%';
  end;
  if not v_ok then raise exception 'FAIL: a playing captain above the division'; end if;
  insert into public.teams (season_id, name, tag, captain_id, requested_division_id, created_as_manager)
  values (v_season, 'TB ' || left(gen_random_uuid()::text, 6), 'TAB', v_top, v_gen, true) returning id into v_team2;
  reset role;
  if (select role::text from public.team_members where team_id = v_team2 and user_id = v_top) <> 'manager' then
    raise exception 'FAIL: the creator should be the manager';
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  v_ok := false;
  begin perform public.admin_approved_application(v_team2); exception when sqlstate 'P0001' then v_ok := true; end;
  if not v_ok then raise exception 'FAIL: a pending team read as approved'; end if;
  v_checks := v_checks + 1;

  -- An Admin can skip the application with a public reason, but not the 4 players.
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_msg := null;
  begin perform public.admin_approve_without_application(v_team2, v_gen, 'Known team'); exception when sqlstate 'P0001' then v_msg := sqlerrm; end;
  reset role;
  if v_msg is null or v_msg not like '%4 players%' then raise exception 'FAIL: approved with no players: %', v_msg; end if;
  perform set_config('request.jwt.claims', '', true);
  update public.team_members set left_at = now() where team_id = v_team and user_id in (v_p2, v_p3, v_p4);
  update public.teams set division_id = v_asc where id = v_team;
  insert into public.team_members (team_id, season_id, user_id, role) values
    (v_team2, v_season, v_p2, 'starter'), (v_team2, v_season, v_p3, 'starter'), (v_team2, v_season, v_p4, 'starter'), (v_team2, v_season, v_mgr, 'starter');
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_set_team_paid(v_team2, true);
  perform public.admin_approve_without_application(v_team2, v_gen, 'Known team');
  reset role;
  if (select status from public.teams where id = v_team2) <> 'approved'
     or not exists (select 1 from public.audit_log_public where row_id = v_team2::text and summary like '%without an application. Reason: Known team%') then
    raise exception 'FAIL: the Admin override';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
