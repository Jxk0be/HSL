-- 8s Elo, team-pick vote and captain draft (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Covers: Elo math, the balanced split, the vote tally, the captain draft with timeouts, reporting,
-- canceled matches changing nothing, the win % leaderboard, and a staff overturn/cancel keeping every
-- rating right. Matches use OVERRIDING SYSTEM VALUE so the test never burns a real 8s match number.
do $test$
declare
  p uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
                    gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_admin uuid := gen_random_uuid();
  x uuid;
  i int;
  v_checks int := 0;
  v_d uuid;
  v_e uuid;
  v_m1 uuid;
  v_m2 uuid;
  v_mask int;
  v_sum int;
  r jsonb;
  v_ids uuid[];
  v_failed boolean;
  v_msg text;

  -- helpers as inline blocks below
begin
  foreach x in array p || array[v_admin] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'elo' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'elo' || left(id::text, 6) || '#1234567'
   where id = any (p || array[v_admin]);
  insert into public.staff_roles (user_id, role) values (v_admin, 'admin');

  ---------------------------------------------------------------- Elo math
  if public.eights_expected(1000, 1000) <> 0.5 then raise exception 'FAIL: expected at equal ratings'; end if;
  v_checks := v_checks + 1;
  if round(public.eights_expected(1200, 1000), 4) <> 0.7597 then
    raise exception 'FAIL: expected 1200 v 1000 = %', public.eights_expected(1200, 1000);
  end if;
  v_checks := v_checks + 1;
  if public.eights_k(0) <> 48 or public.eights_k(9) <> 48 or public.eights_k(10) <> 32 then raise exception 'FAIL: K factor'; end if;
  v_checks := v_checks + 1;
  if (select string_agg(public.eights_pick_team(n), '' order by n) from generate_series(0, 5) n) <> 'abbaab' then
    raise exception 'FAIL: snake order';
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Balanced split (pure)
  v_mask := public.eights_best_split(array[1400, 1000, 1000, 1000, 1000, 1000, 1000, 600]);
  select sum((array[1400, 1000, 1000, 1000, 1000, 1000, 1000, 600])[k + 1]) into v_sum
    from generate_series(0, 7) k where (v_mask >> k) & 1 = 1;
  if v_sum <> 4000 or (v_mask & 1) <> 1 or (select count(*) from generate_series(0, 7) k where (v_mask >> k) & 1 = 1) <> 4 then
    raise exception 'FAIL: balanced split of 1400/600/1000s gave mask % (sum %)', v_mask, v_sum;
  end if;
  v_checks := v_checks + 1;
  -- 1500 1400 1300 1200 1100 1000 900 800: total 9200, an exact 4600 split exists (1500+1400+900+800).
  for i in 1..20 loop
    v_mask := public.eights_best_split(array[1500, 1400, 1300, 1200, 1100, 1000, 900, 800]);
    select sum((array[1500, 1400, 1300, 1200, 1100, 1000, 900, 800])[k + 1]) into v_sum
      from generate_series(0, 7) k where (v_mask >> k) & 1 = 1;
    if v_sum <> 4600 then raise exception 'FAIL: balanced split not even (sum %)', v_sum; end if;
  end loop;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Vote tally + captain draft
  -- Seeded ratings for the draft: p1 1300 > p2 1250 > … > p8 950.
  for i in 1..8 loop
    insert into public.eights_ratings (user_id, rating) values (p[i], 1350 - 50 * i);
  end loop;
  insert into public.eights_matches (number, status, vote_ends_at) overriding system value
  values (999901, 'voting', now() + interval '30 seconds') returning id into v_d;
  insert into public.eights_players (match_id, user_id) select v_d, unnest(p);

  if public.eights_vote_method(v_d) <> 'balanced' then raise exception 'FAIL: no votes should be balanced'; end if;
  v_checks := v_checks + 1;
  for i in 1..8 loop
    perform public.eights_team_vote(p[i], v_d, case when i <= 3 then 'captains' when i <= 6 then 'random' else 'balanced' end);
  end loop;
  if public.eights_vote_method(v_d) <> 'balanced' then raise exception 'FAIL: a 3–3 tie should be balanced'; end if;
  v_checks := v_checks + 1;
  r := public.eights_team_vote(p[7], v_d, 'captains');
  if public.eights_vote_method(v_d) <> 'captains' then raise exception 'FAIL: 4 captains votes should win'; end if;
  if r->>'status' <> 'voted' then raise exception 'FAIL: the vote closed without mode votes: %', r; end if;
  v_checks := v_checks + 1;
  v_failed := false;
  begin
    perform public.eights_team_vote(p[1], v_d, 'chaos');
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: an unknown method was accepted'; end if;
  v_checks := v_checks + 1;

  -- Time runs out: the tick's worker closes the vote and the draft starts.
  update public.eights_matches set vote_ends_at = now() - interval '1 second' where id = v_d;
  v_ids := public.eights_advance_due();
  if not (v_d = any (v_ids)) then raise exception 'FAIL: advance_due did not close the vote'; end if;
  if (select status || '/' || team_method from public.eights_matches where id = v_d) <> 'drafting/captains' then
    raise exception 'FAIL: expected drafting/captains, got %', (select status || '/' || team_method from public.eights_matches where id = v_d);
  end if;
  v_checks := v_checks + 1;
  -- Captains are two random players; the lower-rated one is on Team A and picks first.
  if (select captain_a = captain_b from public.eights_matches where id = v_d)
     or (select ra.rating > rb.rating from public.eights_matches m
           join public.eights_ratings ra on ra.user_id = m.captain_a
           join public.eights_ratings rb on rb.user_id = m.captain_b where m.id = v_d)
     or (select team from public.eights_players ep join public.eights_matches m on m.id = ep.match_id
          where m.id = v_d and ep.user_id = m.captain_a) <> 'a'
     or (select team from public.eights_players ep join public.eights_matches m on m.id = ep.match_id
          where m.id = v_d and ep.user_id = m.captain_b) <> 'b'
     or (select count(*) from public.eights_players where match_id = v_d and team is null) <> 6 then
    raise exception 'FAIL: captains should be two players, the lower-rated on Team A picking first';
  end if;
  v_checks := v_checks + 1;
  -- Random, not the top 2: over 40 draws the pair changes (chance of always the same pair ≈ 0).
  v_sum := 0;
  for i in 1..40 loop
    update public.eights_players set team = null where match_id = v_d;
    perform public.eights_form_teams(v_d, 'captains');
    if (select captain_a <> p[2] or captain_b <> p[1] from public.eights_matches where id = v_d) then
      v_sum := v_sum + 1;
    end if;
  end loop;
  if v_sum = 0 then raise exception 'FAIL: captains were the top 2 every time'; end if;
  v_checks := v_checks + 1;
  -- Pin the captains to p1 (B) and p2 (A) so the rest of the draft is deterministic.
  update public.eights_players set team = null where match_id = v_d;
  update public.eights_players set team = 'a' where match_id = v_d and user_id = p[2];
  update public.eights_players set team = 'b' where match_id = v_d and user_id = p[1];
  update public.eights_matches set captain_a = p[2], captain_b = p[1], pick_number = 0,
         pick_ends_at = now() + interval '30 seconds' where id = v_d;

  -- Only the captain whose turn it is can pick.
  foreach x in array array[p[1], p[3]] loop
    v_failed := false;
    begin
      perform public.eights_pick(x, v_d, p[8]);
    exception when sqlstate 'P0001' then v_failed := true;
    end;
    if not v_failed then raise exception 'FAIL: % picked out of turn', x; end if;
  end loop;
  v_checks := v_checks + 1;
  v_failed := false;
  begin
    perform public.eights_report(p[1], v_d, 'a');
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: reported during the draft'; end if;
  v_checks := v_checks + 1;

  r := public.eights_pick(p[2], v_d, p[8]);
  if r->>'status' <> 'picked' or r->>'next' <> 'b' or (select team from public.eights_players where match_id = v_d and user_id = p[8]) <> 'a' then
    raise exception 'FAIL: first pick %', r;
  end if;
  v_checks := v_checks + 1;
  v_failed := false;
  begin
    perform public.eights_pick(p[1], v_d, p[8]);
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: a picked player was picked again'; end if;
  v_checks := v_checks + 1;

  -- B's captain times out twice: the highest-rated player left is picked each time (p3, then p4).
  update public.eights_matches set pick_ends_at = now() - interval '1 second' where id = v_d;
  v_failed := false;
  begin
    perform public.eights_pick(p[1], v_d, p[5]);
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: picked after the time ran out'; end if;
  v_checks := v_checks + 1;
  perform public.eights_advance_due();
  update public.eights_matches set pick_ends_at = now() - interval '1 second' where id = v_d;
  perform public.eights_advance_due();
  if (select team from public.eights_players where match_id = v_d and user_id = p[3]) is distinct from 'b'
     or (select team from public.eights_players where match_id = v_d and user_id = p[4]) is distinct from 'b'
     or (select pick_number from public.eights_matches where id = v_d) <> 3
     or (select pick_ends_at from public.eights_matches where id = v_d) <= now() then
    raise exception 'FAIL: timed-out picks should take the highest-rated players left for Team B';
  end if;
  v_checks := v_checks + 1;

  -- A picks twice; the last player goes to B automatically and the match is live.
  perform public.eights_pick(p[2], v_d, p[7]);
  r := public.eights_pick(p[2], v_d, p[6]);
  if r->>'status' <> 'done' or (select status from public.eights_matches where id = v_d) <> 'live'
     or (select team from public.eights_players where match_id = v_d and user_id = p[5]) <> 'b'
     or (select count(*) from public.eights_players where match_id = v_d and team = 'a') <> 4
     or (select count(*) from public.eights_players where match_id = v_d and team = 'b') <> 4
     or (select pick_ends_at from public.eights_matches where id = v_d) is not null then
    raise exception 'FAIL: draft did not finish 4v4 and live: %', r;
  end if;
  v_checks := v_checks + 1;

  -- 5 cancel requests cancel it, and a canceled match changes no rating.
  for i in 1..5 loop
    r := public.eights_request_cancel(p[i], v_d);
  end loop;
  if r->>'status' <> 'cancelled' or (select rating from public.eights_ratings where user_id = p[1]) <> 1300
     or (select games from public.eights_ratings where user_id = p[1]) <> 0 then
    raise exception 'FAIL: a canceled match changed ratings';
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Balanced teams from the vote
  insert into public.eights_matches (number, status, vote_ends_at) overriding system value
  values (999902, 'voting', now() - interval '1 second') returning id into v_e;
  insert into public.eights_players (match_id, user_id) select v_e, unnest(p);
  perform public.eights_advance_due();
  -- Ratings 1300…950 total 9000; an exact 4500 split exists (e.g. 1300+1150+1100+950).
  if (select status || '/' || team_method from public.eights_matches where id = v_e) <> 'live/balanced'
     or (select sum(r2.rating) from public.eights_players ep join public.eights_ratings r2 on r2.user_id = ep.user_id
          where ep.match_id = v_e and ep.team = 'a') <> 4500
     or (select count(*) from public.eights_players where match_id = v_e and team = 'a') <> 4 then
    raise exception 'FAIL: no votes should give live, balanced, even teams';
  end if;
  v_checks := v_checks + 1;

  -- Staff can't name a winner before teams exist, and a staff cancel changes nothing.
  update public.eights_matches set status = 'voting' where id = v_d;
  v_failed := false;
  begin
    perform public.eights_resolve(v_admin, v_d, 'a');
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: staff named a winner of a voting match'; end if;
  v_checks := v_checks + 1;
  perform public.eights_resolve(v_admin, v_e, null);
  if (select status from public.eights_matches where id = v_e) <> 'cancelled'
     or (select rating from public.eights_ratings where user_id = p[8]) <> 950 then
    raise exception 'FAIL: staff cancel';
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Elo after reports
  delete from public.eights_ratings where user_id = any (p);   -- everyone back to the start rating
  insert into public.eights_matches (number, status) overriding system value values (999903, 'live') returning id into v_m1;
  insert into public.eights_matches (number, status) overriding system value values (999904, 'live') returning id into v_m2;
  for i in 1..8 loop
    insert into public.eights_players (match_id, user_id, team) values (v_m1, p[i], case when i <= 4 then 'a' else 'b' end);
    insert into public.eights_players (match_id, user_id, team) values (v_m2, p[i], case when i <= 4 then 'a' else 'b' end);
  end loop;

  -- Match 1: Team A wins, 2 agreeing reports per team. 1000 v 1000, K 48: ±24.
  perform public.eights_report(p[1], v_m1, 'a');
  perform public.eights_report(p[2], v_m1, 'a');
  perform public.eights_report(p[5], v_m1, 'a');
  r := public.eights_report(p[6], v_m1, 'a');
  if r->>'status' <> 'confirmed' then raise exception 'FAIL: 2+2 agreeing reports should confirm: %', r; end if;
  if (select rating from public.eights_ratings where user_id = p[1]) <> 1024
     or (select rating from public.eights_ratings where user_id = p[5]) <> 976
     or (select rating_change from public.eights_players where match_id = v_m1 and user_id = p[4]) <> 24
     or (select rating_before from public.eights_players where match_id = v_m1 and user_id = p[8]) <> 1000 then
    raise exception 'FAIL: first match should be ±24';
  end if;
  v_checks := v_checks + 1;

  -- Match 2: A (1024) beats B (976) again: E = 0.5686, so ±21. All 4 teammates move the same.
  perform public.eights_report(p[1], v_m2, 'a');
  perform public.eights_report(p[2], v_m2, 'a');
  perform public.eights_report(p[5], v_m2, 'a');
  perform public.eights_report(p[6], v_m2, 'a');
  if (select array_agg(distinct rating) from public.eights_ratings where user_id = any (p[1:4])) <> array[1045]
     or (select array_agg(distinct rating) from public.eights_ratings where user_id = any (p[5:8])) <> array[955]
     or (select games from public.eights_ratings where user_id = p[3]) <> 2 then
    raise exception 'FAIL: second match should be ±21 on top';
  end if;
  v_checks := v_checks + 1;

  -- Disagreeing reports dispute a match (winner-only reporting).
  insert into public.eights_matches (number, status) overriding system value values (999905, 'live') returning id into v_e;
  for i in 1..8 loop
    insert into public.eights_players (match_id, user_id, team) values (v_e, p[i], case when i <= 4 then 'a' else 'b' end);
  end loop;
  perform public.eights_report(p[1], v_e, 'a');
  r := public.eights_report(p[5], v_e, 'b');
  if r->>'status' <> 'disputed' or (select games from public.eights_ratings where user_id = p[1]) <> 2 then
    raise exception 'FAIL: disagreeing reports should dispute without touching ratings';
  end if;
  v_checks := v_checks + 1;
  delete from public.eights_matches where id = v_e;

  -- Staff overturn match 1 (B won): replayed, A 976 then beats 1024 → +27: A 1003, B 997.
  perform public.eights_resolve(v_admin, v_m1, 'b');
  if (select array_agg(distinct rating) from public.eights_ratings where user_id = any (p[1:4])) <> array[1003]
     or (select array_agg(distinct rating) from public.eights_ratings where user_id = any (p[5:8])) <> array[997]
     or (select games from public.eights_ratings where user_id = p[1]) <> 2
     or (select rating_before from public.eights_players where match_id = v_m2 and user_id = p[1]) <> 976 then
    raise exception 'FAIL: overturn should replay ratings (A %, B %)',
      (select rating from public.eights_ratings where user_id = p[1]), (select rating from public.eights_ratings where user_id = p[5]);
  end if;
  v_checks := v_checks + 1;
  if not exists (select 1 from public.audit_log where table_name = 'eights_matches' and row_id = v_m1::text and actor_id = v_admin) then
    raise exception 'FAIL: staff overturn not in the audit log';
  end if;
  v_checks := v_checks + 1;

  -- Overturn back: the same ratings as before.
  perform public.eights_resolve(v_admin, v_m1, 'a');
  if (select rating from public.eights_ratings where user_id = p[1]) <> 1045
     or (select rating from public.eights_ratings where user_id = p[8]) <> 955 then
    raise exception 'FAIL: overturning back should restore 1045/955';
  end if;
  v_checks := v_checks + 1;

  -- Staff cancel match 1: only match 2 counts, from 1000 v 1000.
  perform public.eights_resolve(v_admin, v_m1, null);
  if (select rating from public.eights_ratings where user_id = p[1]) <> 1024
     or (select rating from public.eights_ratings where user_id = p[8]) <> 976
     or (select games from public.eights_ratings where user_id = p[1]) <> 1
     or (select rating_change from public.eights_players where match_id = v_m1 and user_id = p[1]) is not null then
    raise exception 'FAIL: canceling a rated match should drop it from every rating';
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Leaderboard by win %
  select ranked into v_failed from public.eights_leaderboard(100) where user_id = p[1];
  if v_failed is distinct from true then raise exception 'FAIL: 1 game should be ranked'; end if;
  v_checks := v_checks + 1;
  -- 4 more games: p1–p4 win 3 of them, p5–p8 win 1. Everyone has 5.
  for i in 1..4 loop
    insert into public.eights_matches (number, status) overriding system value values (999910 + i, 'live') returning id into v_e;
    insert into public.eights_players (match_id, user_id, team)
    select v_e, p[k], case when k <= 4 then 'a' else 'b' end from generate_series(1, 8) k;
    update public.eights_matches set status = 'confirmed', winner = case when i = 4 then 'b' else 'a' end where id = v_e;
  end loop;
  if (select string_agg(round(win_pct)::text || ':' || ranked::text, ',' order by ord)
        from public.eights_leaderboard(100) with ordinality as l(user_id, name, discord_id, wins, losses, played, win_pct, rating, ranked, ord)
       where user_id = any (p)) <> '80:true,80:true,80:true,80:true,20:true,20:true,20:true,20:true' then
    raise exception 'FAIL: leaderboard order (Elo, then win %%)';
  end if;
  v_checks := v_checks + 1;
  if (select rating from public.eights_leaderboard(100) where user_id = p[1])
     <> (select rating from public.eights_ratings where user_id = p[1]) then
    raise exception 'FAIL: leaderboard Elo';
  end if;
  v_checks := v_checks + 1;

  -- The public state carries the leaderboard with Elo and ranked, and never Discord ids.
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  r := public.eights_public_state();
  reset role;
  if not exists (select 1 from jsonb_array_elements(r->'leaderboard') l
                  where l->>'user_id' = p[1]::text and (l->>'ranked')::boolean and (l->>'rating')::int > 0)
     or (r->>'min_games')::int <> 1 or r::text ~ 'discord_id' then
    raise exception 'FAIL: public state leaderboard';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
