-- Rounds 1 and 2 of the playoffs can be scheduled by the two teams (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- The default time stands until the other captain accepts a proposal; 6 PM ET on the playoff day is
-- the latest they can agree on; the final can't be moved; pick'em closes at the first quarterfinal;
-- moving the playoff night keeps agreed times; a semifinal whose teams change starts over.
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 9));  -- 1..8 captains, 9 Admin
  t uuid[] := '{}';
  v_season uuid;
  v_start timestamptz;
  v_by timestamptz;
  v_early timestamptz;
  v_limit timestamptz;  -- 6 PM ET on the playoff day
  v_p uuid;
  v_p2 uuid;
  v_checks integer := 0;
  q1 public.matches;
  q2 public.matches;
  x public.matches;
  i integer;
  v_x uuid;
begin
  foreach v_x in array u loop
    i := coalesce(i, 0) + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_x, 'authenticated', 'authenticated', v_x || '@test.hal',
            jsonb_build_object('provider_id', '77' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'r1' || left(v_x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'r1' || left(id::text, 6) || '#1234567', platform = 'xbox' where id = any (u);
  insert into public.staff_roles (user_id, role) values (u[9], 'owner');

  -- A fresh season of its own. The playoff night is next week's Saturday, so its Monday is still ahead or today.
  update public.seasons set status = 'draft' where status in ('signups', 'regular', 'playoffs');
  insert into public.seasons (name, status, starts_on) values ('R1 ' || gen_random_uuid(), 'signups', current_date - 30) returning id into v_season;
  for i in 1 .. 8 loop
    insert into public.teams (season_id, name, tag, captain_id, status)
    values (v_season, 'R1 Seed ' || i || ' ' || left(gen_random_uuid()::text, 4), 'RO' || i, u[i], 'approved') returning id into v_x;
    t := t || v_x;
  end loop;
  update public.seasons set status = 'playoffs' where id = v_season;
  v_start := ((date_trunc('week', now() at time zone 'America/New_York')::date + 12)::timestamp + time '20:30') at time zone 'America/New_York';
  v_by := v_start + interval '90 minutes';
  v_early := v_start - interval '2 days';
  v_limit := v_start - interval '150 minutes';

  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.playoff_generate(v_season, t, jsonb_build_object('start', v_start, 'start_by', v_by));
  reset role;
  select * into q1 from public.matches where season_id = v_season and bracket_slot = 'QF1';
  select * into q2 from public.matches where season_id = v_season and bracket_slot = 'QF2';

  -- 1. It starts at the default time with 6 PM that day as its limit, and the bot offers it.
  if q1.time_tbd or q1.scheduled_at <> v_start or q1.play_by is distinct from v_limit then raise exception 'FAIL: quarterfinal times'; end if;
  if (select count(*) from public.schedulable_matches_for(u[1]) where match_id = q1.id and stage = 'playoff') <> 1 then
    raise exception 'FAIL: /schedule does not offer the quarterfinal';
  end if;
  v_checks := v_checks + 2;

  -- 2. A captain proposes on the site; the time doesn't change yet and they can't accept their own.
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  v_p := public.match_propose_time(q1.id, v_early);
  reset role;
  if (select scheduled_at from public.matches where id = q1.id) <> v_start then raise exception 'FAIL: a proposal moved the match'; end if;
  begin
    perform public.match_respond_time_as(u[1], v_p, true);
    raise exception 'FAIL: accepted their own proposal';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.match_propose_time_as(u[2], q1.id, v_early);
    raise exception 'FAIL: another team''s captain proposed a time';
  exception when insufficient_privilege then null;
  end;
  v_checks := v_checks + 3;

  -- 3. Declining keeps the default time; accepting (the bot's function) sets the new one.
  perform public.match_respond_time_as(u[8], v_p, false);
  if (select scheduled_at from public.matches where id = q1.id) <> v_start then raise exception 'FAIL: a decline moved the match'; end if;
  v_p2 := public.match_propose_time_as(u[8], q1.id, v_early);
  perform public.match_respond_time_as(u[1], v_p2, true);
  if not exists (select 1 from public.matches where id = q1.id and scheduled_at = v_early and default_at = v_start and not time_tbd and status = 'scheduled') then
    raise exception 'FAIL: the accepted time was not set';
  end if;
  v_checks := v_checks + 2;

  -- 4. Up to 6 PM on the playoff day, not after it (not even the night's own start); not before that week's Monday; no reschedule requests.
  begin
    perform public.match_propose_time_as(u[4], q2.id, v_limit + interval '15 minutes');
    raise exception 'FAIL: a time after 6 PM was accepted';
  exception when raise_exception then
    if sqlerrm not like 'The latest start teams can agree on in the playoffs is Sat %, 6:00 PM ET%' then raise; end if;
  end;
  begin
    perform public.match_propose_time_as(u[4], q2.id, v_start - interval '6 days');
    raise exception 'FAIL: a time before the playoff week was accepted';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  perform public.match_respond_time_as(u[5], public.match_propose_time_as(u[4], q2.id, v_limit), true);
  if (select scheduled_at from public.matches where id = q2.id) <> v_limit then raise exception 'FAIL: 6 PM itself was refused'; end if;
  v_checks := v_checks + 3;

  -- 5. Moving the night: agreed times stay, the rest move with it, and the limit stays 6 PM that day.
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.admin_set_playoff_night(v_season, v_start - interval '1 hour', v_by - interval '1 hour');
  reset role;
  if (select string_agg(bracket_slot || case when scheduled_at = v_early then ' early' when scheduled_at = v_limit then ' six' when scheduled_at = v_start - interval '1 hour' then ' night' else ' ?' end, ',' order by bracket_slot)
        from public.matches where season_id = v_season and bracket_slot like 'QF%') <> 'QF1 early,QF2 six,QF3 night,QF4 night' then
    raise exception 'FAIL: moving the night %', (select string_agg(bracket_slot || ' ' || scheduled_at, ',') from public.matches where season_id = v_season);
  end if;
  if exists (select 1 from public.matches where season_id = v_season and bracket_slot like 'QF%' and (play_by <> v_limit or default_at <> v_start - interval '1 hour')) then
    raise exception 'FAIL: the new limit was not set';
  end if;
  v_checks := v_checks + 2;

  -- 6. Pick'em follows the first quarterfinal, not the night.
  if not public.pickem_bracket_open(v_season) then raise exception 'FAIL: pick''em closed too soon'; end if;
  perform set_config('hal.internal', 'on', true);
  update public.matches set scheduled_at = now() - interval '1 minute' where id = q1.id;
  if public.pickem_bracket_open(v_season) then raise exception 'FAIL: pick''em open after the first quarterfinal started'; end if;
  v_checks := v_checks + 2;

  -- 7. The semifinal waits for the night unless its two teams agree on another time, up to the same limit.
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where id in (q1.id, q2.id);
  perform set_config('hal.internal', '', true);
  select * into x from public.matches where season_id = v_season and bracket_slot = 'SF1' and status <> 'cancelled';
  if x.scheduled_at <> v_start - interval '1 hour' or x.play_by is distinct from v_limit or x.time_tbd then raise exception 'FAIL: semifinal time %', x.scheduled_at; end if;
  if (select count(*) from public.schedulable_matches_for(u[1]) where match_id = x.id) <> 1 then raise exception 'FAIL: /schedule does not offer the semifinal'; end if;
  begin
    perform public.match_propose_time_as(u[1], x.id, v_limit + interval '15 minutes');
    raise exception 'FAIL: a semifinal after 6 PM was accepted';
  exception when raise_exception then
    if sqlerrm not like 'The latest start teams can agree on%' then raise; end if;
  end;
  perform public.match_respond_time_as(u[4], public.match_propose_time_as(u[1], x.id, v_early + interval '1 day'), true);
  if (select scheduled_at from public.matches where id = x.id) <> v_early + interval '1 day' then raise exception 'FAIL: the semifinal time was not set'; end if;
  v_checks := v_checks + 4;

  -- 8. An overturned quarterfinal changes the pair: the agreed time and any proposal go with the old one.
  v_p := public.match_propose_time_as(u[1], x.id, v_limit - interval '3 hours');
  perform set_config('hal.internal', 'on', true);
  update public.matches set winner_team_id = away_team_id, home_series = 0, away_series = 2 where id = q1.id;
  perform set_config('hal.internal', '', true);
  select * into x from public.matches where id = x.id;
  if not (t[8] in (x.home_team_id, x.away_team_id)) or x.scheduled_at <> x.default_at then raise exception 'FAIL: the new pair kept the old time'; end if;
  if (select status from public.match_time_proposals where id = v_p) = 'pending' then raise exception 'FAIL: the old pair''s proposal is still open'; end if;
  v_checks := v_checks + 2;

  -- 9. The final can't be moved.
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot in ('QF3', 'QF4');
  update public.matches set status = 'confirmed', home_series = 3, away_series = 0, winner_team_id = home_team_id, confirmed_at = now()
   where season_id = v_season and bracket_slot like 'SF%' and status <> 'cancelled';
  perform set_config('hal.internal', '', true);
  select * into x from public.matches where season_id = v_season and bracket_slot = 'F' and status <> 'cancelled';
  if x.id is null or x.play_by is not null then raise exception 'FAIL: the final'; end if;
  begin
    perform public.match_propose_time_as(u[array_position(t, x.home_team_id)], x.id, v_early);
    raise exception 'FAIL: the final was moved';
  exception when raise_exception then
    if sqlerrm not like 'The teams can''t pick a time for this playoff match%' then raise; end if;
  end;
  v_checks := v_checks + 2;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
