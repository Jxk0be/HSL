-- HSL plays best-of-3 series with a fixed mode per map: map 1 Hardpoint, map 2 Hijack,
-- map 3 Search & Destroy.
--
--   * series_wins_needed() = 2 and series_max_maps() = 3 are the one place the series length
--     lives in SQL. A report is 2 or 3 maps, first to 2, nothing after the decider.
--   * game_modes.series_slot (1..3, unique, admin-editable on Modes & maps) says which mode is
--     played on map N. When a slot is set, reports and admin results must use that mode for it.
--   * Forfeits count 2–0 (a double forfeit is a 0–2 loss for both) in match_results_v.
--   * The map pool is copied from BIL: 8 maps and which modes each is played in.

create function public.series_wins_needed()
returns integer
language sql
immutable
set search_path = ''
as $$ select 2 $$;

create function public.series_max_maps()
returns integer
language sql
immutable
set search_path = ''
as $$ select 3 $$;

alter table public.game_modes
  add column series_slot smallint unique check (series_slot between 1 and 3);
comment on column public.game_modes.series_slot is
  'The map number (1-3) this mode is always played on in a series; null = no fixed slot.';

-- The mode fixed for map p_n of a series (null if no active mode has that slot).
create function public.series_mode_for(p_n integer)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select id from public.game_modes where series_slot = p_n and active
$$;

-- ---------------------------------------------------------------------------
-- submit_report_as: best of 3, slot modes.
-- ---------------------------------------------------------------------------
create or replace function public.submit_report_as(
  p_actor uuid,
  p_match_id uuid,
  p_report jsonb,
  p_source public.submission_source default 'site'
)
returns public.match_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_team uuid;
  v_maps jsonb := coalesce(p_report -> 'maps', 'null'::jsonb);
  v_need integer := public.series_wins_needed();
  v_n integer;
  v_map jsonb;
  v_i integer;
  v_hs integer;
  v_as integer;
  v_slot uuid;
  v_home_wins integer := 0;
  v_away_wins integer := 0;
  v_out_maps jsonb := '[]'::jsonb;
  v_paths text[] := '{}';
  v_map_paths text[];
  v_prefix text;
  v_path text;
  v_status public.match_status;
begin
  if p_actor is null then
    raise exception 'Sign in to report a match' using errcode = '42501';
  end if;

  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0001';
  end if;
  v_team := case
              when public.is_captain_of_for(p_actor, m.home_team_id) then m.home_team_id
              when public.is_captain_of_for(p_actor, m.away_team_id) then m.away_team_id
            end;
  if v_team is null then
    raise exception 'Only a captain or co-captain of either team can report this match' using errcode = '42501';
  end if;
  if m.status in ('confirmed', 'forfeit', 'cancelled') then
    raise exception 'This match is already settled; open a dispute instead' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.disputes d where d.match_id = p_match_id and d.status = 'open') then
    raise exception 'A dispute is open on this match. Admins will settle it; add a comment to the dispute instead.' using errcode = 'P0001';
  end if;
  if m.scheduled_at > now() then
    raise exception 'Reporting opens at the scheduled match time' using errcode = 'P0001';
  end if;

  if jsonb_typeof(v_maps) <> 'array' then
    raise exception 'The report has no maps' using errcode = 'P0001';
  end if;
  v_n := jsonb_array_length(v_maps);
  if v_n < v_need or v_n > public.series_max_maps() then
    raise exception 'A series is % to % maps', v_need, public.series_max_maps() using errcode = 'P0001';
  end if;

  for v_i in 1 .. v_n loop
    v_map := v_maps -> (v_i - 1);

    -- Series maths: first to 2, nothing after it is decided, no ties.
    if v_home_wins = v_need or v_away_wins = v_need then
      raise exception 'Map % was played after the series was decided', v_i using errcode = 'P0001';
    end if;
    v_hs := public.report_int(v_map, 'home_score', format('Map %s home score', v_i), 100000);
    v_as := public.report_int(v_map, 'away_score', format('Map %s away score', v_i), 100000);
    if v_hs = v_as then
      raise exception 'Map % can''t end in a tie', v_i using errcode = 'P0001';
    end if;
    if v_hs > v_as then v_home_wins := v_home_wins + 1; else v_away_wins := v_away_wins + 1; end if;

    -- Mode (the slot's mode when one is set) and a map that is legal in it.
    if public.try_uuid(v_map ->> 'mode_id') is null
       or not exists (select 1 from public.game_modes where id = public.try_uuid(v_map ->> 'mode_id')) then
      raise exception 'Map %: choose a mode', v_i using errcode = 'P0001';
    end if;
    v_slot := public.series_mode_for(v_i);
    if v_slot is not null and v_slot <> (v_map ->> 'mode_id')::uuid then
      raise exception 'Map % is always %', v_i, (select name from public.game_modes where id = v_slot) using errcode = 'P0001';
    end if;
    if not exists (
      select 1 from public.map_modes
       where map_id = public.try_uuid(v_map ->> 'map_id') and mode_id = (v_map ->> 'mode_id')::uuid
    ) then
      raise exception 'Map %: that map isn''t played in that mode', v_i using errcode = 'P0001';
    end if;

    -- Screenshots: optional, but each one must be uploaded to this team's folder.
    v_prefix := format('matches/%s/%s/map%s-', p_match_id, v_team, v_i);
    if jsonb_typeof(coalesce(v_map -> 'screenshots', '[]'::jsonb)) <> 'array' then
      raise exception 'Map %: screenshots must be a list', v_i using errcode = 'P0001';
    end if;
    select coalesce(array_agg(x), '{}') into v_map_paths
      from jsonb_array_elements_text(coalesce(v_map -> 'screenshots', '[]'::jsonb)) x;
    if cardinality(v_map_paths) > 6 then
      raise exception 'Map %: at most 6 screenshots', v_i using errcode = 'P0001';
    end if;
    foreach v_path in array v_map_paths loop
      if left(v_path, length(v_prefix)) <> v_prefix
         or not exists (select 1 from storage.objects o where o.bucket_id = 'screenshots' and o.name = v_path) then
        raise exception 'Map %: a screenshot didn''t upload, add it again or remove it', v_i using errcode = 'P0001';
      end if;
    end loop;
    v_paths := v_paths || v_map_paths;

    v_out_maps := v_out_maps || jsonb_build_object(
      'number', v_i, 'mode_id', v_map ->> 'mode_id', 'map_id', v_map ->> 'map_id',
      'home_score', v_hs, 'away_score', v_as
    );
  end loop;

  if v_home_wins < v_need and v_away_wins < v_need then
    raise exception 'The series isn''t finished: one team needs % map wins', v_need using errcode = 'P0001';
  end if;

  insert into public.report_submissions (match_id, team_id, submitted_by, home_series, away_series, maps, player_stats, screenshot_paths, source)
  values (p_match_id, v_team, p_actor, v_home_wins, v_away_wins, v_out_maps, '[]'::jsonb, v_paths, p_source)
  on conflict (match_id, team_id) do update
     set submitted_by = excluded.submitted_by,
         submitted_at = now(),
         home_series = excluded.home_series,
         away_series = excluded.away_series,
         maps = excluded.maps,
         player_stats = '[]'::jsonb,
         screenshot_paths = excluded.screenshot_paths,
         source = excluded.source;

  select status into v_status from public.matches where id = p_match_id;
  return v_status;
end;
$$;

-- ---------------------------------------------------------------------------
-- admin_set_result: best of 3, slot modes.
-- ---------------------------------------------------------------------------
create or replace function public.admin_set_result(p_match_id uuid, p_maps jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_n integer := coalesce(jsonb_array_length(p_maps), 0);
  v_need integer := public.series_wins_needed();
  v_map jsonb;
  i integer;
  v_hs integer;
  v_as integer;
  v_slot uuid;
  v_h integer := 0;
  v_a integer := 0;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  perform public.undo_forfeit_counts(m);
  if v_n < v_need or v_n > public.series_max_maps() then
    raise exception 'A series is % to % maps', v_need, public.series_max_maps() using errcode = 'P0001';
  end if;

  for i in 1 .. v_n loop
    v_map := p_maps -> (i - 1);
    if v_h = v_need or v_a = v_need then
      raise exception 'Map % was played after the series was decided', i using errcode = 'P0001';
    end if;
    v_hs := public.report_int(v_map, 'home_score', format('Map %s home score', i), 100000);
    v_as := public.report_int(v_map, 'away_score', format('Map %s away score', i), 100000);
    if v_hs = v_as then
      raise exception 'Map % can''t end in a tie', i using errcode = 'P0001';
    end if;
    if public.try_uuid(v_map ->> 'mode_id') is null or public.try_uuid(v_map ->> 'map_id') is null then
      raise exception 'Map %: choose a mode and map', i using errcode = 'P0001';
    end if;
    v_slot := public.series_mode_for(i);
    if v_slot is not null and v_slot <> (v_map ->> 'mode_id')::uuid then
      raise exception 'Map % is always %', i, (select name from public.game_modes where id = v_slot) using errcode = 'P0001';
    end if;
    if v_hs > v_as then v_h := v_h + 1; else v_a := v_a + 1; end if;

    insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id, stats_status)
    values (p_match_id, i, (v_map ->> 'mode_id')::uuid, (v_map ->> 'map_id')::uuid, v_hs, v_as,
            case when v_hs > v_as then m.home_team_id else m.away_team_id end, 'confirmed')
    on conflict (match_id, map_number) do update
       set mode_id = excluded.mode_id, map_id = excluded.map_id, home_score = excluded.home_score,
           away_score = excluded.away_score, winner_team_id = excluded.winner_team_id;
  end loop;
  if v_h < v_need and v_a < v_need then
    raise exception 'The series isn''t finished: one team needs % map wins', v_need using errcode = 'P0001';
  end if;
  delete from public.match_maps where match_id = p_match_id and map_number > v_n;

  -- Map-level mismatches are superseded by this result.
  update public.stat_mismatches s
     set resolved_value = 'set by admin result', resolved_by = (select auth.uid()), resolved_at = now()
    from public.match_maps mm
   where mm.id = s.match_map_id and mm.match_id = p_match_id and s.kind = 'map_score' and s.resolved_at is null;

  update public.matches
     set status = 'confirmed', home_series = v_h, away_series = v_a,
         winner_team_id = case when v_h > v_a then m.home_team_id else m.away_team_id end,
         forfeit_team_id = null, double_forfeit = false, time_tbd = false, confirmed_at = now(), result_source = 'admin'
   where id = p_match_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- series_from_maps: first to 2.
-- ---------------------------------------------------------------------------
create or replace function public.series_from_maps(p_match_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m public.matches;
  r record;
  v_need integer := public.series_wins_needed();
  v_h integer := 0;
  v_a integer := 0;
  v_valid boolean := true;
begin
  select * into m from public.matches where id = p_match_id;
  for r in select winner_team_id from public.match_maps where match_id = p_match_id order by map_number loop
    if v_h = v_need or v_a = v_need or r.winner_team_id is null then
      v_valid := false;
    end if;
    if r.winner_team_id = m.home_team_id then v_h := v_h + 1;
    elsif r.winner_team_id = m.away_team_id then v_a := v_a + 1; end if;
  end loop;
  return jsonb_build_object('home', v_h, 'away', v_a, 'valid', v_valid and (v_h = v_need or v_a = v_need));
end;
$$;

-- ---------------------------------------------------------------------------
-- match_results_v: a forfeit is a 2–0 loss (double forfeit: 0–2 for both).
-- ---------------------------------------------------------------------------
create or replace view public.match_results_v
with (security_invoker = true)
as
select m.id as match_id,
       m.season_id,
       m.division_id,
       m.stage,
       m.playoff_round,
       m.week,
       m.scheduled_at,
       m.status,
       s.team_id,
       s.opponent_id,
       s.is_home,
       case
         when m.status = 'forfeit' then (not m.double_forfeit) and m.forfeit_team_id <> s.team_id
         else m.winner_team_id = s.team_id
       end as won,
       case
         when m.status = 'forfeit' then
           case when m.double_forfeit or m.forfeit_team_id = s.team_id then 0 else public.series_wins_needed() end
         when s.is_home then coalesce(m.home_series::integer, 0)
         else coalesce(m.away_series::integer, 0)
       end as maps_won,
       case
         when m.status = 'forfeit' then
           case when m.double_forfeit or m.forfeit_team_id = s.team_id then public.series_wins_needed() else 0 end
         when s.is_home then coalesce(m.away_series::integer, 0)
         else coalesce(m.home_series::integer, 0)
       end as maps_lost,
       coalesce((
         select case when s.is_home then mm.home_score - mm.away_score else mm.away_score - mm.home_score end
           from public.match_maps mm
          where mm.match_id = m.id and mm.home_score is not null and mm.away_score is not null
          order by mm.map_number desc
          limit 1
       ), 0) as deciding_diff
  from public.matches m
 cross join lateral (values (m.home_team_id, m.away_team_id, true), (m.away_team_id, m.home_team_id, false))
       s(team_id, opponent_id, is_home)
 where (m.status = 'confirmed' and m.winner_team_id is not null)
    or (m.status = 'forfeit' and (m.forfeit_team_id is not null or m.double_forfeit));

-- ---------------------------------------------------------------------------
-- Map pool (from BIL) and the series mode order.
-- ---------------------------------------------------------------------------
insert into public.game_modes (name, sort_order) values
  ('Hardpoint', 1), ('Hijack', 2), ('Search & Destroy', 3)
on conflict (name) do nothing;

update public.game_modes set series_slot = case name
    when 'Hardpoint' then 1 when 'Hijack' then 2 when 'Search & Destroy' then 3 end,
  sort_order = case name when 'Hardpoint' then 1 when 'Hijack' then 2 when 'Search & Destroy' then 3 end
 where name in ('Hardpoint', 'Hijack', 'Search & Destroy');

insert into public.maps (name) values
  ('Coal'), ('Lithium'), ('Lotus'), ('Munition'), ('Reactor'), ('Rooftops'), ('Sentry'), ('Silkworm')
on conflict (name) do nothing;

insert into public.map_modes (map_id, mode_id)
select mp.id, gm.id
  from (values
    ('Sentry', 'Hardpoint'), ('Lotus', 'Hardpoint'), ('Munition', 'Hardpoint'), ('Lithium', 'Hardpoint'),
    ('Rooftops', 'Hardpoint'), ('Reactor', 'Hardpoint'),
    ('Lotus', 'Hijack'), ('Lithium', 'Hijack'), ('Munition', 'Hijack'),
    ('Lotus', 'Search & Destroy'), ('Coal', 'Search & Destroy'), ('Munition', 'Search & Destroy'),
    ('Reactor', 'Search & Destroy'), ('Rooftops', 'Search & Destroy'), ('Silkworm', 'Search & Destroy')
  ) x(map_name, mode_name)
  join public.maps mp on mp.name = x.map_name
  join public.game_modes gm on gm.name = x.mode_name
on conflict do nothing;
