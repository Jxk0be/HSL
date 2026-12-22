-- eights_player_card tests (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- The player page's 8s numbers must match the leaderboard's, and Iridescent needs 10+ games.
-- Ratings are set far above any real player so the test players hold the top places.
-- Matches use OVERRIDING SYSTEM VALUE so the test never burns a real 8s match number.
do $test$
declare
  p uuid[] := array(select gen_random_uuid() from generate_series(1, 8));
  v_new uuid := gen_random_uuid();
  v_match uuid;
  x uuid;
  i int;
  g int;
  c record;
  v_bad int;
  v_failed boolean := false;
  v_checks int := 0;
begin
  foreach x in array p || array[v_new] loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', 'd-' || x, 'full_name', 'pc' || left(x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'pc' || left(id::text, 6) || '#1234567'
   where id = any (p || array[v_new]);

  -- 10 confirmed games for everyone except p[1], who sits out the last one (9 games). Team a wins 1–6.
  for g in 1..10 loop
    insert into public.eights_matches (number, status, winner, mode_name, map_name, resolved_at)
    overriding system value
    values (999900 + g, 'confirmed', case when g <= 6 then 'a' else 'b' end, 'Hardpoint', 'Test Map', now())
    returning id into v_match;
    for i in 1..8 loop
      continue when i = 1 and g = 10;
      insert into public.eights_players (match_id, user_id, team) values (v_match, p[i], case when i <= 4 then 'a' else 'b' end);
    end loop;
  end loop;
  -- A match that isn't confirmed never counts.
  insert into public.eights_matches (number, status, mode_name, map_name) overriding system value
  values (999950, 'cancelled', 'Hardpoint', 'Test Map') returning id into v_match;
  insert into public.eights_players (match_id, user_id, team) values (v_match, p[1], 'a'), (v_match, v_new, 'b');
  for i in 1..8 loop
    insert into public.eights_ratings (user_id, rating, games) values (p[i], 91000 - 100 * i, 10)
    on conflict (user_id) do update set rating = excluded.rating, games = excluded.games;
  end loop;

  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  select * into c from public.eights_player_card(p[1]);
  reset role;
  if c.played is distinct from 9 or c.wins <> 6 or c.losses <> 3 or c.win_pct <> 66.7 or c.rating <> 90900 then
    raise exception 'FAIL: record wrong: %', c;
  end if;
  v_checks := v_checks + 1;
  if c.place <> 1 then raise exception 'FAIL: top Elo should be 1st, got %', c.place; end if;
  v_checks := v_checks + 1;
  if c.iridescent_place is not null then raise exception 'FAIL: 9 games can''t hold an Iridescent place'; end if;
  v_checks := v_checks + 1;

  select * into c from public.eights_player_card(p[2]);
  if c.played <> 10 or c.place <> 2 or c.iridescent_place <> 1 then raise exception 'FAIL: second player: %', c; end if;
  v_checks := v_checks + 1;
  select * into c from public.eights_player_card(p[5]);
  if c.place <> 5 or c.iridescent_place <> 4 or c.wins <> 4 then raise exception 'FAIL: fifth player: %', c; end if;
  v_checks := v_checks + 1;

  if exists (select 1 from public.eights_player_card(v_new)) then
    raise exception 'FAIL: no confirmed games should return nothing';
  end if;
  v_checks := v_checks + 1;

  -- Everyone on the leaderboard has the same numbers and place on their card.
  select count(*) into v_bad
    from (select l.*, row_number() over () as ord from public.eights_leaderboard(100) l) l
    left join lateral public.eights_player_card(l.user_id) k on true
   where (k.place, k.rating, k.played, k.wins, k.losses, k.win_pct)
         is distinct from (l.ord::int, l.rating, l.played::int, l.wins::int, l.losses::int, l.win_pct);
  if v_bad > 0 then raise exception 'FAIL: % leaderboard rows differ from their card', v_bad; end if;
  v_checks := v_checks + 1;

  -- The full list carries Discord ids, so only the service role may read it.
  begin
    set local role anon;
    perform 1 from public.eights_standings();
    reset role;
  exception when insufficient_privilege then
    v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL: anon can read eights_standings'; end if;
  v_checks := v_checks + 1;

  -- A banned player is off the leaderboard and everyone below moves up; an expired ban doesn't hide anyone.
  update public.profiles set banned_until = now() + interval '1 day' where id = p[2];
  update public.profiles set banned_until = now() - interval '1 day' where id = p[3];
  if exists (select 1 from public.eights_leaderboard(100) l where l.user_id = p[2])
     or exists (select 1 from jsonb_array_elements(public.eights_public_state()->'leaderboard') l where l->>'user_id' = p[2]::text)
     or exists (select 1 from public.eights_player_card(p[2])) then
    raise exception 'FAIL: a banned player is still on the 8s leaderboard';
  end if;
  v_checks := v_checks + 1;
  select * into c from public.eights_player_card(p[3]);
  if c.place is distinct from 2 or c.iridescent_place is distinct from 1 then
    raise exception 'FAIL: the player below a banned one should move up: %', c;
  end if;
  v_checks := v_checks + 1;
  update public.profiles set banned_until = null where id = p[2];
  select * into c from public.eights_player_card(p[2]);
  if c.place is distinct from 2 then raise exception 'FAIL: a lifted ban should put the player back: %', c; end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
