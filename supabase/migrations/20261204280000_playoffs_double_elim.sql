-- Playoffs (owner decisions, Dec 4, 2026):
--  * Standings rank by series win % (teams can play different numbers of matches), then map
--    differential, head-to-head, deciding-map rounds. Playoff seeds come from the same order.
--  * Best-of per match: matches.best_of (3, or 5 for the grand final and its reset).
--  * An 8-team double-elimination bracket (playoff_brackets + matches.bracket_slot): seeds and
--    each stage's deadline are set once (playoff_generate); every later match is created by
--    playoff_advance() when the results that feed it are in.

-- ---- 1. Standings by series win % ------------------------------------------------------------
drop function if exists public.division_standings(uuid, uuid);
create function public.division_standings(p_season_id uuid, p_division_id uuid default null)
returns table(rank integer, team_id uuid, name text, tag text, logo_url text, played integer, wins integer, losses integer,
              win_pct numeric, maps_won integer, maps_lost integer, map_diff integer, h2h_wins integer, deciding_diff integer,
              last5 text[], needs_admin_decision boolean)
language sql
stable
set search_path = ''
as $function$
  with t as (
    select id, name, tag, logo_url
      from public.teams
     where season_id = p_season_id and status = 'approved'
       -- null = the whole league (every approved team), not "teams without a division".
       and (p_division_id is null or division_id = p_division_id)
  ),
  r as (
    select * from public.match_results_v
     where season_id = p_season_id and stage = 'regular' and team_id in (select id from t)
  ),
  agg as (
    select t.id, t.name, t.tag, t.logo_url,
           count(r.match_id)::int as played,
           (count(r.match_id) filter (where r.won))::int as wins,
           (count(r.match_id) filter (where not r.won))::int as losses,
           coalesce(sum(r.maps_won), 0)::int as maps_won,
           coalesce(sum(r.maps_lost), 0)::int as maps_lost,
           coalesce(sum(r.deciding_diff), 0)::int as deciding_diff
      from t left join r on r.team_id = t.id
     group by t.id, t.name, t.tag, t.logo_url
  ),
  agg2 as (
    select a.*, a.maps_won - a.maps_lost as map_diff,
           case when a.played = 0 then 0::numeric else round(a.wins * 100.0 / a.played, 1) end as win_pct
      from agg a
  ),
  h2h as (
    select a.id,
           (select count(*) from r
             where r.team_id = a.id and r.won
               and r.opponent_id in (
                 select b.id from agg2 b where b.id <> a.id and b.win_pct = a.win_pct and b.map_diff = a.map_diff))::int as h2h_wins
      from agg2 a
  ),
  last5 as (
    select x.team_id, array_agg(case when x.won then 'W' else 'L' end order by x.scheduled_at desc) as last5
      from (select r.*, row_number() over (partition by r.team_id order by r.scheduled_at desc) as rn from r) x
     where x.rn <= 5
     group by x.team_id
  ),
  fin as (
    select a.*, h.h2h_wins, coalesce(l.last5, '{}') as last5
      from agg2 a join h2h h on h.id = a.id left join last5 l on l.team_id = a.id
  )
  select (row_number() over (order by f.win_pct desc, f.map_diff desc, f.h2h_wins desc, f.deciding_diff desc, f.wins desc, f.name))::int,
         f.id, f.name, f.tag, f.logo_url, f.played, f.wins, f.losses, f.win_pct, f.maps_won, f.maps_lost, f.map_diff,
         f.h2h_wins, f.deciding_diff, f.last5,
         f.played > 0 and exists (
           select 1 from fin g
            where g.id <> f.id and g.win_pct = f.win_pct and g.map_diff = f.map_diff
              and g.h2h_wins = f.h2h_wins and g.deciding_diff = f.deciding_diff
         )
    from fin f
   order by 1;
$function$;
grant execute on function public.division_standings(uuid, uuid) to anon, authenticated;

create or replace function public.try_timestamptz(p text)
returns timestamptz
language plpgsql
immutable
set search_path = ''
as $$
begin
  return p::timestamptz;
exception when others then
  return null;
end;
$$;

-- ---- 2. Best-of per match --------------------------------------------------------------------
alter table public.matches add column best_of smallint not null default 3;
alter table public.matches add constraint matches_best_of_check check (best_of in (3, 5));

create function public.wins_needed(p_best_of integer)
returns integer
language sql
immutable
set search_path = ''
as $$ select (coalesce(p_best_of, 3) + 1) / 2 $$;
grant execute on function public.wins_needed(integer) to anon, authenticated;

-- Forfeits count as a clean sweep of the match's length (2–0, or 3–0 in a best-of-5).
create or replace view public.match_results_v with (security_invoker = true) as
 SELECT m.id AS match_id,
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
        CASE
            WHEN m.status = 'forfeit'::public.match_status THEN NOT m.double_forfeit AND m.forfeit_team_id <> s.team_id
            ELSE m.winner_team_id = s.team_id
        END AS won,
        CASE
            WHEN m.status = 'forfeit'::public.match_status THEN
            CASE
                WHEN m.double_forfeit OR m.forfeit_team_id = s.team_id THEN 0
                ELSE public.wins_needed(m.best_of)
            END
            WHEN s.is_home THEN COALESCE(m.home_series::integer, 0)
            ELSE COALESCE(m.away_series::integer, 0)
        END AS maps_won,
        CASE
            WHEN m.status = 'forfeit'::public.match_status THEN
            CASE
                WHEN m.double_forfeit OR m.forfeit_team_id = s.team_id THEN public.wins_needed(m.best_of)
                ELSE 0
            END
            WHEN s.is_home THEN COALESCE(m.away_series::integer, 0)
            ELSE COALESCE(m.home_series::integer, 0)
        END AS maps_lost,
    COALESCE(( SELECT
                CASE
                    WHEN s.is_home THEN mm.home_score - mm.away_score
                    ELSE mm.away_score - mm.home_score
                END AS "case"
           FROM public.match_maps mm
          WHERE mm.match_id = m.id AND mm.home_score IS NOT NULL AND mm.away_score IS NOT NULL
          ORDER BY mm.map_number DESC
         LIMIT 1), 0) AS deciding_diff
   FROM public.matches m
     CROSS JOIN LATERAL ( VALUES (m.home_team_id,m.away_team_id,true), (m.away_team_id,m.home_team_id,false)) s(team_id, opponent_id, is_home)
  WHERE m.status = 'confirmed'::public.match_status AND m.winner_team_id IS NOT NULL OR m.status = 'forfeit'::public.match_status AND (m.forfeit_team_id IS NOT NULL OR m.double_forfeit);

-- ---- 3. Reports, results, caster sheets and map checks follow each match's best_of ---------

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
$function$;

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
  perform set_config('hal.no_audit', v_prev, true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, 'result_overridden', 'matches', p_match_id::text,
          v_old,
          jsonb_build_object('home_series', v_h, 'away_series', v_a, 'maps', public.result_maps_text(p_match_id), 'reason', v_reason));
end;
$function$;

CREATE OR REPLACE FUNCTION public.series_from_maps(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  r record;
  v_need integer;
  v_h integer := 0;
  v_a integer := 0;
  v_valid boolean := true;
begin
  select * into m from public.matches where id = p_match_id;
  v_need := public.wins_needed(m.best_of);
  for r in select winner_team_id from public.match_maps where match_id = p_match_id order by map_number loop
    if v_h = v_need or v_a = v_need or r.winner_team_id is null then
      v_valid := false;
    end if;
    if r.winner_team_id = m.home_team_id then v_h := v_h + 1;
    elsif r.winner_team_id = m.away_team_id then v_a := v_a + 1; end if;
  end loop;
  return jsonb_build_object('home', v_h, 'away', v_a, 'valid', v_valid and (v_h = v_need or v_a = v_need));
end;
$function$;

CREATE OR REPLACE FUNCTION public.caster_save_stats(p_match_id uuid, p_sheet jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  m public.matches;
  v_maps jsonb := coalesce(p_sheet -> 'maps', '[]'::jsonb);
  v_map jsonb;
  v_p jsonb;
  v_n int;
  v_side text;
  v_key text;
  v_seen_maps int[] := '{}';
  v_seen_keys text[];
  v_home int;
  v_away int;
  v_shots jsonb := '{}'::jsonb;
  v_path text;
  v_warnings text[] := '{}';
  v_lines int := 0;
  v_notes text := nullif(btrim(coalesce(p_sheet ->> 'notes', '')), '');
  v_role text;
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not (public.is_caster() or public.is_admin()) then
    raise exception 'Only casters, Admin and Staff can enter stats' using errcode = '42501';
  end if;
  if public.is_party_to_match(p_match_id) then
    raise exception 'Recused: you can''t enter stats for your own team''s match' using errcode = '42501';
  end if;
  if not public.can_enter_stats(p_match_id) then
    raise exception 'Another caster has this match. Ask them, or Admin/Staff, to enter the stats' using errcode = '42501';
  end if;
  if m.status in ('cancelled', 'forfeit') then
    raise exception 'This match has no stats: it was %', case m.status when 'forfeit' then 'forfeited' else 'canceled' end using errcode = 'P0001';
  end if;
  if m.time_tbd or m.scheduled_at > now() then
    raise exception 'Stats can be entered once the match has started' using errcode = 'P0001';
  end if;
  if jsonb_typeof(v_maps) <> 'array' then
    raise exception 'Malformed sheet' using errcode = 'P0001';
  end if;
  if v_notes is not null and length(v_notes) > 1000 then
    raise exception 'Notes are limited to 1000 characters' using errcode = 'P0001';
  end if;

  -- Validate everything before writing anything.
  for v_map in select * from jsonb_array_elements(v_maps) loop
    v_n := (v_map ->> 'number')::int;
    if v_n is null or v_n < 1 or v_n > m.best_of then
      raise exception 'Map numbers go from 1 to %', m.best_of using errcode = 'P0001';
    end if;
    if v_n = any (v_seen_maps) then
      raise exception 'Map % is in the sheet twice', v_n using errcode = 'P0001';
    end if;
    v_seen_maps := v_seen_maps || v_n;
    v_seen_keys := '{}';
    v_home := 0;
    v_away := 0;
    for v_p in select * from jsonb_array_elements(coalesce(v_map -> 'players', '[]'::jsonb)) loop
      v_key := v_p ->> 'key';
      v_side := v_p ->> 'side';
      if v_key is null or v_key !~ '^[0-9]{5,25}$' then
        raise exception 'Map %: choose a player for every row', v_n using errcode = 'P0001';
      end if;
      if v_side not in ('home', 'away') then
        raise exception 'Map %: every player needs a side', v_n using errcode = 'P0001';
      end if;
      if v_key = any (v_seen_keys) then
        raise exception 'Map %: a player is listed twice', v_n using errcode = 'P0001';
      end if;
      v_seen_keys := v_seen_keys || v_key;
      if not exists (select 1 from public.profiles where discord_id = v_key)
         and not exists (select 1 from public.server_members where discord_id = v_key) then
        raise exception 'Map %: unknown player. Pick them from the list', v_n using errcode = 'P0001';
      end if;
      if coalesce(jsonb_typeof(v_p -> 'kills'), '') <> 'number' or coalesce(jsonb_typeof(v_p -> 'deaths'), '') <> 'number' then
        raise exception 'Map %: kills and deaths are whole numbers from 0 to 300', v_n using errcode = 'P0001';
      end if;
      if (v_p ->> 'kills')::numeric <> trunc((v_p ->> 'kills')::numeric)
         or (v_p ->> 'deaths')::numeric <> trunc((v_p ->> 'deaths')::numeric)
         or (v_p ->> 'kills')::numeric not between 0 and 300
         or (v_p ->> 'deaths')::numeric not between 0 and 300 then
        raise exception 'Map %: kills and deaths are whole numbers from 0 to 300', v_n using errcode = 'P0001';
      end if;
      if v_side = 'home' then v_home := v_home + 1; else v_away := v_away + 1; end if;
    end loop;
    if v_home < 1 or v_away < 1 then
      raise exception 'Map %: enter at least one player for each team', v_n using errcode = 'P0001';
    end if;
    if v_home > 4 or v_away > 4 then
      raise exception 'Map %: at most 4 players per team', v_n using errcode = 'P0001';
    end if;
    if v_home < 4 or v_away < 4 then
      v_warnings := v_warnings || format('Map %s has %s and %s players (4 each expected).', v_n, v_home, v_away);
    end if;

    if jsonb_typeof(coalesce(v_map -> 'screenshots', '[]'::jsonb)) <> 'array'
       or jsonb_array_length(coalesce(v_map -> 'screenshots', '[]'::jsonb)) > 6 then
      raise exception 'Map %: at most 6 screenshots', v_n using errcode = 'P0001';
    end if;
    for v_path in select jsonb_array_elements_text(coalesce(v_map -> 'screenshots', '[]'::jsonb)) loop
      if v_path not like format('casters/%s/map%s-%%', p_match_id, v_n)
         or not exists (select 1 from storage.objects o where o.bucket_id = 'screenshots' and o.name = v_path) then
        raise exception 'Map %: upload screenshots through the stats page', v_n using errcode = 'P0001';
      end if;
    end loop;
    if jsonb_array_length(coalesce(v_map -> 'screenshots', '[]'::jsonb)) > 0 then
      v_shots := v_shots || jsonb_build_object(v_n::text, v_map -> 'screenshots');
    end if;
  end loop;

  -- A caster who enters stats for an unclaimed match takes it (like set_vod).
  if m.broadcast_by is null and not public.is_admin() then
    update public.matches set broadcast_by = v_uid where id = p_match_id;
  end if;

  -- Replace: derived row writes skip the per-row audit; one summary row is written below.
  perform set_config('hal.no_audit', 'on', true);
  delete from public.caster_map_stats where match_id = p_match_id;
  if jsonb_array_length(v_maps) = 0 then
    delete from public.caster_stat_sheets where match_id = p_match_id;
  else
    insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths, entered_by)
    select p_match_id,
           (mp ->> 'number')::smallint,
           case pl ->> 'side' when 'home' then m.home_team_id else m.away_team_id end,
           pl ->> 'key',
           (select p.id from public.profiles p where p.discord_id = pl ->> 'key'),
           (pl ->> 'kills')::int,
           (pl ->> 'deaths')::int,
           v_uid
      from jsonb_array_elements(v_maps) mp
     cross join lateral jsonb_array_elements(coalesce(mp -> 'players', '[]'::jsonb)) pl;
    get diagnostics v_lines = row_count;

    insert into public.caster_stat_sheets (match_id, entered_by, screenshot_paths, notes, saved_at)
    values (p_match_id, v_uid, v_shots, v_notes, now())
    on conflict (match_id) do update
       set entered_by = excluded.entered_by,
           screenshot_paths = excluded.screenshot_paths,
           notes = excluded.notes,
           saved_at = excluded.saved_at;
  end if;
  perform set_config('hal.no_audit', v_prev, true);

  select r.role::text into v_role
    from public.staff_roles r
   where r.user_id = v_uid
   order by case r.role when 'owner' then 1 when 'admin' then 2 else 3 end
   limit 1;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (v_uid, v_role, case when jsonb_array_length(v_maps) = 0 then 'stats_cleared' else 'stats_saved' end,
          'caster_stat_sheets', p_match_id::text, null,
          jsonb_build_object('maps', jsonb_array_length(v_maps), 'lines', v_lines));

  -- The #results post shows the top performer: refresh it once the result stands.
  if m.status = 'confirmed' then
    perform public.enqueue_notification('match_result', jsonb_build_object('match_id', p_match_id, 'status', m.status, 'reason', 'stats'));
  end if;

  return jsonb_build_object('maps', jsonb_array_length(v_maps), 'lines', v_lines, 'warnings', to_jsonb(v_warnings));
end;
$function$;

-- ---- 4. Double-elimination bracket -----------------------------------------------------------
alter table public.matches add column bracket_slot text;
create unique index matches_bracket_slot_once on public.matches (season_id, bracket_slot)
  where bracket_slot is not null and status <> 'cancelled';

-- The 8-team double-elimination layout. Sources: 'seed:n', 'W:<slot>' (winner), 'L:<slot>' (loser).
-- The losers bracket's round 2 is crossed (the WSF2 loser meets the LR1 survivor from the other
-- half) so nobody replays the team they just lost to. GF2 (the reset) is only played when the
-- losers-bracket team (GF away) wins the grand final. Mirrored by lib/bracket.ts.
create function public.playoff_slots()
returns table(slot text, round smallint, sort smallint, bracket text, name text, home_src text, away_src text, best_of smallint, deadline_key text)
language sql
immutable
set search_path = ''
as $$
  select x.slot, x.round::smallint, x.sort::smallint, x.bracket, x.name, x.home_src, x.away_src, x.best_of::smallint, x.deadline_key
    from (values
      ('WQF1', 1,  1, 'winners', 'Winners quarterfinal 1', 'seed:1', 'seed:8', 3, 'WQF'),
      ('WQF2', 1,  2, 'winners', 'Winners quarterfinal 2', 'seed:4', 'seed:5', 3, 'WQF'),
      ('WQF3', 1,  3, 'winners', 'Winners quarterfinal 3', 'seed:2', 'seed:7', 3, 'WQF'),
      ('WQF4', 1,  4, 'winners', 'Winners quarterfinal 4', 'seed:3', 'seed:6', 3, 'WQF'),
      ('WSF1', 2,  5, 'winners', 'Winners semifinal 1',    'W:WQF1', 'W:WQF2', 3, 'WSF'),
      ('WSF2', 2,  6, 'winners', 'Winners semifinal 2',    'W:WQF3', 'W:WQF4', 3, 'WSF'),
      ('LR1A', 2,  7, 'losers',  'Losers round 1, match 1', 'L:WQF1', 'L:WQF2', 3, 'LR1'),
      ('LR1B', 2,  8, 'losers',  'Losers round 1, match 2', 'L:WQF3', 'L:WQF4', 3, 'LR1'),
      ('LR2A', 3,  9, 'losers',  'Losers round 2, match 1', 'L:WSF2', 'W:LR1A', 3, 'LR2'),
      ('LR2B', 3, 10, 'losers',  'Losers round 2, match 2', 'L:WSF1', 'W:LR1B', 3, 'LR2'),
      ('WF',   4, 11, 'winners', 'Winners final',          'W:WSF1', 'W:WSF2', 3, 'WF'),
      ('LR3',  4, 12, 'losers',  'Losers round 3',         'W:LR2A', 'W:LR2B', 3, 'LR3'),
      ('LF',   5, 13, 'losers',  'Losers final',           'L:WF',   'W:LR3',  3, 'LF'),
      ('GF',   6, 14, 'final',   'Grand final',            'W:WF',   'W:LF',   5, 'GF'),
      ('GF2',  7, 15, 'final',   'Grand final reset',      'W:WF',   'W:LF',   5, 'GF2')
    ) as x(slot, round, sort, bracket, name, home_src, away_src, best_of, deadline_key);
$$;
grant execute on function public.playoff_slots() to anon, authenticated;

create table public.playoff_brackets (
  season_id uuid primary key references public.seasons (id) on delete cascade,
  division_id uuid references public.divisions (id) on delete set null,
  format text not null default 'double_elim_8' check (format = 'double_elim_8'),
  -- Team ids in seed order (seed 1 first).
  seeds uuid[] not null check (cardinality(seeds) = 8),
  -- { "WQF": ts, "WSF": ts, "LR1": ts, "LR2": ts, "WF": ts, "LR3": ts, "LF": ts, "GF": ts, "GF2": ts }
  deadlines jsonb not null,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.playoff_brackets enable row level security;
create policy playoff_brackets_read on public.playoff_brackets for select to anon, authenticated using (true);
grant select on public.playoff_brackets to anon, authenticated;
create trigger set_updated_at before update on public.playoff_brackets for each row execute function public.set_updated_at();
create trigger audit_staff_change after insert or delete or update on public.playoff_brackets for each row execute function public.audit_staff_change();

-- The team a source points at, or null while it isn't decided.
create function public.playoff_source_team(p_season_id uuid, p_seeds uuid[], p_src text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  x public.matches;
begin
  if p_src like 'seed:%' then
    return p_seeds[split_part(p_src, ':', 2)::int];
  end if;
  select * into x from public.matches
   where season_id = p_season_id and bracket_slot = split_part(p_src, ':', 2) and status in ('confirmed', 'forfeit');
  if not found or x.winner_team_id is null then
    return null;
  end if;
  if split_part(p_src, ':', 1) = 'W' then
    return x.winner_team_id;
  end if;
  return case when x.winner_team_id = x.home_team_id then x.away_team_id else x.home_team_id end;
end;
$$;
revoke execute on function public.playoff_source_team(uuid, uuid[], text) from public, anon, authenticated;

-- Creates every bracket match whose two teams are known, and fixes (or cancels) matches that
-- haven't started when an earlier result changed. Idempotent; slots run in feeding order, so one
-- pass settles a whole chain. Returns how many matches it created.
create function public.playoff_advance(p_season_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  b public.playoff_brackets;
  s record;
  x public.matches;
  gf public.matches;
  v_home uuid;
  v_away uuid;
  t uuid;
  v_pb timestamptz;
  v_week integer;
  v_starts date;
  v_tz text;
  v_n integer := 0;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  select * into b from public.playoff_brackets where season_id = p_season_id for update;
  if not found then
    return 0;
  end if;
  select starts_on, coalesce(timezone, 'America/New_York') into v_starts, v_tz from public.seasons where id = p_season_id;
  perform set_config('hal.playoff_advancing', 'on', true);
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);

  for s in select * from public.playoff_slots() order by sort loop
    v_home := public.playoff_source_team(p_season_id, b.seeds, s.home_src);
    v_away := public.playoff_source_team(p_season_id, b.seeds, s.away_src);
    if s.slot = 'GF2' then
      select * into gf from public.matches where season_id = p_season_id and bracket_slot = 'GF' and status <> 'cancelled';
      -- The reset is only played when the losers-bracket team (GF away) won the grand final.
      if gf.id is null or gf.status not in ('confirmed', 'forfeit') or gf.winner_team_id is distinct from gf.away_team_id then
        v_home := null;
        v_away := null;
      end if;
    end if;
    -- The better seed is home (picks first). In the finals the winners-bracket team is home.
    if v_home is not null and v_away is not null and s.bracket <> 'final'
       and array_position(b.seeds, v_away) < array_position(b.seeds, v_home) then
      t := v_home; v_home := v_away; v_away := t;
    end if;

    select * into x from public.matches where season_id = p_season_id and bracket_slot = s.slot and status <> 'cancelled';
    if x.id is null then
      if v_home is not null and v_away is not null then
        v_pb := coalesce(public.try_timestamptz(b.deadlines ->> s.deadline_key), now() + interval '7 days');
        v_week := greatest(1, ((date_trunc('week', v_pb at time zone v_tz))::date - date_trunc('week', v_starts::timestamp)::date) / 7 + 1);
        insert into public.matches (season_id, division_id, week, stage, playoff_round, bracket_slot, best_of,
                                    home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
        values (p_season_id, b.division_id, v_week, 'playoff', s.round, s.slot, s.best_of,
                v_home, v_away, v_pb, v_pb, true, v_pb)
        returning * into x;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'insert', 'matches', x.id::text, null,
                jsonb_build_object('stage', 'playoff', 'bracket_slot', s.slot, 'home_team_id', v_home, 'away_team_id', v_away,
                                   'best_of', s.best_of, 'play_by', v_pb, 'reason', s.name || ': both teams are known'));
        v_n := v_n + 1;
      end if;
    elsif x.status = 'scheduled' and not exists (select 1 from public.report_submissions where match_id = x.id) then
      if v_home is null or v_away is null then
        update public.matches set status = 'cancelled' where id = x.id;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'update', 'matches', x.id::text, jsonb_build_object('status', x.status),
                jsonb_build_object('status', 'cancelled', 'reason', s.name || ': an earlier result changed, so this match isn''t set any more'));
      elsif x.home_team_id <> v_home or x.away_team_id <> v_away then
        update public.matches set home_team_id = v_home, away_team_id = v_away where id = x.id;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'update', 'matches', x.id::text,
                jsonb_build_object('home_team_id', x.home_team_id, 'away_team_id', x.away_team_id),
                jsonb_build_object('home_team_id', v_home, 'away_team_id', v_away, 'reason', s.name || ': an earlier result changed'));
      end if;
    end if;
  end loop;

  perform set_config('hal.no_audit', v_prev_audit, true);
  perform set_config('hal.internal', v_prev_internal, true);
  perform set_config('hal.playoff_advancing', '', true);
  return v_n;
end;
$$;
revoke execute on function public.playoff_advance(uuid) from public, anon, authenticated;

create function public.matches_playoff_advance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.bracket_slot is not null
     and coalesce(current_setting('hal.playoff_advancing', true), '') <> 'on'
     and (old.status is distinct from new.status or old.winner_team_id is distinct from new.winner_team_id) then
    perform public.playoff_advance(new.season_id);
  end if;
  return null;
end;
$$;
create trigger matches_playoff_advance after update of status, winner_team_id on public.matches
  for each row execute function public.matches_playoff_advance();

-- Staff (Admin or Staff) set the seeds and each stage's deadline once. p_replace starts over, but
-- only while no bracket match has been played or reported.
create function public.playoff_generate(p_season_id uuid, p_seeds uuid[], p_deadlines jsonb, p_replace boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key text;
  v_division uuid;
begin
  if not public.is_admin() then
    raise exception 'Only league staff can set up the playoffs' using errcode = '42501';
  end if;
  if not exists (select 1 from public.seasons where id = p_season_id) then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  if cardinality(p_seeds) <> 8 or (select count(distinct x) from unnest(p_seeds) x) <> 8 then
    raise exception 'Pick 8 different teams for seeds 1 to 8' using errcode = 'P0001';
  end if;
  if (select count(*) from public.teams where id = any (p_seeds) and season_id = p_season_id and status = 'approved') <> 8 then
    raise exception 'Every seed must be an approved team in this season' using errcode = 'P0001';
  end if;
  foreach v_key in array array['WQF', 'WSF', 'LR1', 'LR2', 'WF', 'LR3', 'LF', 'GF', 'GF2'] loop
    if public.try_timestamptz(p_deadlines ->> v_key) is null then
      raise exception 'Set a deadline for every stage (% is missing)', v_key using errcode = 'P0001';
    end if;
  end loop;
  if exists (select 1 from public.matches where season_id = p_season_id and stage = 'playoff' and bracket_slot is null and status <> 'cancelled') then
    raise exception 'This season already has playoff matches made the old way. Remove them on Content → Matches first.' using errcode = 'P0001';
  end if;

  if exists (select 1 from public.playoff_brackets where season_id = p_season_id) then
    if not p_replace then
      raise exception 'The bracket is already set. Use Start over to replace it.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.matches m
                where m.season_id = p_season_id and m.bracket_slot is not null
                  and (m.status not in ('scheduled', 'cancelled') or exists (select 1 from public.report_submissions r where r.match_id = m.id))) then
      raise exception 'A playoff match has already been played or reported, so the bracket can''t start over' using errcode = 'P0001';
    end if;
    perform set_config('hal.internal', 'on', true);
    delete from public.matches where season_id = p_season_id and bracket_slot is not null;
    perform set_config('hal.internal', '', true);
    delete from public.playoff_brackets where season_id = p_season_id;
  end if;

  select division_id into v_division from public.teams where id = p_seeds[1];
  insert into public.playoff_brackets (season_id, division_id, seeds, deadlines, created_by)
  values (p_season_id, v_division, p_seeds, p_deadlines, auth.uid());
  return public.playoff_advance(p_season_id);
end;
$$;
revoke execute on function public.playoff_generate(uuid, uuid[], jsonb, boolean) from public, anon;
grant execute on function public.playoff_generate(uuid, uuid[], jsonb, boolean) to authenticated;
