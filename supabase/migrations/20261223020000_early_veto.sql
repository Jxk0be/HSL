-- The map veto opens early (match week plan, part 3; owner, Dec 22, 2026). Only in matches with schedule_by
-- (regular season from Season 2 on): there it opens as soon as the match has a time, days ahead, and has no
-- clock per turn. Each team's turn time is counted instead. At the cutoff (8 hours before the match) the team
-- that used more loses its turns: the other captain picks every map and side that's left. What's still open
-- 30 minutes before the match is random. Preseason and playoff vetoes keep starting at check-in with a short
-- clock per turn. Best-of-5 matches outside the playoffs get the CDL order, where Hijack's map is the last one
-- left after two bans.

-- ---- 1. Data --------------------------------------------------------------------------------
alter table public.map_vetoes
  -- Set = an early veto. The stalling team loses control here.
  add column cutoff_at timestamptz,
  -- What's still open here is chosen at random.
  add column random_at timestamptz,
  -- Whole seconds each team has spent on its turns, without the turn that's running.
  add column home_seconds integer not null default 0,
  add column away_seconds integer not null default 0,
  -- Since when the current turn counts (null: paused, finished or not an early veto).
  add column turn_started_at timestamptz,
  -- The team that chooses everything since the cutoff.
  add column control_team_id uuid,
  add constraint map_vetoes_early_check check ((cutoff_at is null) = (random_at is null));

-- 'last': the only map left in its mode, chosen by nobody. 'control': the cutoff passed, team_id chooses from here.
alter table public.map_veto_steps drop constraint map_veto_steps_action_check;
alter table public.map_veto_steps add constraint map_veto_steps_action_check
  check (action in ('choose', 'ban', 'pick', 'side', 'last', 'control'));
alter table public.map_veto_steps alter column team_id drop not null;
alter table public.map_veto_steps add constraint map_veto_steps_team_check check (team_id is not null or action = 'last');

alter table public.veto_templates drop constraint veto_templates_key_check;
alter table public.veto_templates add constraint veto_templates_key_check
  check (key in ('bo3_regular', 'bo3_quarterfinal', 'bo5', 'bo5_regular', 'bo7'));

create or replace function public.veto_mode_order(p_key text)
returns smallint[] language sql immutable set search_path = '' as $$
  select case p_key
    when 'bo3_regular' then array[1, 2, 3]
    when 'bo3_quarterfinal' then array[1, 3, 2]
    when 'bo5' then array[1, 3, 2, 1, 3]
    when 'bo5_regular' then array[1, 3, 2, 1, 3]
    when 'bo7' then array[1, 3, 2, 1, 3, 2, 3]
  end::smallint[];
$$;

insert into public.veto_templates (key, steps) values
('bo5_regular', '[
  {"team":"A","action":"ban","slot":1},{"team":"B","action":"ban","slot":1},{"team":"A","action":"pick","map":1},{"team":"B","action":"side","map":1},{"team":"B","action":"pick","map":4},{"team":"A","action":"side","map":4},
  {"team":"B","action":"ban","slot":3},{"team":"A","action":"ban","slot":3},{"team":"B","action":"pick","map":2},{"team":"A","action":"side","map":2},{"team":"A","action":"pick","map":5},{"team":"B","action":"side","map":5},
  {"team":"A","action":"ban","slot":2},{"team":"B","action":"ban","slot":2},{"action":"last","map":3},{"team":"B","action":"side","map":3}]');

create or replace function public.veto_template_for(p_match public.matches)
returns text language sql immutable set search_path = '' as $$
  select case when p_match.best_of = 7 then 'bo7'
              when p_match.best_of = 5 and p_match.stage = 'playoff' then 'bo5'
              when p_match.best_of = 5 then 'bo5_regular'
              when p_match.bracket_slot like 'QF%' then 'bo3_quarterfinal'
              else 'bo3_regular' end;
$$;

-- ---- 2. Orders ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.veto_template_problem(p_key text, p_steps jsonb)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order smallint[] := public.veto_mode_order(p_key);
  v_step jsonb;
  v_i integer := 0;
  v_n integer;
  v_team text;
  v_pickers text[] := array_fill(null::text, array[7]);
  v_sides boolean[] := array_fill(false, array[7]);
  v_used integer[] := array[0, 0, 0];
  -- Modes whose last map is set by itself: nothing may come after it, and nothing may be left over.
  v_last boolean[] := array[false, false, false];
  v_slot integer;
  v_pool integer;
begin
  if v_order is null then return 'Unknown series format'; end if;
  if p_steps is null or jsonb_typeof(p_steps) <> 'array' or jsonb_array_length(p_steps) = 0 then return 'The order has no turns'; end if;
  if jsonb_array_length(p_steps) > 40 then return 'The order has too many turns'; end if;
  for v_step in select x from jsonb_array_elements(p_steps) with ordinality t(x, n) order by n loop
    v_i := v_i + 1;
    if v_step ->> 'action' = 'last' then
      if coalesce(v_step ->> 'map', '') !~ '^[1-7]$' or (v_step ->> 'map')::integer > cardinality(v_order) then
        return format('Turn %s: choose a map number', v_i);
      end if;
      v_n := (v_step ->> 'map')::integer;
      if v_pickers[v_n] is not null then return format('Map %s is picked twice', v_n); end if;
      if v_last[v_order[v_n]] then return format('Turn %s: that mode''s last map is already set', v_i); end if;
      v_pickers[v_n] := 'last';
      v_used[v_order[v_n]] := v_used[v_order[v_n]] + 1;
      v_last[v_order[v_n]] := true;
      continue;
    end if;
    v_team := v_step ->> 'team';
    if v_team is null or v_team not in ('A', 'B') then return format('Turn %s: choose Team A or Team B', v_i); end if;
    if v_step ->> 'action' = 'ban' then
      if coalesce(v_step ->> 'slot', '') !~ '^[1-3]$' then return format('Turn %s: choose a mode', v_i); end if;
      v_slot := (v_step ->> 'slot')::integer;
      if not v_slot = any (v_order) then return format('Turn %s: that mode isn''t played in this format', v_i); end if;
      if v_last[v_slot] then return format('Turn %s: that mode''s last map is already set', v_i); end if;
      v_used[v_slot] := v_used[v_slot] + 1;
    elsif v_step ->> 'action' in ('pick', 'side') then
      if coalesce(v_step ->> 'map', '') !~ '^[1-7]$' or (v_step ->> 'map')::integer > cardinality(v_order) then
        return format('Turn %s: choose a map number', v_i);
      end if;
      v_n := (v_step ->> 'map')::integer;
      if v_step ->> 'action' = 'pick' then
        if v_pickers[v_n] is not null then return format('Map %s is picked twice', v_n); end if;
        if v_last[v_order[v_n]] then return format('Turn %s: that mode''s last map is already set', v_i); end if;
        v_pickers[v_n] := v_team;
        v_used[v_order[v_n]] := v_used[v_order[v_n]] + 1;
      else
        if v_pickers[v_n] is null then return format('Turn %s: the side on map %s comes before the map is picked', v_i, v_n); end if;
        if v_sides[v_n] then return format('The side on map %s is chosen twice', v_n); end if;
        if v_pickers[v_n] = v_team then return format('Map %s: the team that didn''t pick it chooses the side', v_n); end if;
        v_sides[v_n] := true;
      end if;
    else
      return format('Turn %s: choose ban, pick or side', v_i);
    end if;
  end loop;
  for v_n in 1 .. cardinality(v_order) loop
    if v_pickers[v_n] is null then return format('Nobody picks map %s', v_n); end if;
    if not v_sides[v_n] then return format('Nobody chooses the side on map %s', v_n); end if;
  end loop;
  for v_slot in 1 .. 3 loop
    continue when v_used[v_slot] = 0;
    if not exists (select 1 from public.game_modes where active and series_slot = v_slot) then
      return format('No active mode is set as series map %s', v_slot);
    end if;
    select count(*) into v_pool
      from public.map_modes mm
      join public.maps mp on mp.id = mm.map_id and mp.active
      join public.game_modes g on g.id = mm.mode_id and g.active and g.series_slot = v_slot
     where mm.in_veto_pool;
    if v_pool < v_used[v_slot] then
      return format('%s needs %s maps in the veto pool and has %s',
                    (select name from public.game_modes where active and series_slot = v_slot), v_used[v_slot], v_pool);
    end if;
    if v_last[v_slot] and v_pool > v_used[v_slot] then
      return format('%s needs exactly %s maps in the veto pool and has %s, because its last map is the one left over',
                    (select name from public.game_modes where active and series_slot = v_slot), v_used[v_slot], v_pool);
    end if;
  end loop;
  return null;
end;
$function$;

-- ---- 3. Engine ------------------------------------------------------------------------------
-- The two deadlines of an early veto whose time was set at p_set: 8 hours and 30 minutes before the match,
-- or halfway between p_set and the match when that comes later.
create function public.veto_deadlines(p_at timestamptz, p_set timestamptz, out cutoff_at timestamptz, out random_at timestamptz)
language sql immutable set search_path = '' as $$
  select least(greatest(p_at - interval '8 hours', p_set + (p_at - p_set) / 2), greatest(p_at - interval '30 minutes', p_set + (p_at - p_set) / 2)),
         greatest(p_at - interval '30 minutes', p_set + (p_at - p_set) / 2);
$$;

create or replace function public.veto_turn_team(v public.map_vetoes)
returns uuid language sql immutable set search_path = '' as $$
  select case
    when v.status <> 'running' then null
    when v.control_team_id is not null then v.control_team_id
    when v.position = 0 then v.chooser_team_id
    when (v.steps -> (v.position - 1) ->> 'team') = 'A' then v.team_a_id
    when v.team_a_id = v.home_team_id then v.away_team_id
    else v.home_team_id
  end;
$$;

-- Seconds of the running turn that count against this team.
create function public.veto_turn_seconds(v public.map_vetoes, p_team_id uuid)
returns integer language sql stable set search_path = '' as $$
  select case when v.turn_started_at is not null and v.control_team_id is null and public.veto_turn_team(v) = p_team_id
              then greatest(0, round(extract(epoch from now() - v.turn_started_at)))::integer else 0 end;
$$;

create or replace function public.veto_build_lineup(p_match_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'number', p.map_number, 'mode_id', p.mode_id, 'mode', v.steps -> (p.position - 1) ->> 'mode',
           'map_id', p.map_id, 'map', p.value, 'picked_by', p.team_id,
           'team1_id', case when s.value = '1' then s.team_id
                            when s.value = '2' then case when s.team_id = v.home_team_id then v.away_team_id else v.home_team_id end
                       end) order by p.map_number), '[]'::jsonb)
    from public.map_veto_steps p
    join public.map_vetoes v on v.match_id = p.match_id
    left join public.map_veto_steps s on s.match_id = p.match_id and s.action = 'side' and s.map_number = p.map_number
   where p.match_id = p_match_id and p.action in ('pick', 'last');
$$;

create or replace function public.veto_start(p_match_id uuid, p_manual boolean default false)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  m public.matches;
  t public.veto_templates;
  v_order smallint[];
  v_chooser uuid;
  v_cutoff timestamptz;
  v_random timestamptz;
  v_early boolean;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found or exists (select 1 from public.map_vetoes where match_id = p_match_id)
     or public.veto_problem(p_match_id) is not null then
    return false;
  end if;
  select * into t from public.veto_templates where key = public.veto_template_for(m);
  v_order := public.veto_mode_order(t.key);
  -- Playoffs: the home team is the higher seed. Early vetoes: the better place in the standings, once both
  -- teams have played. Otherwise a coin flip.
  if m.stage = 'playoff' then
    v_chooser := m.home_team_id;
  elsif m.schedule_by is not null then
    select (array_agg(s.team_id order by s.rank))[1] into v_chooser
      from public.division_standings(m.season_id, m.division_id) s
     where s.team_id in (m.home_team_id, m.away_team_id) and s.played > 0
    having count(*) = 2;
  end if;
  -- Staff starting one over in the last hour, or later, want it played now: a clock per turn.
  v_early := m.schedule_by is not null and not (p_manual and m.scheduled_at < now() + interval '1 hour');
  if v_early then
    select d.cutoff_at, d.random_at into v_cutoff, v_random from public.veto_deadlines(m.scheduled_at, now()) d;
  end if;

  insert into public.map_vetoes (match_id, home_team_id, away_team_id, template, seconds, steps, pool,
                                 chooser_team_id, coin_flip, manual_start, step_ends_at, cutoff_at, random_at, turn_started_at)
  select m.id, m.home_team_id, m.away_team_id, t.key, t.seconds,
         (select jsonb_agg(jsonb_build_object('team', x ->> 'team', 'action', x ->> 'action', 'mode_id', g.id, 'mode', g.name,
                                              'map', (x ->> 'map')::integer) order by n)
            from jsonb_array_elements(t.steps) with ordinality s(x, n)
            join public.game_modes g on g.active
             and g.series_slot = coalesce((x ->> 'slot')::integer, v_order[(x ->> 'map')::integer])),
         (select jsonb_agg(jsonb_build_object('mode_id', mm.mode_id, 'map_id', mm.map_id, 'map', mp.name) order by mp.name)
            from public.map_modes mm
            join public.maps mp on mp.id = mm.map_id and mp.active
            join public.game_modes g on g.id = mm.mode_id and g.active and g.series_slot = any (v_order)
           where mm.in_veto_pool),
         coalesce(v_chooser, case when random() < 0.5 then m.home_team_id else m.away_team_id end), v_chooser is null, p_manual,
         coalesce(v_cutoff, now() + make_interval(secs => t.seconds)), v_cutoff, v_random, case when v_cutoff is not null then now() end;
  perform public.veto_play_absent(p_match_id);
  perform public.veto_changed(p_match_id);
  return true;
end;
$$;

create or replace function public.veto_apply(p_match_id uuid, p_choice text, p_actor uuid, p_staff boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.map_vetoes;
  v_step jsonb;
  v_action text;
  v_team uuid;
  v_choice text := p_choice;
  v_map uuid;
  v_value text;
  v_last boolean;
begin
  select * into v from public.map_vetoes where match_id = p_match_id;
  if not found or v.status <> 'running' then
    raise exception 'This veto is already finished' using errcode = 'P0001';
  end if;
  v_team := public.veto_turn_team(v);
  v_step := case when v.position = 0 then null else v.steps -> (v.position - 1) end;
  v_action := coalesce(v_step ->> 'action', 'choose');

  if v_action = 'choose' then
    v_value := coalesce(v_choice, case when random() < 0.5 then 'A' else 'B' end);
    if v_value not in ('A', 'B') then
      raise exception 'Choose Team A or Team B' using errcode = 'P0001';
    end if;
    update public.map_vetoes
       set team_a_id = case when v_value = 'A' then v.chooser_team_id
                            when v.chooser_team_id = v.home_team_id then v.away_team_id else v.home_team_id end
     where match_id = p_match_id;
  elsif v_action = 'side' then
    v_value := coalesce(v_choice, case when random() < 0.5 then '1' else '2' end);
    if v_value not in ('1', '2') then
      raise exception 'Choose Team 1 or Team 2' using errcode = 'P0001';
    end if;
  else
    -- 'last' takes whatever is left: the order made sure that's one map.
    if v_action = 'last' then v_choice := null; end if;
    select (x ->> 'map_id')::uuid, x ->> 'map' into v_map, v_value
      from jsonb_array_elements(v.pool) x
     where x ->> 'mode_id' = v_step ->> 'mode_id'
       and (v_choice is null or x ->> 'map_id' = v_choice)
       and not exists (select 1 from public.map_veto_steps d
                        where d.match_id = p_match_id and d.mode_id::text = x ->> 'mode_id' and d.map_id::text = x ->> 'map_id')
     order by random() limit 1;
    if v_map is null then
      raise exception 'That map is already banned or picked' using errcode = 'P0001';
    end if;
  end if;

  insert into public.map_veto_steps (match_id, position, team_id, action, mode_id, map_number, map_id, value, auto, by_staff, acted_by)
  values (p_match_id, v.position, case when v_action <> 'last' then v_team end, v_action, (v_step ->> 'mode_id')::uuid, (v_step ->> 'map')::smallint,
          v_map, v_value, p_choice is null and v_action <> 'last', p_staff and v_action <> 'last', case when v_action <> 'last' then p_actor end);

  v_last := v.position >= jsonb_array_length(v.steps);
  update public.map_vetoes
     set position = case when v_last then v.position else v.position + 1 end,
         status = case when v_last then 'done' else 'running' end,
         completed_at = case when v_last then now() end,
         step_ends_at = case when v_last or v.paused_at is not null then null
                             when v.cutoff_at is not null then v.step_ends_at
                             else now() + make_interval(secs => v.seconds) end,
         paused_at = case when v_last then null else v.paused_at end,
         paused_seconds = case when v_last or v.cutoff_at is not null then null when v.paused_at is not null then v.seconds end,
         home_seconds = home_seconds + public.veto_turn_seconds(v, home_team_id),
         away_seconds = away_seconds + public.veto_turn_seconds(v, away_team_id),
         turn_started_at = case when not v_last and v.cutoff_at is not null and v.paused_at is null then now() end,
         lineup = public.veto_build_lineup(p_match_id),
         version = v.version + 1,
         updated_at = now()
   where match_id = p_match_id;

  -- Nobody has to press anything for the last map of a mode.
  if not v_last and v.steps -> v.position ->> 'action' = 'last' then
    perform public.veto_apply(p_match_id, null, null, false);
  end if;
end;
$$;

-- The cutoff: the team that used more time loses its turns (an exact tie goes against the team on turn). The
-- hand-over is a turn of its own in the list, so a button of the turn it ended can't play the next one.
create function public.veto_pass_control(p_match_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.map_vetoes;
  v_up uuid;
  v_home integer;
  v_away integer;
  v_control uuid;
  v_done jsonb;
  v_rest jsonb;
begin
  select * into v from public.map_vetoes where match_id = p_match_id;
  v_up := public.veto_turn_team(v);
  v_home := v.home_seconds + public.veto_turn_seconds(v, v.home_team_id);
  v_away := v.away_seconds + public.veto_turn_seconds(v, v.away_team_id);
  v_control := case when v_home > v_away then v.away_team_id
                    when v_away > v_home then v.home_team_id
                    when v_up = v.home_team_id then v.away_team_id else v.home_team_id end;
  select coalesce(jsonb_agg(x order by n) filter (where n < v.position), '[]'::jsonb),
         -- No more bans, so a mode's last map may have company: it's picked like any other.
         coalesce(jsonb_agg(case when x ->> 'action' = 'last' then x || '{"action": "pick"}' else x end order by n)
                    filter (where n >= v.position and x ->> 'action' <> 'ban'), '[]'::jsonb)
    into v_done, v_rest
    from jsonb_array_elements(v.steps) with ordinality t(x, n);
  -- Turn 0 (Team A or B) isn't in the list, so nothing is added for it.
  if v.position > 0 then v_done := v_done || jsonb_build_array(jsonb_build_object('team', null, 'action', 'control')); end if;

  insert into public.map_veto_steps (match_id, position, team_id, action, value)
  values (p_match_id, v.position, v_control, 'control', 'cutoff');
  update public.map_vetoes
     set steps = v_done || v_rest,
         team_a_id = coalesce(team_a_id, v_control),
         control_team_id = v_control,
         home_seconds = v_home, away_seconds = v_away,
         turn_started_at = now(),
         step_ends_at = random_at,
         position = case when v_rest = '[]'::jsonb then v.position else v.position + 1 end,
         status = case when v_rest = '[]'::jsonb then 'done' else 'running' end,
         completed_at = case when v_rest = '[]'::jsonb then now() end,
         version = v.version + 1, updated_at = now()
   where match_id = p_match_id;
end;
$$;

create or replace function public.veto_expire(p_match_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v public.map_vetoes;
begin
  perform 1 from public.matches where id = p_match_id for update;
  select * into v from public.map_vetoes
    where match_id = p_match_id and status = 'running' and paused_at is null and step_ends_at <= now() for update;
  if not found then return false; end if;
  if v.cutoff_at is null then
    perform public.veto_apply(p_match_id, null, null, false);
    perform public.veto_play_absent(p_match_id);
  elsif v.random_at <= now() then
    while v.status = 'running' loop
      perform public.veto_apply(p_match_id, null, null, false);
      select * into v from public.map_vetoes where match_id = p_match_id;
    end loop;
  else
    perform public.veto_pass_control(p_match_id);
  end if;
  perform public.veto_changed(p_match_id);
  return true;
end;
$$;

-- Turns of a team that isn't there. Early vetoes are played long before anyone has to be.
create or replace function public.veto_play_absent(p_match_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.map_vetoes;
begin
  for i in 0 .. 50 loop
    select * into v from public.map_vetoes where match_id = p_match_id;
    exit when not found or v.status <> 'running' or v.paused_at is not null or v.manual_start or v.cutoff_at is not null
      or public.team_checked_in(p_match_id, public.veto_turn_team(v));
    perform public.veto_apply(p_match_id, null, null, false);
  end loop;
end;
$$;

create or replace function public.veto_act_as(p_actor uuid, p_match_id uuid, p_position integer, p_choice text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.map_vetoes;
begin
  if p_actor is null then raise exception 'Sign in to take part in the veto' using errcode = '42501'; end if;
  perform 1 from public.matches where id = p_match_id for update;
  select * into v from public.map_vetoes where match_id = p_match_id for update;
  if not found then raise exception 'This match has no map veto running' using errcode = 'P0001'; end if;
  if not (public.is_captain_of_for(p_actor, v.home_team_id) or public.is_captain_of_for(p_actor, v.away_team_id)) then
    raise exception 'Only the two teams'' captains and co-captains take part in the veto' using errcode = '42501';
  end if;
  if v.status = 'done' then raise exception 'The veto is finished' using errcode = 'P0001'; end if;
  if v.paused_at is not null then raise exception 'League Staff paused the veto' using errcode = 'P0001'; end if;
  if v.position is distinct from p_position then raise exception 'That turn is already over' using errcode = 'P0001'; end if;
  -- The cutoff is exact, even in the seconds before the job that acts on it.
  if v.cutoff_at is not null and v.step_ends_at <= now() then raise exception 'That turn is already over' using errcode = 'P0001'; end if;
  if not public.is_captain_of_for(p_actor, public.veto_turn_team(v)) then
    raise exception 'It''s the other team''s turn' using errcode = 'P0001';
  end if;
  if p_choice is null then raise exception 'Choose one of the options' using errcode = 'P0001'; end if;
  perform public.veto_apply(p_match_id, p_choice, p_actor, false);
  perform public.veto_play_absent(p_match_id);
  perform public.veto_changed(p_match_id);
end;
$$;

create or replace function public.veto_tick()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_n integer := 0;
begin
  for v_id in
    select m.id from public.matches m
      join public.seasons s on s.id = m.season_id and s.map_veto_enabled
     -- With schedule_by as soon as there's a time; the rest at the match time (or at check-in, checkins_start_veto).
     where (m.scheduled_at <= now() or m.schedule_by is not null)
       and m.scheduled_at > now() - interval '30 minutes'
       and m.status in ('scheduled', 'checkin_open') and not m.time_tbd
       and not (m.stage = 'playoff' and m.playoff_round > 1 and m.scheduled_at = m.default_at)
       and not exists (select 1 from public.map_vetoes v where v.match_id = m.id)
  loop
    begin
      if public.veto_start(v_id) then v_n := v_n + 1; end if;
    exception when others then
      raise warning 'veto_tick: could not start %: %', v_id, sqlerrm;
    end;
  end loop;
  for v_id in select match_id from public.map_vetoes where status = 'running' and step_ends_at <= now() loop
    begin
      if public.veto_expire(v_id) then v_n := v_n + 1; end if;
    exception when others then
      raise warning 'veto_tick: could not play %: %', v_id, sqlerrm;
    end;
  end loop;
  return v_n;
end;
$$;

-- New teams drop a veto, and a settled match stops a running one. A new time stops a check-in veto, but an
-- early one goes on with new deadlines (the cutoff only while nobody has lost control yet).
create or replace function public.matches_stop_veto()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.home_team_id <> old.home_team_id or new.away_team_id <> old.away_team_id then
    delete from public.map_vetoes where match_id = new.id;
  elsif new.schedule_by is not null and new.status not in ('confirmed', 'forfeit', 'cancelled') then
    if new.scheduled_at = old.scheduled_at or new.time_tbd then return null; end if;
    update public.map_vetoes v
       set random_at = d.random_at,
           cutoff_at = case when v.control_team_id is null then d.cutoff_at else v.cutoff_at end,
           step_ends_at = case when v.paused_at is not null then null when v.control_team_id is null then d.cutoff_at else d.random_at end,
           version = v.version + 1, updated_at = now()
      from public.veto_deadlines(new.scheduled_at, now()) d
     where v.match_id = new.id and v.status = 'running' and v.cutoff_at is not null;
  else
    delete from public.map_vetoes
     where match_id = new.id and status = 'running'
       and (new.status in ('confirmed', 'forfeit', 'cancelled') or new.scheduled_at > now() + interval '15 minutes');
  end if;
  if found then perform public.veto_changed(new.id); end if;
  return null;
exception when others then
  raise warning 'matches_stop_veto: %', sqlerrm;
  return null;
end;
$$;

-- ---- 4. Staff -------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_veto(p_match_id uuid, p_action text, p_reason text, p_payload jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v public.map_vetoes;
  d public.map_veto_steps;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_uid uuid := (select auth.uid());
  v_reported boolean;
  v_choice text := p_payload ->> 'choice';
  v_old text;
  v_new text;
  v_map uuid;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found then raise exception 'Match not found' using errcode = 'P0002'; end if;
  if not public.is_admin() then raise exception 'Only league staff can do this' using errcode = '42501'; end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  if v_reason is null then raise exception 'Give a reason. It goes in the public audit log.' using errcode = 'P0001'; end if;
  if length(v_reason) > 500 then raise exception 'Keep the reason under 500 characters' using errcode = 'P0001'; end if;
  select * into v from public.map_vetoes where match_id = p_match_id for update;
  v_reported := exists (select 1 from public.report_submissions where match_id = p_match_id)
             or exists (select 1 from public.match_maps where match_id = p_match_id);

  if p_action = 'start' then
    if v.match_id is not null then raise exception 'This match already has a veto' using errcode = 'P0001'; end if;
    if public.veto_problem(p_match_id) is not null then
      raise exception '%', public.veto_problem(p_match_id) using errcode = 'P0001';
    end if;
    perform public.veto_start(p_match_id, true);
  elsif v.match_id is null then
    raise exception 'This match has no map veto yet' using errcode = 'P0001';
  elsif m.status in ('confirmed', 'forfeit', 'cancelled') then
    raise exception 'This match is settled. Change its maps with Override scores instead.' using errcode = 'P0001';
  elsif p_action = 'pause' then
    if v.status <> 'running' or v.paused_at is not null then raise exception 'The veto isn''t running' using errcode = 'P0001'; end if;
    update public.map_vetoes
       set paused_at = now(),
           -- An early veto runs to fixed moments, so there is no turn clock to keep.
           paused_seconds = case when v.cutoff_at is null then greatest(0, ceil(extract(epoch from step_ends_at - now())))::smallint end,
           home_seconds = home_seconds + public.veto_turn_seconds(v, home_team_id),
           away_seconds = away_seconds + public.veto_turn_seconds(v, away_team_id),
           turn_started_at = null,
           step_ends_at = null, version = version + 1, updated_at = now()
     where match_id = p_match_id;
  elsif p_action = 'resume' then
    if v.paused_at is null then raise exception 'The veto isn''t paused' using errcode = 'P0001'; end if;
    if v.cutoff_at is not null then
      -- The paused time is given back, but never past the moment the rest becomes random.
      update public.map_vetoes
         set cutoff_at = least(random_at, cutoff_at + (now() - paused_at)), turn_started_at = now(), paused_at = null
       where match_id = p_match_id;
      update public.map_vetoes
         set step_ends_at = case when control_team_id is null then cutoff_at else random_at end, version = version + 1, updated_at = now()
       where match_id = p_match_id;
    else
    -- At least 15 seconds, so nobody comes back to a turn that's already gone.
    update public.map_vetoes
       set step_ends_at = now() + make_interval(secs => greatest(15, coalesce(paused_seconds, seconds))),
           paused_at = null, paused_seconds = null, version = version + 1, updated_at = now()
     where match_id = p_match_id;
    end if;
    perform public.veto_play_absent(p_match_id);
  elsif p_action = 'reset' then
    if v_reported then
      raise exception 'A map has been reported. Change single maps or sides instead of starting over.' using errcode = 'P0001';
    end if;
    delete from public.map_vetoes where match_id = p_match_id;
    if not public.veto_start(p_match_id, true) then
      raise exception '%', coalesce(public.veto_problem(p_match_id), 'The veto could not start again') using errcode = 'P0001';
    end if;
    -- The bot compares versions, so a reset keeps counting up.
    update public.map_vetoes set version = v.version + 1 where match_id = p_match_id;
  elsif p_action = 'override' then
    select * into d from public.map_veto_steps
     where match_id = p_match_id and position = public.report_int(p_payload, 'position', 'Turn', 50);
    if not found then raise exception 'That turn hasn''t been played yet' using errcode = 'P0001'; end if;
    if d.action = 'choose' then
      raise exception 'Team A and Team B can''t be swapped afterward. Reset the veto instead.' using errcode = 'P0001';
    elsif d.action = 'control' then
      raise exception 'This can''t be changed on its own. Reset the veto instead.' using errcode = 'P0001';
    elsif d.action = 'side' then
      if v_choice is null or v_choice not in ('1', '2') then raise exception 'Choose Team 1 or Team 2' using errcode = 'P0001'; end if;
      v_new := v_choice;
    else
      -- Any map played in the mode, even one outside the pool, that isn't already picked for the same mode.
      select mp.id, mp.name into v_map, v_new
        from public.map_modes mm join public.maps mp on mp.id = mm.map_id
       where mm.mode_id = d.mode_id and mm.map_id = public.try_uuid(v_choice);
      if v_map is null then raise exception 'That map isn''t played in this mode' using errcode = 'P0001'; end if;
      if exists (select 1 from public.map_veto_steps x
                  where x.match_id = p_match_id and x.position <> d.position and x.mode_id = d.mode_id and x.map_id = v_map
                    and (x.action in ('pick', 'last') or d.action = 'ban')) then
        raise exception 'That map is already used in this veto' using errcode = 'P0001';
      end if;
    end if;
    if v_new = d.value then raise exception 'That''s already the choice' using errcode = 'P0001'; end if;
    v_old := d.value;
    update public.map_veto_steps
       set value = v_new, map_id = coalesce(v_map, map_id), auto = false, by_staff = true, acted_by = v_uid, acted_at = now()
     where match_id = p_match_id and position = d.position;
    update public.map_vetoes
       set lineup = public.veto_build_lineup(p_match_id), version = version + 1, updated_at = now()
     where match_id = p_match_id;
    -- A captain who already reported the old map reported this one: keep both reports comparable.
    if d.action in ('pick', 'last') then
      perform set_config('hal.internal', 'on', true);
      perform set_config('hal.no_audit', 'on', true);
      update public.report_submissions r
         set maps = (select jsonb_agg(case when x ->> 'number' = d.map_number::text then x || jsonb_build_object('map_id', v_map) else x end order by n)
                       from jsonb_array_elements(r.maps) with ordinality t(x, n))
       where r.match_id = p_match_id
         and exists (select 1 from jsonb_array_elements(r.maps) x where x ->> 'number' = d.map_number::text);
      perform set_config('hal.no_audit', v_prev_audit, true);
      perform set_config('hal.internal', v_prev_internal, true);
    end if;
  elsif p_action = 'complete' then
    if v.status <> 'running' then raise exception 'The veto is already finished' using errcode = 'P0001'; end if;
    while v.status = 'running' loop
      perform public.veto_apply(p_match_id, nullif(p_payload -> 'choices' ->> v.position::text, ''), v_uid, true);
      select * into v from public.map_vetoes where match_id = p_match_id;
    end loop;
  else
    raise exception 'Unknown veto action' using errcode = 'P0001';
  end if;

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (v_uid, case when public.is_owner() then 'owner' else 'admin' end, 'veto_' || p_action, 'matches', p_match_id::text,
          case when v_old is not null then jsonb_build_object('value', v_old) end,
          jsonb_strip_nulls(jsonb_build_object('reason', v_reason, 'step', d.action, 'map_number', d.map_number, 'value', v_new,
            'mode', case when d.mode_id is not null then (select name from public.game_modes where id = d.mode_id) end)));
  perform public.veto_changed(p_match_id);
end;
$function$;
CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when p_action in ('checkin_added', 'checkin_removed') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'checkin_added' then ' checked in ' else ' took back the check-in of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || coalesce(' (' || (select t.tag from public.teams t where t.id::text = p_new ->> 'team_id') || ')', '')
      || ' for ' || public.audit_row_label('matches', p_row_id, null)
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('integrity_cleared', 'integrity_restricted', 'integrity_lifted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'integrity_cleared' then 'reviewed ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player') || ': no action'
           when 'integrity_restricted' then 'restricted ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || ' from ' || coalesce((select s.name from public.seasons s where s.id::text = p_new ->> 'season_id'), 'the season')
             || coalesce(' and took them off ' || (select t.name from public.teams t where t.id::text = p_new ->> 'team_id'), '')
             || ' pending an Admin review of their placement'
           else 'lifted the integrity restriction on ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || coalesce(' and placed them in the ' || (p_new ->> 'division') || ' division', '')
         end
    when p_action = 'season_ended' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' ended ' || coalesce(p_new ->> 'name', (select s.name from public.seasons s where s.id::text = p_row_id), 'a season')
      || coalesce('. Champion: ' || (p_new ->> 'champion'), '')
      || case when coalesce((p_new ->> 'cancelled_matches')::int, 0) > 0
              then format(' (%s unplayed %s canceled)', p_new ->> 'cancelled_matches',
                          case when p_new ->> 'cancelled_matches' = '1' then 'match' else 'matches' end)
              else '' end
    when p_action = 'result_overridden' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' overrode the result of ' || public.audit_row_label('matches', p_row_id, null) || ': '
      || case when p_old ->> 'status' = 'forfeit' then 'forfeit'
              when p_old ->> 'home_series' is null or p_old ->> 'status' not in ('confirmed', 'disputed') then 'no result'
              else (p_old ->> 'home_series') || '–' || (p_old ->> 'away_series') end
      || ' → ' || (p_new ->> 'home_series') || '–' || (p_new ->> 'away_series')
      || coalesce(' (maps ' || nullif(p_new ->> 'maps', '') || ')', '')
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('leaderboard_hidden', 'leaderboard_unhidden') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'leaderboard_hidden' then ' hid ' else ' put back ' end
      || coalesce(p_new ->> 'name', p_old ->> 'name', 'a player')
      || case p_action when 'leaderboard_hidden' then ' from the leaderboards' else ' on the leaderboards' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('achievement_given', 'achievement_taken_back') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'achievement_given' then ' gave the achievement "' else ' took back the achievement "' end
      || coalesce(p_new ->> 'name', '?') || case p_action when 'achievement_given' then '" to ' else '" from ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
    when p_action in ('division_placed', 'division_unplaced') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'division_placed' then ' placed ' else ' took back the division placement of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = coalesce(p_new ->> 'user_id', p_old ->> 'user_id')), 'a player')
      || case p_action when 'division_placed' then ' in ' || coalesce(p_new ->> 'division', 'a division')
                       else coalesce(' (' || (p_old ->> 'division') || ')', '') end
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('rank_change_cleared', 'rank_change_reverted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'rank_change_cleared' then ' checked the rank change of ' else ' put back the old rank of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || case p_action when 'rank_change_cleared' then ' (' || public.rank_label(p_new ->> 'from_rank') || ' → '
                         || public.rank_label(p_new ->> 'to_rank') || '): no action'
                       else ': ' || public.rank_label(p_new ->> 'from_rank') || ' (they had changed it to '
                         || public.rank_label(p_new ->> 'to_rank') || ')' end
    when p_action in ('comment_removed', 'comment_restored') then
      public.role_label(coalesce(p_actor_role, 'admin')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'comment_removed' then ' removed a comment by ' else ' restored a comment by ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'author_id'), 'a player')
      || ' on ' || public.audit_row_label('matches', p_new ->> 'match_id', null)
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'team_banned' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' banned ' || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || ' from the league: ' || coalesce(p_new ->> 'players', '0') || ' players banned, '
      || coalesce(p_new ->> 'forfeits', '0') || ' unplayed matches forfeited. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action = 'team_overhauled' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' cleared the roster of ' || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || ' for an overhaul: ' || coalesce(p_new ->> 'released', '0')
      || case when p_new ->> 'released' = '1' then ' player' else ' players' end
      || ' released. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action in ('awards_prepared', 'awards_opened', 'award_nominee_added', 'award_nominee_removed', 'award_tie_decided') then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown') || case p_action
        when 'awards_prepared' then ' drew up the award nominees for ' || coalesce(p_new ->> 'season', 'a season')
        when 'awards_opened' then ' opened award voting for ' || coalesce(p_new ->> 'season', 'a season')
        else case p_action when 'award_nominee_added' then ' nominated ' when 'award_nominee_removed' then ' removed the nomination of '
             else ' broke a tie in favor of ' end || coalesce(p_new ->> 'player', 'a player')
             || ' for ' || coalesce(p_new ->> 'award', 'an award') || ' (' || coalesce(p_new ->> 'season', 'a season')
             || '). Reason: ' || coalesce(p_new ->> 'reason', '') end
    when p_action = 'veto_order_saved' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' changed the map veto for '
      || case p_row_id when 'bo3_regular' then 'best-of-3 matches' when 'bo3_quarterfinal' then 'the quarterfinals'
           when 'bo5' then 'best-of-5 matches' when 'bo5_regular' then 'best-of-5 regular season matches' else 'best-of-7 matches' end
      || case when p_old ->> 'seconds' <> p_new ->> 'seconds' then ' (time per turn: ' || (p_old ->> 'seconds') || ' → ' || (p_new ->> 'seconds') || ' seconds)' else '' end
    when p_action in ('veto_start', 'veto_pause', 'veto_resume', 'veto_reset', 'veto_override', 'veto_complete') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'veto_start' then ' started' when 'veto_pause' then ' paused' when 'veto_resume' then ' resumed'
           when 'veto_reset' then ' restarted' when 'veto_complete' then ' finished' else ' changed' end
      || ' the map veto of ' || public.audit_row_label('matches', p_row_id, null)
      || case when p_action <> 'veto_override' then ''
           when p_new ->> 'step' = 'side' then ': side on map ' || coalesce(p_new ->> 'map_number', '?') || ', Team ' || coalesce(p_old ->> 'value', '?') || ' → Team ' || coalesce(p_new ->> 'value', '?')
           else ': ' || coalesce('map ' || (p_new ->> 'map_number'), 'a ban in ' || (p_new ->> 'mode'), 'a map') || ', ' || coalesce(p_old ->> 'value', '?') || ' → ' || coalesce(p_new ->> 'value', '?') end
      || '. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action in ('application_returned', 'approved_without_application') then
      public.role_label(coalesce(p_actor_role, 'admin')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'application_returned' then ' asked for more on the application of ' else ' approved ' end
      || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || case p_action when 'approved_without_application' then ' without an application. Reason: ' || coalesce(p_new ->> 'reason', '') else '' end
    when p_action = 'csv_import' then
      format('HSL bot imported %s from the old site: %s teams, %s players, %s matches, %s stat lines',
             coalesce((select s.name from public.seasons s where s.id::text = p_row_id), 'a season'),
             coalesce(p_new ->> 'teams', '0'), coalesce(p_new ->> 'players', '0'),
             coalesce(p_new ->> 'matches', '0'), coalesce(p_new ->> 'stats', '0'))
    when p_action = 'imported_player_linked' then
      case when p_actor_role = 'system' then 'HSL bot' else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end
      || ' linked imported player '
      || coalesce((select ip.name from public.imported_players ip where ip.id::text = p_row_id), 'a player')
      || ' to ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'an account')
      || case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)'
                when p_new ->> 'how' = 'claim' then ' (approved their claim' || coalesce(': ' || (p_new ->> 'reason'), '') || ')'
                else '' end
    when p_action = 'imported_claim_denied' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' denied the claim of ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || ' to imported player ' || coalesce(p_new ->> 'name', 'a player')
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'imported_players_merged' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' merged imported player ' || coalesce(p_old ->> 'name', '?') || ' into ' || coalesce(p_new ->> 'name', '?')
    when p_action = 'imported_player_removed' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' removed imported player ' || coalesce(p_old ->> 'name', '?')
      || ' from the roster of ' || coalesce(p_old ->> 'team', 'a team')
    when p_action = 'captain_set' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' made ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'captain_id'), 'a player')
      || ' captain of ' || coalesce((select t.name from public.teams t where t.id::text = p_row_id), 'a team')
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('stats_saved', 'stats_cleared') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'stats_saved' then 'entered player stats for' else 'cleared the player stats of' end,
        public.audit_row_label('matches', p_row_id, null))
      || case when p_action = 'stats_saved'
              then format(' (%s %s, %s player lines)', p_new ->> 'maps', case when p_new ->> 'maps' = '1' then 'map' else 'maps' end, p_new ->> 'lines')
              else '' end
    when p_action in ('match_uncounted', 'match_counted') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'match_uncounted' then ' stopped counting ' else ' counted ' end
      || public.audit_row_label('matches', p_row_id, null)
      || case p_action when 'match_uncounted' then ' in standings and stats' else ' in standings and stats again' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('time_set', 'deadline_extended', 'forfeit_set') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'time_set' then
             'set the time of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'scheduled_at')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
             || coalesce(', confirming a warning: ' || rtrim(p_new ->> 'override', '.'), '')
           when 'deadline_extended' then
             'extended the deadline of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'play_by')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           else
             case p_new ->> 'side'
               when 'both' then 'recorded a double forfeit in '
               else 'recorded a forfeit by ' || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'forfeit_team_id'), 'a team') || ' in '
             end || public.audit_row_label('matches', p_row_id, null)
         end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'HSL bot'
                else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
           case p_action when 'insert' then 'added' when 'update' then 'changed' when 'delete' then 'removed'
                else p_action end,
           public.audit_row_label(p_table, p_row_id, coalesce(p_new, p_old)))
         || case when p_action = 'update' then
              ': ' || (
                select string_agg(
                         format('%s %s → %s', replace(k, '_', ' '),
                                coalesce(p_old ->> k, '—'), coalesce(p_new ->> k, '—')),
                         ', ' order by k)
                  from jsonb_object_keys(coalesce(p_new, '{}'::jsonb)) k
              )
            else '' end
  end;
$function$;
revoke execute on function public.veto_deadlines(timestamptz, timestamptz), public.veto_turn_seconds(public.map_vetoes, uuid),
  public.veto_pass_control(uuid) from public, anon, authenticated;
