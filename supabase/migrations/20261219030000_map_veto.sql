-- Map veto (Season 2, docs/map-veto-plan.md): once both teams have checked in, their captains take turns banning
-- maps, picking maps and choosing lobby sides, with a time limit per turn and a random choice when it runs out.
-- The result (the lineup) is what gets played and reported.
--   * seasons.map_veto_enabled: off for Season 1 and every earlier season, on for new ones.
--   * veto_templates: the order and timer per series format; map_modes.in_veto_pool: which maps can come up.
--   * map_vetoes (one per match, a snapshot of its template and pool) and map_veto_steps (every finished turn).
-- A veto problem must never stop a check-in or a match update, so both triggers only warn.

alter table public.seasons add column map_veto_enabled boolean not null default true;
update public.seasons set map_veto_enabled = false;
comment on column public.seasons.map_veto_enabled is 'Matches start with a map veto (rules 7.7-7.12). Off for Season 1 and earlier.';

alter table public.map_modes add column in_veto_pool boolean not null default true;
comment on column public.map_modes.in_veto_pool is 'False: the map stays in the mode but doesn''t come up in vetoes.';

-- ---- 1. Templates ---------------------------------------------------------------------------
create table public.veto_templates (
  key text primary key check (key in ('bo3_regular', 'bo3_quarterfinal', 'bo5', 'bo7')),
  seconds smallint not null default 60 check (seconds between 15 and 300),
  -- In order: {team: A|B, action: ban, slot: 1-3 (game_modes.series_slot)} or {team, action: pick|side, map: n}.
  steps jsonb not null check (jsonb_typeof(steps) = 'array'),
  updated_at timestamptz not null default now()
);
create trigger set_updated_at before update on public.veto_templates
  for each row execute function public.set_updated_at();
alter table public.veto_templates enable row level security;
create policy "veto templates are public" on public.veto_templates for select to anon, authenticated using (true);
revoke all on public.veto_templates from anon, authenticated;
grant select on public.veto_templates to anon, authenticated;

-- The mode order (series_slot per map) of each format; the same orders as match_mode_slots().
create function public.veto_mode_order(p_key text)
returns smallint[] language sql immutable set search_path = '' as $$
  select case p_key
    when 'bo3_regular' then array[1, 2, 3]
    when 'bo3_quarterfinal' then array[1, 3, 2]
    when 'bo5' then array[1, 3, 2, 1, 3]
    when 'bo7' then array[1, 3, 2, 1, 3, 2, 3]
  end::smallint[];
$$;

-- What's wrong with an order, or null. The site mirrors this in lib/veto.ts (templateProblem).
create function public.veto_template_problem(p_key text, p_steps jsonb)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_order smallint[] := public.veto_mode_order(p_key);
  v_step jsonb;
  v_i integer := 0;
  v_n integer;
  v_team text;
  v_pickers text[] := array_fill(null::text, array[7]);
  v_sides boolean[] := array_fill(false, array[7]);
  v_used integer[] := array[0, 0, 0];
  v_slot integer;
  v_pool integer;
begin
  if v_order is null then return 'Unknown series format'; end if;
  if p_steps is null or jsonb_typeof(p_steps) <> 'array' or jsonb_array_length(p_steps) = 0 then return 'The order has no turns'; end if;
  if jsonb_array_length(p_steps) > 40 then return 'The order has too many turns'; end if;
  for v_step in select x from jsonb_array_elements(p_steps) with ordinality t(x, n) order by n loop
    v_i := v_i + 1;
    v_team := v_step ->> 'team';
    if v_team is null or v_team not in ('A', 'B') then return format('Turn %s: choose Team A or Team B', v_i); end if;
    if v_step ->> 'action' = 'ban' then
      if coalesce(v_step ->> 'slot', '') !~ '^[1-3]$' then return format('Turn %s: choose a mode', v_i); end if;
      v_slot := (v_step ->> 'slot')::integer;
      if not v_slot = any (v_order) then return format('Turn %s: that mode isn''t played in this format', v_i); end if;
      v_used[v_slot] := v_used[v_slot] + 1;
    elsif v_step ->> 'action' in ('pick', 'side') then
      if coalesce(v_step ->> 'map', '') !~ '^[1-7]$' or (v_step ->> 'map')::integer > cardinality(v_order) then
        return format('Turn %s: choose a map number', v_i);
      end if;
      v_n := (v_step ->> 'map')::integer;
      if v_step ->> 'action' = 'pick' then
        if v_pickers[v_n] is not null then return format('Map %s is picked twice', v_n); end if;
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
  end loop;
  return null;
end;
$$;

-- Defaults: the owner-approved plan's orders.
insert into public.veto_templates (key, steps) values
('bo3_regular', '[
  {"team":"A","action":"ban","slot":1},{"team":"B","action":"ban","slot":1},{"team":"A","action":"pick","map":1},{"team":"B","action":"side","map":1},
  {"team":"A","action":"ban","slot":2},{"team":"B","action":"pick","map":2},{"team":"A","action":"side","map":2},
  {"team":"B","action":"ban","slot":3},{"team":"A","action":"ban","slot":3},{"team":"B","action":"pick","map":3},{"team":"A","action":"side","map":3}]'),
('bo3_quarterfinal', '[
  {"team":"A","action":"ban","slot":1},{"team":"B","action":"ban","slot":1},{"team":"A","action":"pick","map":1},{"team":"B","action":"side","map":1},
  {"team":"B","action":"ban","slot":3},{"team":"A","action":"ban","slot":3},{"team":"B","action":"pick","map":2},{"team":"A","action":"side","map":2},
  {"team":"A","action":"ban","slot":2},{"team":"B","action":"pick","map":3},{"team":"A","action":"side","map":3}]'),
('bo5', '[
  {"team":"A","action":"ban","slot":1},{"team":"B","action":"ban","slot":1},{"team":"A","action":"pick","map":1},{"team":"B","action":"side","map":1},{"team":"B","action":"pick","map":4},{"team":"A","action":"side","map":4},
  {"team":"B","action":"ban","slot":3},{"team":"A","action":"ban","slot":3},{"team":"B","action":"pick","map":2},{"team":"A","action":"side","map":2},{"team":"A","action":"pick","map":5},{"team":"B","action":"side","map":5},
  {"team":"A","action":"ban","slot":2},{"team":"B","action":"pick","map":3},{"team":"A","action":"side","map":3}]'),
('bo7', '[
  {"team":"A","action":"ban","slot":1},{"team":"B","action":"ban","slot":1},{"team":"A","action":"pick","map":1},{"team":"B","action":"side","map":1},{"team":"B","action":"pick","map":4},{"team":"A","action":"side","map":4},
  {"team":"B","action":"ban","slot":3},{"team":"A","action":"ban","slot":3},{"team":"B","action":"pick","map":2},{"team":"A","action":"side","map":2},{"team":"A","action":"pick","map":5},{"team":"B","action":"side","map":5},{"team":"A","action":"pick","map":7},{"team":"B","action":"side","map":7},
  {"team":"B","action":"pick","map":3},{"team":"A","action":"side","map":3},{"team":"A","action":"pick","map":6},{"team":"B","action":"side","map":6}]');

-- ---- 2. Vetoes ------------------------------------------------------------------------------
-- Team ids have no foreign keys on purpose: matches already links to teams twice (see CLAUDE.md, end of season).
create table public.map_vetoes (
  match_id uuid primary key references public.matches (id) on delete cascade,
  home_team_id uuid not null,
  away_team_id uuid not null,
  template text not null,
  seconds smallint not null,
  -- Snapshot of the order: {team, action, mode_id, mode, map (number, null for a ban)}.
  steps jsonb not null,
  -- Snapshot of the pool: {mode_id, map_id, map}.
  pool jsonb not null,
  -- Chooses Team A or B (turn 0): the coin flip's winner, or the higher seed in the playoffs.
  chooser_team_id uuid not null,
  coin_flip boolean not null,
  team_a_id uuid,
  -- Started by Staff: both teams get their turns even if one never checked in.
  manual_start boolean not null default false,
  status text not null default 'running' check (status in ('running', 'done')),
  -- The turn being played: 0 = Team A or B, then 1..n of steps.
  position smallint not null default 0,
  step_ends_at timestamptz,
  paused_at timestamptz,
  paused_seconds smallint,
  -- {number, mode_id, mode, map_id, map, picked_by, team1_id (who plays as Team 1; null until chosen)}
  lineup jsonb not null default '[]'::jsonb,
  -- Goes up with every change, so the bot can tell that its post is behind.
  version integer not null default 1,
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  updated_at timestamptz not null default now()
);
create index map_vetoes_running_idx on public.map_vetoes (step_ends_at) where status = 'running';

create table public.map_veto_steps (
  match_id uuid not null references public.map_vetoes (match_id) on delete cascade,
  position smallint not null,
  team_id uuid not null,
  action text not null check (action in ('choose', 'ban', 'pick', 'side')),
  mode_id uuid,
  map_number smallint,
  map_id uuid,
  -- 'A'/'B' for choose, the map's name for ban and pick, '1'/'2' for side.
  value text not null,
  -- Chosen at random: out of time, or the team hadn't checked in.
  auto boolean not null default false,
  by_staff boolean not null default false,
  acted_by uuid,
  acted_at timestamptz not null default now(),
  primary key (match_id, position)
);

alter table public.map_vetoes enable row level security;
alter table public.map_veto_steps enable row level security;
create policy "vetoes are public" on public.map_vetoes for select to anon, authenticated using (true);
create policy "veto steps are public" on public.map_veto_steps for select to anon, authenticated using (true);
revoke all on public.map_vetoes, public.map_veto_steps from anon, authenticated;
grant select on public.map_vetoes to anon, authenticated;
-- Everything but who pressed the button.
grant select (match_id, position, team_id, action, mode_id, map_number, map_id, value, auto, by_staff, acted_at)
  on public.map_veto_steps to anon, authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'map_vetoes') then
    alter publication supabase_realtime add table public.map_vetoes;
  end if;
end $$;

-- ---- 3. Engine (internal) -------------------------------------------------------------------
create function public.veto_template_for(p_match public.matches)
returns text language sql immutable set search_path = '' as $$
  select case when p_match.best_of = 7 then 'bo7'
              when p_match.best_of = 5 then 'bo5'
              when p_match.bracket_slot like 'QF%' then 'bo3_quarterfinal'
              else 'bo3_regular' end;
$$;

-- Why this match can't have a veto right now, or null (Staff see it on the match page).
create function public.veto_problem(p_match_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  m public.matches;
  v_key text;
  v_problem text;
begin
  select * into m from public.matches where id = p_match_id;
  if not found then return 'Match not found'; end if;
  if not exists (select 1 from public.seasons where id = m.season_id and map_veto_enabled) then
    return 'The map veto is off for this season';
  end if;
  if m.status not in ('scheduled', 'checkin_open', 'live', 'awaiting_reports') then return 'This match is over'; end if;
  if m.time_tbd then return 'The teams haven''t agreed on a time yet'; end if;
  if exists (select 1 from public.match_maps where match_id = m.id)
     or exists (select 1 from public.report_submissions where match_id = m.id) then
    return 'This match has already been reported';
  end if;
  v_key := public.veto_template_for(m);
  -- The order has to be the one this match is played in.
  if public.match_mode_slots(m.id) is distinct from public.veto_mode_order(v_key) then
    return 'There is no veto order for this series format';
  end if;
  select public.veto_template_problem(key, steps) into v_problem from public.veto_templates where key = v_key;
  return v_problem;
end;
$$;

create function public.veto_turn_team(v public.map_vetoes)
returns uuid language sql immutable set search_path = '' as $$
  select case
    when v.status <> 'running' then null
    when v.position = 0 then v.chooser_team_id
    when (v.steps -> (v.position - 1) ->> 'team') = 'A' then v.team_a_id
    when v.team_a_id = v.home_team_id then v.away_team_id
    else v.home_team_id
  end;
$$;

-- The lineup so far, from the finished turns.
create function public.veto_build_lineup(p_match_id uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'number', p.map_number, 'mode_id', p.mode_id, 'mode', v.steps -> (p.position - 1) ->> 'mode',
           'map_id', p.map_id, 'map', p.value, 'picked_by', p.team_id,
           'team1_id', case s.value when '1' then s.team_id when '2' then p.team_id end) order by p.map_number), '[]'::jsonb)
    from public.map_veto_steps p
    join public.map_vetoes v on v.match_id = p.match_id
    left join public.map_veto_steps s on s.match_id = p.match_id and s.action = 'side' and s.map_number = p.map_number
   where p.match_id = p_match_id and p.action = 'pick';
$$;

-- Plays the current turn. p_choice: 'A'/'B', a map id, or '1'/'2'; null = at random. The caller holds the row lock.
create function public.veto_apply(p_match_id uuid, p_choice text, p_actor uuid, p_staff boolean)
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
  values (p_match_id, v.position, v_team, v_action, (v_step ->> 'mode_id')::uuid, (v_step ->> 'map')::smallint, v_map, v_value,
          p_choice is null, p_staff, p_actor);

  v_last := v.position >= jsonb_array_length(v.steps);
  update public.map_vetoes
     set position = case when v_last then v.position else v.position + 1 end,
         status = case when v_last then 'done' else 'running' end,
         completed_at = case when v_last then now() end,
         step_ends_at = case when v_last or v.paused_at is not null then null else now() + make_interval(secs => v.seconds) end,
         paused_at = case when v_last then null else v.paused_at end,
         paused_seconds = case when v_last then null when v.paused_at is not null then v.seconds end,
         lineup = public.veto_build_lineup(p_match_id),
         version = v.version + 1,
         updated_at = now()
   where match_id = p_match_id;
end;
$$;

-- Plays every turn of a team that hasn't checked in, until a team that has is up.
create function public.veto_play_absent(p_match_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v public.map_vetoes;
begin
  for i in 0 .. 50 loop
    select * into v from public.map_vetoes where match_id = p_match_id;
    exit when not found or v.status <> 'running' or v.paused_at is not null or v.manual_start
      or exists (select 1 from public.checkins c where c.match_id = p_match_id and c.team_id = public.veto_turn_team(v));
    perform public.veto_apply(p_match_id, null, null, false);
  end loop;
end;
$$;

create function public.veto_changed(p_match_id uuid)
returns void language sql security definer set search_path = '' as $$
  select public.discord_sync_enqueue('veto_changed', jsonb_build_object('match_id', p_match_id));
$$;

-- Starts a match's veto. False when it already has one or can't have one.
create function public.veto_start(p_match_id uuid, p_manual boolean default false)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  m public.matches;
  t public.veto_templates;
  v_order smallint[];
  v_chooser uuid;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found or exists (select 1 from public.map_vetoes where match_id = p_match_id)
     or public.veto_problem(p_match_id) is not null then
    return false;
  end if;
  select * into t from public.veto_templates where key = public.veto_template_for(m);
  v_order := public.veto_mode_order(t.key);
  -- Playoffs: the home team is the higher seed. Otherwise a coin flip.
  v_chooser := case when m.stage = 'playoff' or random() < 0.5 then m.home_team_id else m.away_team_id end;

  insert into public.map_vetoes (match_id, home_team_id, away_team_id, template, seconds, steps, pool,
                                 chooser_team_id, coin_flip, manual_start, step_ends_at)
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
         v_chooser, m.stage <> 'playoff', p_manual, now() + make_interval(secs => t.seconds);
  perform public.veto_play_absent(p_match_id);
  perform public.veto_changed(p_match_id);
  return true;
end;
$$;

-- Out of time: the choice is made at random. True when something changed.
create function public.veto_expire(p_match_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.matches where id = p_match_id for update;
  perform 1 from public.map_vetoes
    where match_id = p_match_id and status = 'running' and paused_at is null and step_ends_at <= now() for update;
  if not found then return false; end if;
  perform public.veto_apply(p_match_id, null, null, false);
  perform public.veto_play_absent(p_match_id);
  perform public.veto_changed(p_match_id);
  return true;
end;
$$;

-- pg_cron, every 10 seconds: starts vetoes at the match time and plays turns that ran out.
-- Playoff rounds 2 and 3 without an agreed time are created the moment the round before ends and are called by
-- staff, so their "match time" means nothing: they start when both teams check in (or when Staff start them).
create function public.veto_tick()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_n integer := 0;
begin
  for v_id in
    select m.id from public.matches m
      join public.seasons s on s.id = m.season_id and s.map_veto_enabled
     where m.scheduled_at <= now() and m.scheduled_at > now() - interval '30 minutes'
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

-- Both teams checked in: the veto starts.
create function public.checkins_start_veto()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.checkins c join public.matches m on m.id = c.match_id
       where c.match_id = new.match_id and c.team_id in (m.home_team_id, m.away_team_id)) = 2 then
    perform public.veto_start(new.match_id);
  end if;
  return null;
exception when others then
  raise warning 'checkins_start_veto: %', sqlerrm;
  return null;
end;
$$;
create trigger zz_checkins_start_veto after insert on public.checkins
  for each row execute function public.checkins_start_veto();

-- Different teams (a re-paired playoff match): the veto is dropped. Moved to later, or settled, while it runs:
-- it stops, and starts again at the next check-in. A finished one stays with the match.
create function public.matches_stop_veto()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.home_team_id <> old.home_team_id or new.away_team_id <> old.away_team_id then
    delete from public.map_vetoes where match_id = new.id;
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
create trigger zz_matches_stop_veto after update of home_team_id, away_team_id, scheduled_at, status on public.matches
  for each row when (new.home_team_id <> old.home_team_id or new.away_team_id <> old.away_team_id
                     or new.scheduled_at <> old.scheduled_at or new.status <> old.status)
  execute function public.matches_stop_veto();

-- ---- 4. Captains ----------------------------------------------------------------------------
-- p_position is the turn the button belonged to, so a late click can't play the next one.
create function public.veto_act_as(p_actor uuid, p_match_id uuid, p_position integer, p_choice text)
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
  if not public.is_captain_of_for(p_actor, public.veto_turn_team(v)) then
    raise exception 'It''s the other team''s turn' using errcode = 'P0001';
  end if;
  if p_choice is null then raise exception 'Choose one of the options' using errcode = 'P0001'; end if;
  perform public.veto_apply(p_match_id, p_choice, p_actor, false);
  perform public.veto_play_absent(p_match_id);
  perform public.veto_changed(p_match_id);
end;
$$;

create function public.veto_act(p_match_id uuid, p_position integer, p_choice text)
returns void language sql security definer set search_path = '' as $$
  select public.veto_act_as((select auth.uid()), p_match_id, p_position, p_choice);
$$;

-- Called by open match pages: once for the server's clock (a 60-second countdown can't trust the viewer's), and
-- when a countdown reaches zero, so nobody waits for the next tick. Only plays a turn that has really run out.
create function public.veto_touch(p_match_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
begin
  perform public.veto_expire(p_match_id);
  return clock_timestamp();
end;
$$;

-- ---- 5. Staff -------------------------------------------------------------------------------
-- p_action: start | pause | resume | reset | override {position, choice} | complete {choices: {"<position>": choice}}
-- (turns left out of `complete` are random). Recusal as everywhere; the reason goes in the public audit log.
create function public.admin_veto(p_match_id uuid, p_action text, p_reason text, p_payload jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = '' as $$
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
       set paused_at = now(), paused_seconds = greatest(0, ceil(extract(epoch from step_ends_at - now())))::smallint,
           step_ends_at = null, version = version + 1, updated_at = now()
     where match_id = p_match_id;
  elsif p_action = 'resume' then
    if v.paused_at is null then raise exception 'The veto isn''t paused' using errcode = 'P0001'; end if;
    -- At least 15 seconds, so nobody comes back to a turn that's already gone.
    update public.map_vetoes
       set step_ends_at = now() + make_interval(secs => greatest(15, coalesce(paused_seconds, seconds))),
           paused_at = null, paused_seconds = null, version = version + 1, updated_at = now()
     where match_id = p_match_id;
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
                    and (x.action = 'pick' or d.action = 'ban')) then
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
    if d.action = 'pick' then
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
$$;

create function public.admin_save_veto_template(p_key text, p_seconds integer, p_steps jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.veto_templates;
  v_problem text := public.veto_template_problem(p_key, p_steps);
begin
  if not public.is_admin() then raise exception 'Only league staff can change the veto' using errcode = '42501'; end if;
  if v_problem is not null then raise exception '%', v_problem using errcode = 'P0001'; end if;
  if p_seconds is null or p_seconds not between 15 and 300 then
    raise exception 'The time per turn must be 15 to 300 seconds' using errcode = 'P0001';
  end if;
  select * into t from public.veto_templates where key = p_key for update;
  update public.veto_templates set seconds = p_seconds, steps = p_steps where key = p_key;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values ((select auth.uid()), case when public.is_owner() then 'owner' else 'admin' end, 'veto_order_saved', 'veto_templates', p_key,
          jsonb_build_object('seconds', t.seconds, 'steps', t.steps), jsonb_build_object('seconds', p_seconds, 'steps', p_steps));
end;
$$;

-- ---- 6. Reports follow the lineup ------------------------------------------------------------
create function public.veto_report_problem(p_match_id uuid, p_maps jsonb)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v public.map_vetoes;
  x jsonb;
  l jsonb;
  i integer := 0;
begin
  select * into v from public.map_vetoes where match_id = p_match_id;
  if not found then return null; end if;
  if v.status <> 'done' then return 'Finish the map veto first. It''s on the match page.'; end if;
  for x in select e from jsonb_array_elements(p_maps) with ordinality t(e, n) order by n loop
    i := i + 1;
    select e into l from jsonb_array_elements(v.lineup) e where e ->> 'number' = i::text;
    if l is not null and (x ->> 'mode_id' is distinct from l ->> 'mode_id' or x ->> 'map_id' is distinct from l ->> 'map_id') then
      return format('Map %s is %s on %s (from the map veto). If you played a different map, ask League Staff to change it first.',
                    i, l ->> 'mode', l ->> 'map');
    end if;
  end loop;
  return null;
end;
$$;

do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.submit_report_as(uuid, uuid, jsonb, public.submission_source)'::regprocedure);
  -- (Matched without line breaks: they can be stored as CRLF.)
  v_new := replace(v, 'for v_i in 1 .. v_n loop',
    E'-- With a map veto, the maps are the veto''s.\n'
    '  if public.veto_report_problem(p_match_id, v_maps) is not null then\n'
    '    raise exception ''%'', public.veto_report_problem(p_match_id, v_maps) using errcode = ''P0001'';\n'
    '  end if;\n\n  for v_i in 1 .. v_n loop');
  if v_new = v then raise exception 'submit_report_as: patch point not found'; end if;
  execute v_new;

  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action = ''veto_order_saved'' then\n'
    '      public.role_label(coalesce(p_actor_role, ''staff'')) || '' '' || coalesce(p_actor_name, ''unknown'') || '' changed the map veto for ''\n'
    '      || case p_row_id when ''bo3_regular'' then ''best-of-3 matches'' when ''bo3_quarterfinal'' then ''the quarterfinals''\n'
    '           when ''bo5'' then ''best-of-5 matches'' else ''best-of-7 matches'' end\n'
    '      || case when p_old ->> ''seconds'' <> p_new ->> ''seconds'' then '' (time per turn: '' || (p_old ->> ''seconds'') || '' → '' || (p_new ->> ''seconds'') || '' seconds)'' else '''' end\n'
    '    when p_action in (''veto_start'', ''veto_pause'', ''veto_resume'', ''veto_reset'', ''veto_override'', ''veto_complete'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''staff'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''veto_start'' then '' started'' when ''veto_pause'' then '' paused'' when ''veto_resume'' then '' resumed''\n'
    '           when ''veto_reset'' then '' restarted'' when ''veto_complete'' then '' finished'' else '' changed'' end\n'
    '      || '' the map veto of '' || public.audit_row_label(''matches'', p_row_id, null)\n'
    '      || case when p_action <> ''veto_override'' then ''''\n'
    '           when p_new ->> ''step'' = ''side'' then '': side on map '' || coalesce(p_new ->> ''map_number'', ''?'') || '', Team '' || coalesce(p_old ->> ''value'', ''?'') || '' → Team '' || coalesce(p_new ->> ''value'', ''?'')\n'
    '           else '': '' || coalesce(''map '' || (p_new ->> ''map_number''), ''a ban in '' || (p_new ->> ''mode''), ''a map'') || '', '' || coalesce(p_old ->> ''value'', ''?'') || '' → '' || coalesce(p_new ->> ''value'', ''?'') end\n'
    '      || ''. Reason: '' || coalesce(p_new ->> ''reason'', '''')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;

-- ---- 7. Grants and the job -------------------------------------------------------------------
revoke execute on function
  public.veto_template_for(public.matches), public.veto_turn_team(public.map_vetoes), public.veto_build_lineup(uuid),
  public.veto_apply(uuid, text, uuid, boolean), public.veto_play_absent(uuid), public.veto_changed(uuid),
  public.veto_start(uuid, boolean), public.veto_expire(uuid), public.veto_tick(), public.checkins_start_veto(),
  public.matches_stop_veto(), public.veto_act_as(uuid, uuid, integer, text), public.veto_report_problem(uuid, jsonb),
  public.veto_act(uuid, integer, text), public.veto_touch(uuid), public.admin_veto(uuid, text, text, jsonb),
  public.admin_save_veto_template(text, integer, jsonb), public.veto_problem(uuid),
  public.veto_template_problem(text, jsonb), public.veto_mode_order(text)
from public, anon, authenticated;
grant execute on function public.veto_act(uuid, integer, text), public.veto_touch(uuid), public.admin_veto(uuid, text, text, jsonb),
  public.admin_save_veto_template(text, integer, jsonb), public.veto_problem(uuid) to authenticated;
grant execute on function public.veto_act_as(uuid, uuid, integer, text), public.veto_problem(uuid) to service_role;

select cron.schedule('hsl-veto-tick', '10 seconds', $cron$set statement_timeout = '8s'; select public.veto_tick()$cron$);
