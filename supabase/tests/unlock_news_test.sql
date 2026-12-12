-- Unlock messages (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Achievements given by hand stand in for results: a Legendary pays 1,000 XP here, so levels are easy to reach.
create function pg_temp.ach(p_name text, p_metric text, p_target numeric, p_rarity text)
returns uuid language sql as $$
  insert into public.achievements (name, description, metric, target, rarity) values ('UN ' || p_name, 'Test goal', p_metric, p_target, p_rarity) returning id;
$$;
create function pg_temp.act_as(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
$$;
-- The rows queued for one player since the last call.
create function pg_temp.queued(p_user uuid) returns jsonb language sql as $$
  with d as (delete from public.notifications_outbox where type = 'player_unlocks' and payload ->> 'user_id' = p_user::text returning payload)
  select coalesce(jsonb_agg(payload), '[]') from d;
$$;
create function pg_temp.news(p_user uuid) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform pg_temp.act_as(p_user);
  set local role authenticated;
  v := public.take_unlock_news();
  reset role;
  return v;
end;
$$;

do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 3));  -- u1 player, u2 Admin, u3 player
  x uuid; i int; v jsonb; v_xp int;
  a_hand uuid[]; a_common uuid; a_epic uuid; a_bulk uuid; a_games uuid;
  v_checks int := 0;
begin
  foreach x in array u loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (x, 'authenticated', 'authenticated', x || '@test.hal',
            jsonb_build_object('provider_id', '8' || lpad((floor(random() * 1e15))::bigint::text, 17, '0'), 'full_name', 'un' || left(x::text, 6)), now(), now());
  end loop;
  insert into public.staff_roles (user_id, role) values (u[2], 'owner');
  update public.achievements set active = false;
  update public.xp_rules set points = case key when 'achievement_legendary' then 1000 when 'achievement_epic' then 500 when 'achievement_common' then 100 else points end;
  a_hand := array(select pg_temp.ach('Gift ' || g, 'manual', 1, 'legendary') from generate_series(1, 5) g);
  a_common := pg_temp.ach('Common', 'manual', 1, 'common');
  a_games := pg_temp.ach('Games', 'eights_games', 2, 'epic');
  perform public.progress_refresh();

  -- Nothing yet. Giving by hand right after creating one is news.
  v := pg_temp.news(u[1]);
  if v -> 'achievements' <> '[]' or v ->> 'level' is not null then raise exception 'FAIL: news for a new player: %', v; end if;
  perform pg_temp.act_as(u[2]);
  perform public.admin_grant_achievement(u[1], a_common, 'test');
  if pg_temp.queued(u[1]) <> '[]' then raise exception 'FAIL: a Common unlock was queued for Discord'; end if;
  v := pg_temp.news(u[1]);
  if jsonb_array_length(v -> 'achievements') <> 1 or v #>> '{achievements,0,name}' <> 'UN Common' or (v #>> '{achievements,0,xp}')::int <> 100 then raise exception 'FAIL: common news %', v; end if;
  if jsonb_array_length(pg_temp.news(u[1]) -> 'achievements') <> 0 then raise exception 'FAIL: shown twice'; end if;
  v_checks := v_checks + 4;

  -- Four Legendaries: 4 posts queued, one of them with level 10. One toast's worth of news.
  perform pg_temp.act_as(u[2]);
  for i in 1..4 loop perform public.admin_grant_achievement(u[1], a_hand[i], 'test'); end loop;
  if (select level from public.player_progress where user_id = u[1]) not between 10 and 19 then raise exception 'FAIL: test XP'; end if;
  v := pg_temp.queued(u[1]);
  if jsonb_array_length(v) <> 4 or (select count(*) from jsonb_array_elements(v) e where e ->> 'level' = '10') <> 1
     or v #>> '{0,achievement_ids,0}' is null then raise exception 'FAIL: queued %', v; end if;
  if pg_temp.queued(u[3]) <> '[]' then raise exception 'FAIL: queued for someone else'; end if;
  v := pg_temp.news(u[1]);
  if jsonb_array_length(v -> 'achievements') <> 4 or (v ->> 'level')::int < 10 or (v ->> 'from_level')::int <> 1 then raise exception 'FAIL: level news %', v; end if;
  v_checks := v_checks + 4;

  -- Lost and earned again, level 10 included: never announced or shown a second time.
  perform pg_temp.act_as(u[2]);
  for i in 1..2 loop perform public.admin_revoke_achievement(u[1], a_hand[i], 'test'); end loop;
  if (select level from public.player_progress where user_id = u[1]) >= 10 then raise exception 'FAIL: the level should drop'; end if;
  for i in 1..2 loop perform public.admin_grant_achievement(u[1], a_hand[i], 'test'); end loop;
  if pg_temp.queued(u[1]) <> '[]' then raise exception 'FAIL: announced twice'; end if;
  v := pg_temp.news(u[1]);
  if v -> 'achievements' <> '[]' or v ->> 'level' is not null then raise exception 'FAIL: shown again %', v; end if;
  v_checks := v_checks + 2;

  -- A new XP value moves levels quietly; a level waiting to be shown still is.
  perform pg_temp.act_as(u[2]);
  perform public.admin_grant_achievement(u[3], a_hand[1], 'test');
  perform pg_temp.queued(u[3]);
  select level into i from public.player_progress where user_id = u[1];
  perform pg_temp.act_as(u[2]);
  perform public.admin_set_xp_rule('achievement_legendary', 10000);
  if (select level from public.player_progress where user_id = u[1]) <= i then raise exception 'FAIL: the new value did nothing'; end if;
  if pg_temp.queued(u[1]) <> '[]' or pg_temp.queued(u[3]) <> '[]' then raise exception 'FAIL: a new XP value was announced'; end if;
  if pg_temp.news(u[1]) ->> 'level' is not null then raise exception 'FAIL: a new XP value was shown'; end if;
  v := pg_temp.news(u[3]);
  if v ->> 'level' is null or jsonb_array_length(v -> 'achievements') <> 1 then raise exception 'FAIL: earned news was lost %', v; end if;
  v_checks := v_checks + 4;
  perform pg_temp.act_as(u[2]);
  perform public.admin_set_xp_rule('achievement_legendary', 1000);

  -- A real unlock (2 games of 8s) is news.
  perform set_config('request.jwt.claims', '', true);
  for i in 1..2 loop
    insert into public.eights_matches (number, status, winner, mode_name, map_name, resolved_at) overriding system value
    values (999800 + i, 'confirmed', 'a', 'Hardpoint', 'Test Map', now()) returning id into x;
    insert into public.eights_players (match_id, user_id, team) values (x, u[3], 'a');
    update public.eights_matches set rated_at = now() where id = x;
  end loop;
  perform public.progress_refresh();
  v := pg_temp.queued(u[3]);
  if jsonb_array_length(v) <> 1 or v #>> '{0,achievement_ids,0}' <> a_games::text then raise exception 'FAIL: earned unlock %', v; end if;

  -- A new achievement people already meet: they get it, nobody is told. The same when one comes back or
  -- changes rarity.
  perform pg_temp.news(u[3]);
  perform set_config('request.jwt.claims', '', true);
  a_bulk := pg_temp.ach('Bulk', 'eights_wins', 2, 'legendary');
  perform public.progress_refresh();
  if not exists (select 1 from public.player_achievements where user_id = u[3] and achievement_id = a_bulk and unlocked_at is not null) then raise exception 'FAIL: not unlocked'; end if;
  v := pg_temp.news(u[3]);
  if pg_temp.queued(u[3]) <> '[]' or v -> 'achievements' <> '[]' or v ->> 'level' is not null then raise exception 'FAIL: a new achievement is news %', v; end if;
  perform set_config('request.jwt.claims', '', true);
  a_epic := pg_temp.ach('Back', 'eights_games', 1, 'epic');
  update public.achievements set active = false where id = a_epic;
  perform public.progress_refresh();
  update public.achievements set active = true where id = a_epic;
  update public.achievements set rarity = 'legendary' where id = a_common;
  perform public.progress_refresh();
  if not exists (select 1 from public.player_achievements where user_id = u[3] and achievement_id = a_epic and unlocked_at is not null) then raise exception 'FAIL: not unlocked after coming back'; end if;
  v := pg_temp.news(u[3]);
  if pg_temp.queued(u[3]) <> '[]' or v -> 'achievements' <> '[]' or v ->> 'level' is not null then raise exception 'FAIL: coming back is news %', v; end if;
  v := pg_temp.news(u[1]);
  if pg_temp.queued(u[1]) <> '[]' or v ->> 'level' is not null then raise exception 'FAIL: a rarity change is news %', v; end if;
  if exists (select 1 from public.achievements where backfilled_at is null) then raise exception 'FAIL: still waiting for a full pass'; end if;
  v_checks := v_checks + 5;

  -- Visitors can't call it, and nobody can read what was announced.
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  begin
    set local role anon;
    perform public.take_unlock_news();
    raise exception 'FAIL: anon took news';
  exception when insufficient_privilege then null;
  end;
  perform pg_temp.act_as(u[1]);
  begin
    set local role authenticated;
    perform announced_at from public.player_achievements limit 1;
    raise exception 'FAIL: announced_at is readable';
  exception when insufficient_privilege then null;
  end;
  reset role;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end
$test$;
