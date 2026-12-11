-- 8s Best of 1 / Best of 3 vote (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Covers: the Bo3 mode order and lineup, the format tally, the mode vote refused before Bo1 wins,
-- Bo3 going straight to teams with 3 maps, Bo1 opening the mode stage, a timed-out format vote,
-- the fallback when a Bo3 mode has no maps, and the public state. Matches use OVERRIDING SYSTEM
-- VALUE so the test never burns a real 8s match number.
do $test$
declare
  p uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
                    gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  x uuid;
  i int;
  v_checks int := 0;
  v_m uuid;
  v_mode uuid;
  v_lineup jsonb;
  r jsonb;
  v_failed boolean;
begin
  foreach x in array p loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'bo' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'bo' || left(id::text, 6) || '#1234567'
   where id = any (p);

  -- A known pool: every series mode active with at least one active map.
  if not public.eights_bo3_available() then
    raise exception 'FAIL: this test needs Hardpoint, S&D and Hijack with active maps';
  end if;

  ---------------------------------------------------------------- Mode order and lineup
  if public.eights_bo3_slots() <> array[1, 3, 2]::smallint[] then raise exception 'FAIL: Bo3 slots'; end if;
  if (select array_agg(g.series_slot order by b.number) from public.eights_bo3_modes() b
        join public.game_modes g on g.id = b.id) <> array[1, 3, 2]::smallint[] then
    raise exception 'FAIL: Bo3 modes not in HP → S&D → Hijack order';
  end if;
  v_checks := v_checks + 1;
  for i in 1..10 loop
    v_lineup := public.eights_bo3_lineup();
    if jsonb_array_length(v_lineup) <> 3
       or exists (
         select 1 from jsonb_array_elements(v_lineup) l
          where not exists (select 1 from public.map_modes mm
                             where mm.mode_id = (l->>'mode_id')::uuid and mm.map_id = (l->>'map_id')::uuid)
       )
       or (select array_agg((l->>'number')::int order by (l->>'number')::int) from jsonb_array_elements(v_lineup) l) <> array[1, 2, 3] then
      raise exception 'FAIL: bad Bo3 lineup %', v_lineup;
    end if;
  end loop;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Format tally, mode vote locked
  insert into public.eights_matches (number, status, vote_ends_at, vote_stage) overriding system value
  values (999911, 'voting', now() + interval '30 seconds', 'format') returning id into v_m;
  insert into public.eights_players (match_id, user_id) select v_m, unnest(p);

  if public.eights_vote_format(v_m) <> 1 then raise exception 'FAIL: no format votes should be Bo1'; end if;
  for i in 1..4 loop perform public.eights_format_vote(p[i], v_m, 3); end loop;
  for i in 5..8 loop perform public.eights_format_vote(p[i], v_m, 1); end loop;
  if public.eights_vote_format(v_m) <> 1 then raise exception 'FAIL: a 4–4 tie should be Bo1'; end if;
  v_checks := v_checks + 1;

  select id into v_mode from public.eights_vote_modes() limit 1;
  v_failed := false;
  begin
    perform public.eights_vote(p[1], v_m, v_mode);
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: a mode vote was accepted before the format was decided'; end if;
  v_checks := v_checks + 1;
  v_failed := false;
  begin
    perform public.eights_format_vote(p[1], v_m, 5);
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: Best of 5 was accepted'; end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Bo3 wins: teams and 3 maps, no mode vote
  perform public.eights_format_vote(p[5], v_m, 3);
  for i in 1..7 loop
    r := public.eights_team_vote(p[i], v_m, 'random');
  end loop;
  if r->>'status' <> 'voted' then raise exception 'FAIL: closed before all 8 voted on teams: %', r; end if;
  r := public.eights_team_vote(p[8], v_m, 'random');
  if r->>'status' <> 'closed' or r->>'match_status' <> 'live' then raise exception 'FAIL: Bo3 vote did not close live: %', r; end if;
  if (select best_of <> 3 or jsonb_array_length(maps) <> 3 or mode_name is not null or team_method <> 'random'
        or vote_stage <> 'format' from public.eights_matches where id = v_m)
     or (select count(*) from public.eights_players where match_id = v_m and team = 'a') <> 4 then
    raise exception 'FAIL: Bo3 match not set up: %', (select row_to_json(m) from public.eights_matches m where id = v_m);
  end if;
  v_checks := v_checks + 1;

  -- The public state shows the format and the lineup (map names only, no ids).
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  r := public.eights_public_state();
  reset role;
  if not exists (select 1 from jsonb_array_elements(r->'live') l
                  where l->>'id' = v_m::text and (l->>'best_of')::int = 3 and jsonb_array_length(l->'maps') = 3
                    and not (l->'maps'->0 ? 'map_id'))
     or jsonb_array_length(r->'bo3_modes') <> 3 then
    raise exception 'FAIL: public state for a Bo3 match';
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Bo1 wins: the mode stage opens
  delete from public.eights_matches where id = v_m;
  insert into public.eights_matches (number, status, vote_ends_at, vote_stage) overriding system value
  values (999912, 'voting', now() + interval '30 seconds', 'format') returning id into v_m;
  insert into public.eights_players (match_id, user_id) select v_m, unnest(p);
  for i in 1..8 loop
    perform public.eights_team_vote(p[i], v_m, 'balanced');
    r := public.eights_format_vote(p[i], v_m, case when i <= 5 then 1 else 3 end);
  end loop;
  if r->>'status' <> 'closed' or r->>'match_status' <> 'voting' or r->>'vote_stage' <> 'mode' then
    raise exception 'FAIL: Bo1 should open the mode stage: %', r;
  end if;
  if (select best_of <> 1 or vote_ends_at <= now() or jsonb_array_length(maps) <> 0
        from public.eights_matches where id = v_m)
     or exists (select 1 from public.eights_players where match_id = v_m and team is not null) then
    raise exception 'FAIL: Bo1 mode stage set up wrong';
  end if;
  v_checks := v_checks + 1;
  v_failed := false;
  begin
    perform public.eights_format_vote(p[1], v_m, 3);
  exception when sqlstate 'P0001' then v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: a format vote was accepted in the mode stage'; end if;
  v_checks := v_checks + 1;
  for i in 1..8 loop
    r := public.eights_vote(p[i], v_m, v_mode);
  end loop;
  if r->>'status' <> 'closed' or r->>'match_status' <> 'live'
     or (select mode_id <> v_mode or map_name is null or team_method <> 'balanced' from public.eights_matches where id = v_m) then
    raise exception 'FAIL: Bo1 mode vote did not set the mode and map: %', r;
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- Timed out with no votes → Bo1 mode stage
  insert into public.eights_matches (number, status, vote_ends_at, vote_stage) overriding system value
  values (999913, 'voting', now() - interval '1 second', 'format') returning id into v_m;
  insert into public.eights_players (match_id, user_id) select v_m, unnest(p);
  if not (v_m = any (public.eights_advance_due())) then raise exception 'FAIL: advance_due skipped the format stage'; end if;
  if (select status || '/' || vote_stage || '/' || best_of from public.eights_matches where id = v_m) <> 'voting/mode/1' then
    raise exception 'FAIL: timed-out format vote should open the Bo1 mode stage';
  end if;
  update public.eights_matches set vote_ends_at = now() - interval '1 second' where id = v_m;
  perform public.eights_advance_due();
  if (select status from public.eights_matches where id = v_m) <> 'live' then
    raise exception 'FAIL: timed-out mode stage should go live';
  end if;
  v_checks := v_checks + 1;

  ---------------------------------------------------------------- A Bo3 mode with no maps: Bo1 instead
  update public.game_modes set active = false where series_slot = 2;
  if public.eights_bo3_available() or public.eights_bo3_lineup() is not null then
    raise exception 'FAIL: Bo3 should be unavailable without Hijack';
  end if;
  insert into public.eights_matches (number, status, vote_ends_at, vote_stage) overriding system value
  values (999914, 'voting', now() + interval '30 seconds', 'format') returning id into v_m;
  insert into public.eights_players (match_id, user_id) select v_m, unnest(p);
  for i in 1..8 loop perform public.eights_format_vote(p[i], v_m, 3); end loop;
  for i in 1..8 loop r := public.eights_team_vote(p[i], v_m, 'random'); end loop;
  if (select status || '/' || vote_stage || '/' || best_of from public.eights_matches where id = v_m) <> 'voting/mode/1' then
    raise exception 'FAIL: Bo3 without its modes should fall back to Bo1';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
