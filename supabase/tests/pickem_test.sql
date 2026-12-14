-- Pick'em and exclusive calling cards (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array(select gen_random_uuid() from generate_series(1, 12));  -- 1..8 captains, 9 Staff, 10/11/12 fans
  t uuid[] := '{}';
  v_season uuid;
  v_x uuid;
  v_m uuid;
  v_card uuid := gen_random_uuid();
  v_url text := 'https://scyhqkkyuvtdojxyffzj.supabase.co/storage/v1/object/public/calling-cards/';
  v_picks jsonb;
  v_upset jsonb;
  v_checks integer := 0;
  v_msg text;
  r record;
  i integer := 0;
begin
  foreach v_x in array u loop
    i := i + 1;
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (v_x, 'authenticated', 'authenticated', v_x || '@test.hal',
            jsonb_build_object('provider_id', '76' || lpad((floor(random() * 1e15))::bigint::text, 16, '0') || i, 'full_name', 'pk' || left(v_x::text, 6)), now(), now());
  end loop;
  update public.profiles set cod_rank = 'gold', activision_id = 'pk' || left(id::text, 6) || '#1234567', platform = 'xbox' where id = any (u[1:11]);
  insert into public.staff_roles (user_id, role) values (u[9], 'admin');

  update public.seasons set status = 'draft' where status in ('signups', 'regular', 'playoffs');
  insert into public.seasons (name, status, starts_on, regular_weeks, crimson_tiers_required)
  values ('PK ' || gen_random_uuid(), 'signups', current_date - 7, 4, false) returning id into v_season;
  for i in 1 .. 8 loop
    insert into public.teams (season_id, name, tag, captain_id, status)
    values (v_season, 'PK Team ' || i || ' ' || left(gen_random_uuid()::text, 4), 'PK' || i, u[i], 'approved') returning id into v_x;
    t := t || v_x;
  end loop;
  update public.seasons set status = 'regular' where id = v_season;

  ---- Weekly picks
  insert into public.matches (season_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at)
  values (v_season, 2, 'regular', t[1], t[2], now() + interval '1 day', now() + interval '1 day') returning id into v_m;

  set local role anon;
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  begin
    perform public.pickem_pick(v_m, t[1]);
    raise exception 'FAIL: visitor picked';
  exception when insufficient_privilege then null;
  end;
  reset role;

  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.pickem_pick(v_m, t[2]);
  perform public.pickem_pick(v_m, t[1]); -- changed their mind
  begin
    perform public.pickem_pick(v_m, t[3]);
    raise exception 'FAIL: picked a team that isn''t playing';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  begin
    insert into public.pickem_picks (match_id, user_id, team_id) values (v_m, u[11], t[1]);
    raise exception 'FAIL: direct insert';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  perform public.pickem_pick(v_m, t[2]);
  if (select count(*) from public.pickem_picks) <> 1 then raise exception 'FAIL: picks are not private'; end if;
  if exists (select 1 from public.pickem_crowd(v_season)) then raise exception 'FAIL: crowd shown while open'; end if;
  reset role;
  v_checks := v_checks + 5;

  -- Started: closed, and now the crowd shows.
  perform set_config('hal.internal', 'on', true);
  update public.matches set scheduled_at = now() - interval '1 minute', default_at = now() - interval '1 minute' where id = v_m;
  perform set_config('hal.internal', '', true);
  set local role authenticated;
  begin
    perform public.pickem_pick(v_m, t[1]);
    raise exception 'FAIL: picked after the start';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  if (select count(*) from public.pickem_crowd(v_season) where pick = v_m::text and picks = 1) <> 2 then raise exception 'FAIL: crowd after the start'; end if;
  if exists (select 1 from public.pickem_leaderboard(v_season, 'regular')) then raise exception 'FAIL: scored before a result'; end if;
  reset role;
  perform set_config('hal.internal', 'on', true);
  update public.matches set status = 'confirmed', home_series = 2, away_series = 1, winner_team_id = t[1], confirmed_at = now() where id = v_m;
  perform set_config('hal.internal', '', true);
  select * into r from public.pickem_leaderboard(v_season, 'regular', 2) where user_id = u[10];
  if (r.rank, r.points, r.decided) is distinct from (1::bigint, 1, 1) then raise exception 'FAIL: weekly winner %', r; end if;
  select * into r from public.pickem_leaderboard(v_season, 'regular') where user_id = u[11];
  if (r.rank, r.points, r.decided) is distinct from (2::bigint, 0, 1) then raise exception 'FAIL: weekly loser %', r; end if;
  if exists (select 1 from public.pickem_leaderboard(v_season, 'regular', 3)) then raise exception 'FAIL: week filter'; end if;
  v_checks := v_checks + 6;

  -- A match that doesn't count isn't scored.
  perform set_config('hal.internal', 'on', true);
  update public.matches set counted = false where id = v_m;
  perform set_config('hal.internal', '', true);
  if exists (select 1 from public.pickem_leaderboard(v_season, 'regular')) then raise exception 'FAIL: scored an uncounted match'; end if;
  v_checks := v_checks + 1;

  ---- Playoff brackets. The bracket may have built itself when the only match settled; start clean.
  perform set_config('hal.internal', 'on', true);
  delete from public.matches where season_id = v_season and bracket_slot is not null;
  delete from public.playoff_brackets where season_id = v_season;
  insert into public.playoff_brackets (season_id, division_id, seeds, deadlines)
  values (v_season, null, t, jsonb_build_object('start', now() + interval '1 day', 'start_by', now() + interval '25 hours'));
  perform public.playoff_advance(v_season);
  perform set_config('hal.internal', '', true);
  if not public.pickem_bracket_open(v_season) then raise exception 'FAIL: bracket picks not open'; end if;

  -- Favorites everywhere, and the same with seed 4 winning it all.
  v_picks := jsonb_build_object('QF1', t[1], 'QF2', t[4], 'QF3', t[2], 'QF4', t[3], 'SF1', t[1], 'SF2', t[2], 'F', t[1]);
  v_upset := v_picks || jsonb_build_object('SF1', t[4], 'F', t[4]);
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  foreach v_msg in array array['missing', 'wrong side', 'not advanced', 'maps'] loop
    begin
      perform public.pickem_save_bracket(v_season,
        case v_msg when 'missing' then v_picks - 'SF2' when 'wrong side' then v_picks || jsonb_build_object('QF1', t[2])
                   when 'not advanced' then v_picks || jsonb_build_object('F', t[3]) else v_picks end,
        case v_msg when 'maps' then 3 else 6 end);
      raise exception 'FAIL: accepted a bad bracket: %', v_msg;
    exception when raise_exception then
      if sqlerrm like 'FAIL%' then raise; end if;
    end;
  end loop;
  perform public.pickem_save_bracket(v_season, v_upset, 4);
  perform public.pickem_save_bracket(v_season, v_picks || '{"junk": "x"}', 6);
  if (select picks from public.pickem_brackets where season_id = v_season) <> v_picks then raise exception 'FAIL: bracket not stored clean'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  perform public.pickem_save_bracket(v_season, v_picks, 4);
  perform set_config('request.jwt.claims', json_build_object('sub', u[12], 'role', 'authenticated')::text, true);
  perform public.pickem_save_bracket(v_season, v_upset, 7); -- no Activision ID: anyone signed in can play
  if (select count(*) from public.pickem_brackets) <> 1 then raise exception 'FAIL: brackets are not private'; end if;
  if exists (select 1 from public.pickem_leaderboard(v_season, 'playoff') where champion_team_id is not null or final_maps is not null)
     or exists (select 1 from public.pickem_crowd(v_season) where pick like '%F%' and length(pick) < 5) then
    raise exception 'FAIL: picks leaked while open';
  end if;
  reset role;
  v_checks := v_checks + 9;

  -- Admins read every bracket, even while picks are open. Staff don't.
  insert into public.staff_roles (user_id, role) values (u[8], 'owner');
  foreach v_x in array array[u[8], u[9]] loop
    perform set_config('request.jwt.claims', json_build_object('sub', v_x, 'role', 'authenticated')::text, true);
    set local role authenticated;
    if (select count(*) from public.pickem_brackets where season_id = v_season) <> (case v_x when u[8] then 3 else 0 end) then
      raise exception 'FAIL: who reads every bracket';
    end if;
    reset role;
  end loop;
  v_checks := v_checks + 2;

  -- Discord names only for signed-in viewers.
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  set local role anon;
  if (select name from public.pickem_leaderboard(v_season, 'playoff') where user_id = u[12]) <> 'A Discord member' then raise exception 'FAIL: Discord name shown to visitors'; end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_checks := v_checks + 1;

  -- A banned account can't play.
  perform set_config('hal.internal', 'on', true);
  update public.profiles set banned_until = now() + interval '1 day' where id = u[12];
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', json_build_object('sub', u[12], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.pickem_save_bracket(v_season, v_picks, 5);
    raise exception 'FAIL: banned account played';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_checks := v_checks + 1;

  -- The first score closes picks even before the start time: one captain's report, or Staff entering the result.
  foreach v_msg in array array['report', 'staff'] loop
    begin
      select * into r from public.matches where season_id = v_season and bracket_slot = 'QF1';
      if not public.pickem_bracket_open(v_season) then raise exception 'FAIL: closed before any score (%)', v_msg; end if;
      perform set_config('hal.internal', 'on', true);
      if v_msg = 'report' then
        insert into public.report_submissions (match_id, team_id, submitted_by, home_series, away_series) values (r.id, r.home_team_id, u[1], 2, 0);
      else
        update public.matches set status = 'confirmed', winner_team_id = home_team_id, home_series = 2, away_series = 0 where id = r.id;
      end if;
      perform set_config('hal.internal', '', true);
      if public.pickem_bracket_open(v_season) then raise exception 'FAIL: still open after the first score (%)', v_msg; end if;
      perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        perform public.pickem_save_bracket(v_season, v_upset, 7);
        raise exception 'FAIL: saved after the first score (%)', v_msg;
      exception when raise_exception then
        if sqlerrm like 'FAIL%' then raise; end if;
      end;
      raise exception using errcode = 'UNDO1';
    exception when sqlstate 'UNDO1' then null;
    end;
    v_checks := v_checks + 1;
  end loop;
  perform set_config('hal.internal', '', true);
  perform set_config('request.jwt.claims', '', true);

  -- Round 1 starts (the clock alone closes it), then favorites win out: 6 maps in the final.
  perform set_config('hal.internal', 'on', true);
  update public.matches set scheduled_at = now() - interval '1 minute' where season_id = v_season and bracket_slot = 'QF2';
  perform set_config('hal.internal', '', true);
  if public.pickem_bracket_open(v_season) then raise exception 'FAIL: open after round 1 started'; end if;
  if (select picks from public.pickem_crowd(v_season) where pick = 'F' and team_id = t[1]) <> 2 then raise exception 'FAIL: crowd after closing'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.pickem_save_bracket(v_season, v_upset, 7);
    raise exception 'FAIL: saved after closing';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  perform set_config('hal.internal', 'on', true);
  update public.matches m set status = 'confirmed', winner_team_id = (v_picks ->> m.bracket_slot)::uuid, home_series = 2, away_series = 0, confirmed_at = now()
   where season_id = v_season and bracket_slot like 'QF%';
  if exists (select 1 from public.pickem_leaderboard(v_season, 'playoff') where points <> 4 or rank <> 1 or decided <> 4) then raise exception 'FAIL: quarterfinal points'; end if;
  update public.matches m set status = 'confirmed', winner_team_id = (v_picks ->> m.bracket_slot)::uuid, home_series = 3, away_series = 1, confirmed_at = now()
   where season_id = v_season and bracket_slot like 'SF%';
  update public.matches m set status = 'confirmed', winner_team_id = t[1], home_series = 4, away_series = 2, confirmed_at = now()
   where season_id = v_season and bracket_slot = 'F';
  perform set_config('hal.internal', '', true);
  -- u10: 4 + 2×2 + 4 = 12, exact maps. u11: 12 but 2 maps off. u12: 4 + 2 (SF2) = 6.
  if (select array_agg((x.user_id, x.rank, x.points)::text order by x.rank) from public.pickem_leaderboard(v_season, 'playoff') x)
     is distinct from array[(u[10], 1::bigint, 12)::text, (u[11], 2::bigint, 12)::text, (u[12], 3::bigint, 6)::text] then
    raise exception 'FAIL: final board %', (select jsonb_agg(x) from public.pickem_leaderboard(v_season, 'playoff') x);
  end if;
  v_checks := v_checks + 5;

  -- New seeds clear the picks with the bracket.
  perform set_config('hal.internal', 'on', true);
  delete from public.matches where season_id = v_season and bracket_slot is not null;
  perform set_config('hal.internal', '', true);
  delete from public.playoff_brackets where season_id = v_season;
  if exists (select 1 from public.pickem_brackets where season_id = v_season) then raise exception 'FAIL: picks outlived their bracket'; end if;
  v_checks := v_checks + 1;

  ---- Exclusive calling cards
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.calling_cards (id, name, image_url, image_small_url, exclusive, min_level)
  values (v_card, 'PK Prize ' || left(v_card::text, 6), v_url || v_card || '/card-1.webp', v_url || v_card || '/card-1-sm.webp', true, 50);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    insert into public.calling_card_holders (card_id, user_id) values (v_card, u[10]);
    raise exception 'FAIL: player gave themselves the card';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.profiles set calling_card = v_card::text where id = u[10];
    raise exception 'FAIL: equipped without being given it';
  exception when raise_exception then
    if sqlerrm not like '%exclusive%' then raise; end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.calling_card_holders (card_id, user_id) values (v_card, u[10]);
  reset role;
  if (select granted_by from public.calling_card_holders where card_id = v_card) is distinct from u[9] then raise exception 'FAIL: granted_by'; end if;
  if not exists (select 1 from public.audit_log_public where table_name = 'calling_card_holders' and summary like '%calling card PK Prize%for pk%') then
    raise exception 'FAIL: giving the card is not in the audit log';
  end if;
  -- The level (50) doesn't apply to an exclusive card.
  perform set_config('request.jwt.claims', json_build_object('sub', u[10], 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set calling_card = v_card::text where id = u[10];
  delete from public.calling_card_holders;
  if (select count(*) from public.calling_card_holders) <> 1 then raise exception 'FAIL: player cannot see (or deleted) their own'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[11], 'role', 'authenticated')::text, true);
  if exists (select 1 from public.calling_card_holders) then raise exception 'FAIL: holders visible to other players'; end if;
  reset role;
  if (select calling_card from public.profiles where id = u[10]) is distinct from v_card::text then raise exception 'FAIL: holder could not equip'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u[9], 'role', 'authenticated')::text, true);
  set local role authenticated;
  delete from public.calling_card_holders where card_id = v_card and user_id = u[10];
  reset role;
  if (select calling_card from public.profiles where id = u[10]) is not null then raise exception 'FAIL: taken back but still on'; end if;
  v_checks := v_checks + 8;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
