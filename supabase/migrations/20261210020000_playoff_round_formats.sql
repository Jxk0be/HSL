-- Playoff series lengths and mode orders (owner, Dec 10, 2026):
--  * Round 1 (quarterfinals): best of 3, Hardpoint → Search & Destroy → Hijack.
--  * Round 2 (semifinals): best of 5, CDL order: Hardpoint, S&D, Hijack, Hardpoint, S&D.
--  * Round 3 (the final): best of 7, CDL order: Hardpoint, S&D, Hijack, Hardpoint, S&D, Hijack, S&D.
-- Regular-season and preseason matches keep map 1 Hardpoint, map 2 Hijack, map 3 S&D.
-- Orders are written as game_modes.series_slot numbers (1 Hardpoint, 2 Hijack, 3 S&D), so the
-- modes stay admin-editable data. match_mode_slots(match) is the one definition: the report and
-- result checks use it here, and the site and bot read it.

alter table public.matches drop constraint matches_best_of_check;
alter table public.matches add constraint matches_best_of_check check (best_of = any (array[3, 5, 7]));
alter table public.matches drop constraint matches_home_series_check;
alter table public.matches add constraint matches_home_series_check check (home_series >= 0 and home_series <= 4);
alter table public.matches drop constraint matches_away_series_check;
alter table public.matches add constraint matches_away_series_check check (away_series >= 0 and away_series <= 4);
alter table public.match_maps drop constraint match_maps_map_number_check;
alter table public.match_maps add constraint match_maps_map_number_check check (map_number >= 1 and map_number <= 7);
alter table public.caster_map_stats drop constraint caster_map_stats_map_number_check;
alter table public.caster_map_stats add constraint caster_map_stats_map_number_check check (map_number >= 1 and map_number <= 7);
alter table public.imported_map_stats drop constraint imported_map_stats_map_number_check;
alter table public.imported_map_stats add constraint imported_map_stats_map_number_check check (map_number >= 1 and map_number <= 7);

-- The series_slot of each map's fixed mode, index 1 = map 1 (null = any mode), for a match.
create function public.match_mode_slots(p_match_id uuid)
returns smallint[]
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when m.bracket_slot like 'QF%' then array[1, 3, 2]::smallint[]
    when m.bracket_slot like 'SF%' then array[1, 3, 2, 1, 3]::smallint[]
    when m.bracket_slot = 'F' then array[1, 3, 2, 1, 3, 2, 3]::smallint[]
    else (select array_agg(case when n <= 3 then n end::smallint order by n) from generate_series(1, m.best_of) n)
  end
  from public.matches m
  where m.id = p_match_id;
$$;
grant execute on function public.match_mode_slots(uuid) to anon, authenticated;

-- The fixed mode for map n of a match, or null when any mode is allowed.
create function public.match_mode_for(p_match_id uuid, p_n integer)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select g.id from public.game_modes g
   where g.active and g.series_slot = (public.match_mode_slots(p_match_id))[p_n];
$$;
revoke execute on function public.match_mode_for(uuid, integer) from public, anon;
grant execute on function public.match_mode_for(uuid, integer) to authenticated;

-- Quarterfinals best of 3, semifinals best of 5, the final best of 7.
create or replace function public.playoff_slots()
returns table(slot text, round smallint, sort smallint, bracket text, name text, home_src text, away_src text, best_of smallint, deadline_key text)
language sql
immutable
set search_path = ''
as $$
  select x.slot, x.round::smallint, x.sort::smallint, x.bracket, x.name, x.home_src, x.away_src, x.best_of::smallint, x.deadline_key
    from (values
      ('QF1', 1, 1, 'main',  'Quarterfinal 1', 'seed:1', 'seed:8', 3, 'R1'),
      ('QF2', 1, 2, 'main',  'Quarterfinal 2', 'seed:4', 'seed:5', 3, 'R1'),
      ('QF3', 1, 3, 'main',  'Quarterfinal 3', 'seed:2', 'seed:7', 3, 'R1'),
      ('QF4', 1, 4, 'main',  'Quarterfinal 4', 'seed:3', 'seed:6', 3, 'R1'),
      ('SF1', 2, 5, 'main',  'Semifinal 1',    'W:QF1',  'W:QF2',  5, 'R2'),
      ('SF2', 2, 6, 'main',  'Semifinal 2',    'W:QF3',  'W:QF4',  5, 'R2'),
      ('F',   3, 7, 'final', 'Final',          'W:SF1',  'W:SF2',  7, 'R3')
    ) as x(slot, round, sort, bracket, name, home_src, away_src, best_of, deadline_key);
$$;

-- Reports and admin results check each map's mode against the match's own order.
CREATE OR REPLACE FUNCTION public.admin_set_result(p_match_id uuid, p_maps jsonb, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_n integer := coalesce(jsonb_array_length(p_maps), 0);
  v_need integer;
  v_map jsonb;
  i integer;
  v_hs integer;
  v_as integer;
  v_slot uuid;
  v_h integer := 0;
  v_a integer := 0;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
  v_old jsonb;
begin
  select * into m from public.matches where id = p_match_id for update;
  v_need := public.wins_needed(m.best_of);
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Give a reason. It goes in the public audit log.' using errcode = 'P0001';
  end if;
  if length(v_reason) > 500 then
    raise exception 'Keep the reason under 500 characters' using errcode = 'P0001';
  end if;
  v_old := jsonb_build_object('status', m.status, 'home_series', m.home_series, 'away_series', m.away_series,
                              'maps', public.result_maps_text(p_match_id));
  -- One readable audit row below replaces the per-row match / map changes.
  perform set_config('hal.no_audit', 'on', true);
  perform public.undo_forfeit_counts(m);
  if v_n < v_need or v_n > m.best_of then
    raise exception 'A series is % to % maps', v_need, m.best_of using errcode = 'P0001';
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
    v_slot := public.match_mode_for(p_match_id, i);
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
         forfeit_team_id = null, double_forfeit = false, time_tbd = false, confirmed_at = now(), result_source = 'admin',
         scheduled_at = case when m.time_tbd then least(m.scheduled_at, now()) else m.scheduled_at end
   where id = p_match_id;
  perform set_config('hal.no_audit', v_prev, true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, 'result_overridden', 'matches', p_match_id::text,
          v_old,
          jsonb_build_object('home_series', v_h, 'away_series', v_a, 'maps', public.result_maps_text(p_match_id), 'reason', v_reason));
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_report_as(p_actor uuid, p_match_id uuid, p_report jsonb, p_source submission_source DEFAULT 'site'::submission_source)
 RETURNS match_status
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_team uuid;
  v_maps jsonb := coalesce(p_report -> 'maps', 'null'::jsonb);
  v_need integer;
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
  v_need := public.wins_needed(m.best_of);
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
  if v_n < v_need or v_n > m.best_of then
    raise exception 'A series is % to % maps', v_need, m.best_of using errcode = 'P0001';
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
    v_slot := public.match_mode_for(p_match_id, v_i);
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
$function$;
