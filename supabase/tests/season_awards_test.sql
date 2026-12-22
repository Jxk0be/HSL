-- Season awards (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  -- a1..a4 play for Alpha (a1 captain, a4 sub), b1..b4 for Bravo (b1 captain, b4 sub).
  a uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  b uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_owner uuid := gen_random_uuid();
  v_staff uuid := gen_random_uuid();
  v_caster uuid := gen_random_uuid();
  v_guest uuid := gen_random_uuid();       -- signs in only after the vote
  v_guest_discord text := '5' || lpad((floor(random() * 1e15))::bigint::text, 16, '0');
  v_season uuid; v_alpha uuid; v_bravo uuid; v_mode uuid; v_map uuid; v_match uuid; v_div1 uuid; v_div2 uuid;
  v_mvp_a1 uuid; v_mvp_b1 uuid; v_cap_a uuid; v_cap_b uuid; v_cast uuid; v_guest_all uuid; v_hsl uuid[];
  v_page jsonb; v_text text; v_n int; v_checks int := 0; u uuid; i int; w int; r record;
begin
  i := 0;
  foreach u in array a || b || array[v_owner, v_staff, v_caster] loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u, 'authenticated', 'authenticated', u || '@test.hal',
            jsonb_build_object('provider_id', '7' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'aw' || left(u::text, 6)), now(), now());
    update public.profiles set activision_id = 'aw' || lpad(i::text, 2, '0') || left(u::text, 6) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = u;
  end loop;
  -- a2 is also Staff, to check recusal.
  insert into public.staff_roles (user_id, role) values (v_owner, 'owner'), (v_staff, 'admin'), (a[2], 'admin'), (v_caster, 'caster');

  -- Its own ended season, so nothing depends on what's in the database.
  insert into public.seasons (name, status) values ('AW ' || gen_random_uuid(), 'complete') returning id into v_season;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Alpha ' || left(gen_random_uuid()::text, 6), 'AWA', a[1], 'pending') returning id into v_alpha;
  insert into public.teams (season_id, name, tag, captain_id, status) values (v_season, 'Bravo ' || left(gen_random_uuid()::text, 6), 'AWB', b[1], 'pending') returning id into v_bravo;
  insert into public.team_members (team_id, season_id, user_id, role) values
    (v_alpha, v_season, a[2], 'starter'), (v_alpha, v_season, a[3], 'starter'), (v_alpha, v_season, a[4], 'sub'),
    (v_bravo, v_season, b[2], 'starter'), (v_bravo, v_season, b[3], 'starter'), (v_bravo, v_season, b[4], 'sub');
  update public.teams set status = 'approved' where id in (v_alpha, v_bravo);
  insert into public.game_modes (name) values ('HP ' || gen_random_uuid()) returning id into v_mode;
  insert into public.maps (name) values ('Map ' || gen_random_uuid()) returning id into v_map;
  insert into public.server_members (discord_id, username, display_name) values (v_guest_discord, 'guest', 'Guest Player');

  -- Two confirmed matches of two maps. K/D order: a1 > b1 > a2 > b2 > a3 > b3 > subs. b3 improves in week 2, a3 gets worse.
  for w in 1..2 loop
    insert into public.matches (season_id, week, home_team_id, away_team_id, default_at, scheduled_at, status, home_series, away_series, winner_team_id, broadcast_by)
    values (v_season, w, v_alpha, v_bravo, now() - (10 - w) * interval '1 day', now() - (10 - w) * interval '1 day', 'confirmed', 2, 0, v_alpha, v_caster)
    returning id into v_match;
    for i in 1..2 loop
      insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score) values (v_match, i, v_mode, v_map, 250, 200);
      insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths)
      select v_match, i, x.team, p.discord_id, p.id, x.kills, 20
        from (values (a[1], v_alpha, 40), (b[1], v_bravo, 36), (a[2], v_alpha, 32), (b[2], v_bravo, 28),
                     (a[3], v_alpha, 26 - 4 * w), (b[3], v_bravo, 10 + 4 * w), (a[4], v_alpha, 11)) x(uid, team, kills)
        join public.profiles p on p.id = x.uid;
      insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, kills, deaths) values (v_match, i, v_bravo, v_guest_discord, 12, 20);
    end loop;
  end loop;

  -- 1. Only Admins set the awards up.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_awards_prepare(v_season);
    raise exception 'FAIL: Staff prepared the awards';
  exception when insufficient_privilege then null; end;
  reset role;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_awards_prepare(v_season);
  v_page := public.season_awards_page(v_season);
  reset role;

  -- 2. Who is nominated: top 5 by K/D, the subs, both captains, the caster, the one who improved, everyone for All-HSL.
  select string_agg(c.category || '=' || c.n, ' ' order by c.category) into v_text
    from (select category, count(*) as n from public.season_award_nominees where season_id = v_season group by category) c;
  if v_text <> 'all_hsl=8 best_captain=2 best_sub=1 caster=1 most_improved=1 mvp=5' then raise exception 'FAIL: nominees: %', v_text; end if;
  if not exists (select 1 from public.season_award_nominees where season_id = v_season and category = 'most_improved' and user_id = b[3]) then
    raise exception 'FAIL: b3 improved';
  end if;
  if v_page ->> 'status' <> 'draft' then raise exception 'FAIL: Admins should see the draft'; end if;
  v_checks := v_checks + 1;

  -- 3. A draft is for Staff only, and nobody can vote yet.
  perform set_config('request.jwt.claims', json_build_object('sub', b[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.season_awards_page(v_season) is not null or exists (select 1 from public.award_seasons() s where s.season_id = v_season) then
    raise exception 'FAIL: players can see the draft';
  end if;
  begin
    perform public.save_award_ballot(v_season, array[gen_random_uuid()]);
    raise exception 'FAIL: voted before it opened';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  reset role;
  v_checks := v_checks + 1;

  -- 4. Voting opens once.
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_awards_open(v_season);
  begin
    perform public.admin_awards_open(v_season);
    raise exception 'FAIL: opened twice';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  begin
    perform public.admin_awards_prepare(v_season);
    raise exception 'FAIL: nominees redrawn after opening';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  reset role;
  v_checks := v_checks + 1;

  select id into v_mvp_a1 from public.season_award_nominees where season_id = v_season and category = 'mvp' and user_id = a[1];
  select id into v_mvp_b1 from public.season_award_nominees where season_id = v_season and category = 'mvp' and user_id = b[1];
  select id into v_cap_a from public.season_award_nominees where season_id = v_season and category = 'best_captain' and user_id = a[1];
  select id into v_cap_b from public.season_award_nominees where season_id = v_season and category = 'best_captain' and user_id = b[1];
  select id into v_cast from public.season_award_nominees where season_id = v_season and category = 'caster';
  select id into v_guest_all from public.season_award_nominees where season_id = v_season and category = 'all_hsl' and user_id is null;
  -- Bravo's four All-HSL nominees, the guest included.
  select array_agg(id order by user_id nulls last) into v_hsl from public.season_award_nominees
   where season_id = v_season and category = 'all_hsl' and team_id = v_bravo;

  -- 5. Not for yourself, not for a teammate, one MVP at most.
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.save_award_ballot(v_season, array[v_mvp_a1]);
    raise exception 'FAIL: voted for themself';
  exception when raise_exception then if sqlerrm not like '%yourself%' then raise; end if; end;
  if public.my_award_ballot(v_season) -> 'blocked' ->> v_mvp_a1::text <> 'self' then raise exception 'FAIL: self not marked'; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.save_award_ballot(v_season, array[v_mvp_a1]);
    raise exception 'FAIL: voted for a teammate';
  exception when raise_exception then if sqlerrm not like '%teammate%' then raise; end if; end;
  reset role;
  select id into u from public.season_award_nominees where season_id = v_season and category = 'mvp' and user_id = b[2];
  perform set_config('request.jwt.claims', json_build_object('sub', a[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.save_award_ballot(v_season, array[v_mvp_b1, u]);
    raise exception 'FAIL: two MVP picks';
  exception when raise_exception then if sqlerrm not like 'Too many picks%' then raise; end if; end;
  reset role;
  v_checks := v_checks + 1;

  -- 6. Only people who played, and not while banned.
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.save_award_ballot(v_season, array[v_mvp_b1]);
    raise exception 'FAIL: someone who never played voted';
  exception when raise_exception then if sqlerrm not like 'Only people who played%' then raise; end if; end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  update public.profiles set banned_until = now() + interval '1 day' where id = a[4];
  if public.award_vote_problem(a[4], v_season) not like 'Banned%' then raise exception 'FAIL: banned voter'; end if;
  update public.profiles set banned_until = null where id = a[4];
  v_checks := v_checks + 1;

  -- 7. Ballots: Alpha's a1, a2, a3 for b1 as MVP and Bravo's All-HSL names; b1, b2 for a1. a3 changes their mind about the captain.
  foreach u in array a[1:3] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    set local role authenticated;
    perform public.save_award_ballot(v_season, array[v_mvp_b1, v_cap_b, v_cast] || v_hsl);
    reset role;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', a[3], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.save_award_ballot(v_season, array[v_mvp_b1, v_cast] || v_hsl, true);
  if jsonb_array_length(public.my_award_ballot(v_season) -> 'votes') <> 6 then raise exception 'FAIL: the new ballot should replace the old one'; end if;
  reset role;
  foreach u in array b[1:2] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    set local role authenticated;
    perform public.save_award_ballot(v_season, array[v_mvp_a1, v_cap_a]);
    reset role;
  end loop;
  v_checks := v_checks + 1;

  -- 8. The page shows no count or winner before it closes, and the tables are closed to everyone.
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_page := public.season_awards_page(v_season);
  if (v_page ->> 'ballots')::int <> 5 then raise exception 'FAIL: ballots in: %', v_page ->> 'ballots'; end if;
  if exists (select 1 from jsonb_array_elements(v_page -> 'nominees') x where x ->> 'votes' is not null or x ->> 'result' is not null)
     or exists (select 1 from public.award_winners(null, v_season)) then
    raise exception 'FAIL: counts leaked while voting is open';
  end if;
  begin
    perform 1 from public.season_award_votes;
    raise exception 'FAIL: votes readable';
  exception when insufficient_privilege then null; end;
  begin
    perform public.admin_award_break_tie(array[v_cap_a], 'early');
    raise exception 'FAIL: broke a tie while open';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  reset role;
  v_checks := v_checks + 1;

  -- 8b. Only Admins see the running count and the ballots, and by name only the ones sent knowing that (a3's).
  foreach u in array array[v_staff, a[3]] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin
      perform public.admin_award_ballots(v_season);
      raise exception 'FAIL: ballots shown to someone who isn''t an Admin';
    exception when insufficient_privilege then null; end;
    reset role;
  end loop;
  if has_function_privilege('anon', 'public.admin_award_ballots(uuid)', 'execute') then raise exception 'FAIL: ballots open to visitors'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_page := public.admin_award_ballots(v_season);
  reset role;
  if v_page -> 'votes' ->> v_mvp_b1::text <> '3' or v_page -> 'voted' ->> 'mvp:' <> '5' or v_page -> 'voted' ->> 'all_hsl:' <> '3' then
    raise exception 'FAIL: running count %', v_page;
  end if;
  if jsonb_array_length(v_page -> 'voters') <> 5
     or (select array_agg((x ->> 'user_id')::uuid) from jsonb_array_elements(v_page -> 'voters') x where jsonb_typeof(x -> 'votes') = 'array') is distinct from array[a[3]]
     or (select jsonb_array_length(x -> 'votes') from jsonb_array_elements(v_page -> 'voters') x where x ->> 'user_id' = a[3]::text) <> 6 then
    raise exception 'FAIL: ballots by name %', v_page -> 'voters';
  end if;
  v_checks := v_checks + 1;

  -- 9. Staff change nominees with a reason, never for a teammate. A removal drops the votes; adding back starts from zero.
  perform set_config('request.jwt.claims', json_build_object('sub', a[2], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_award_remove(v_mvp_a1, 'not my captain');
    raise exception 'FAIL: not recused for a teammate';
  exception when insufficient_privilege then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_award_remove(v_cast, ' ');
    raise exception 'FAIL: removed without a reason';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_award_remove(v_cast, 'Asked not to be nominated');
  select count(*) into v_n from public.admin_award_options(v_season, 'caster');
  if v_n <> 1 then raise exception 'FAIL: the removed caster should be offered again'; end if;
  perform public.admin_award_add(v_season, 'caster', v_caster::text, 'Changed their mind');
  -- b4 never played a map, so they aren't in the pool at all.
  begin
    perform public.admin_award_add(v_season, 'best_sub', b[4]::text, 'nice person');
    raise exception 'FAIL: nominated someone without a map';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  reset role;
  if exists (select 1 from public.season_award_votes where nominee_id = v_cast) then raise exception 'FAIL: votes survived the removal'; end if;
  if (select count(*) from public.season_award_nominees where season_id = v_season and category = 'caster') <> 1 then raise exception 'FAIL: added twice'; end if;
  v_checks := v_checks + 1;

  -- 10. Closed: b1 is MVP 3-2, the captains tie 2-2, the four Bravo names make All-HSL, no votes means no winner.
  perform set_config('request.jwt.claims', '', true);
  update public.season_awards set closes_at = now() where season_id = v_season;
  set local role anon;
  v_page := public.season_awards_page(v_season);
  select string_agg(x.category || ':' || x.n, ' ' order by x.category) into v_text
    from (select category, count(*) as n from public.award_winners(null, v_season) group by category) x;
  reset role;
  if v_text <> 'all_hsl:4 mvp:1' then raise exception 'FAIL: winners %', v_text; end if;
  if (select x ->> 'votes' from jsonb_array_elements(v_page -> 'nominees') x where x ->> 'id' = v_mvp_b1::text) <> '3' then raise exception 'FAIL: MVP votes'; end if;
  if (select count(*) from jsonb_array_elements(v_page -> 'nominees') x where x ->> 'result' = 'tied') <> 2 then raise exception 'FAIL: captains should be tied'; end if;
  v_checks := v_checks + 1;

  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.save_award_ballot(v_season, array[v_mvp_b1]);
    raise exception 'FAIL: voted after it closed';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  reset role;
  v_checks := v_checks + 1;

  -- 11. An Admin breaks the tie, with exactly one of the two.
  perform set_config('request.jwt.claims', json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_award_break_tie(array[v_cap_b], 'x');
    raise exception 'FAIL: Staff broke a tie';
  exception when insufficient_privilege then null; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.admin_award_break_tie(array[v_cap_a, v_cap_b], 'both');
    raise exception 'FAIL: two winners for one award';
  exception when raise_exception then if sqlerrm like 'FAIL%' then raise; end if; end;
  perform public.admin_award_break_tie(array[v_cap_b], 'Better record');
  reset role;
  if not exists (select 1 from public.award_winners(b[1], v_season) x where x.category = 'best_captain')
     or exists (select 1 from public.award_winners(a[1], v_season)) then raise exception 'FAIL: tie decided for b1'; end if;
  v_checks := v_checks + 1;

  -- 12. The guest's award moves to their profile when they sign in.
  select x.user_id, x.name into r from public.award_winners(null, v_season) x where x.name = 'Guest Player';
  if not found or r.user_id is not null then raise exception 'FAIL: the guest should have won without an account'; end if;
  perform set_config('request.jwt.claims', '', true);
  insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
  values (v_guest, 'authenticated', 'authenticated', v_guest || '@test.hal', jsonb_build_object('provider_id', v_guest_discord, 'full_name', 'guest'), now(), now());
  if not exists (select 1 from public.award_winners(v_guest, v_season) x where x.category = 'all_hsl') then raise exception 'FAIL: the award should follow the guest'; end if;
  v_checks := v_checks + 1;

  -- 13. The audit log reads well and never carries a vote.
  select string_agg(public.audit_summary(l.actor_role::text, 'jake', l.action, l.table_name, l.row_id, l.old_data, l.new_data), E'\n' order by l.id) into v_text
    from public.audit_log l where l.table_name = 'season_awards' and l.row_id = v_season::text;
  if v_text not like 'Admin jake drew up the award nominees for AW %' or v_text not like '%Staff jake removed the nomination of %Caster of the Season%Asked not to be nominated%'
     or v_text not like '%Admin jake broke a tie in favor of %Best Captain%Better record%' then raise exception 'FAIL: audit lines: %', v_text; end if;
  if exists (select 1 from public.audit_log l where l.table_name in ('season_award_votes', 'season_award_ballots')) then raise exception 'FAIL: votes in the audit log'; end if;
  v_checks := v_checks + 1;

  -- 14. Two divisions: player awards per division, the caster for everyone, and you vote in your own.
  insert into public.divisions (season_id, name, tier) values (v_season, 'One', 1) returning id into v_div1;
  insert into public.divisions (season_id, name, tier) values (v_season, 'Two', 2) returning id into v_div2;
  update public.teams set division_id = v_div1 where id = v_alpha;
  update public.teams set division_id = v_div2 where id = v_bravo;
  delete from public.season_awards where season_id = v_season;
  perform set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_awards_prepare(v_season);
  perform public.admin_awards_open(v_season);
  reset role;
  if (select count(distinct division_id) from public.season_award_nominees where season_id = v_season and category = 'mvp') <> 2
     or exists (select 1 from public.season_award_nominees where season_id = v_season and (division_id is null) <> (category = 'caster')) then
    raise exception 'FAIL: awards per division';
  end if;
  select id into v_mvp_b1 from public.season_award_nominees where season_id = v_season and category = 'mvp' and user_id = b[1];
  perform set_config('request.jwt.claims', json_build_object('sub', a[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.save_award_ballot(v_season, array[v_mvp_b1]);
    raise exception 'FAIL: voted in the other division';
  exception when raise_exception then if sqlerrm not like '%own division%' then raise; end if; end;
  reset role;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
