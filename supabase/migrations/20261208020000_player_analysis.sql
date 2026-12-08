-- Control center → Analysis (Admin + Staff): every player's historical and career stats, to help
-- staff judge skill level. Read-only, built on stat_lines() (caster stats + imported Season 1
-- stats; confirmed, counted, non-preseason matches only), keyed by player_key so stats follow the
-- account across team and name changes. Nothing is archived per season: past seasons persist
-- because nothing resets, and new seasons flow in automatically. Career ratios are always computed
-- from summed kills/deaths/maps. Players hidden from the leaderboards are still listed (marked).

-- ---------------------------------------------------------------------------------------------
-- Internal helpers
-- ---------------------------------------------------------------------------------------------

/** Internal: why a player key is hidden from the leaderboards (null = not hidden). Mirrors leaderboard_is_hidden. */
create function public.analysis_hidden_reason(p_key text, p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select h.reason from public.leaderboard_hidden h
   where h.player_key = p_key
      or (p_user is not null and (
            h.user_id = p_user
            or h.imported_player_id in (select ip.id from public.imported_players ip where ip.user_id = p_user)
            or h.discord_id = (select p.discord_id from public.profiles p where p.id = p_user)))
   order by h.hidden_at desc
   limit 1;
$$;
revoke all on function public.analysis_hidden_reason(text, uuid) from public, anon, authenticated;

/** Internal: every name a player key has been seen under (Activision ID, Discord names, imported names). */
create function public.analysis_aliases(p_key text, p_user uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(array_agg(distinct n) filter (where n is not null and btrim(n) <> ''), '{}')
    from (
      select unnest(array[p.activision_id, p.discord_username]) as n
        from public.profiles p where p.id = p_user
      union all
      select unnest(array[sm.display_name, sm.username])
        from public.server_members sm
       where (p_user is not null and sm.user_id = p_user)
          or (p_key like 'm:%' and sm.public_id::text = substr(p_key, 3))
      union all
      select unnest(array[ip.name, ip.activision_id])
        from public.imported_players ip
       where (p_user is not null and ip.user_id = p_user)
          or (p_key like 'i:%' and ip.id::text = substr(p_key, 3))
    ) x;
$$;
revoke all on function public.analysis_aliases(text, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- The table: one row per person with at least one counted map (all-time or one season).
-- ---------------------------------------------------------------------------------------------
create function public.admin_player_analysis(p_season_id uuid default null)
returns table (
  player_key text, user_id uuid, kind text, name text, activision_id text, discord_username text,
  avatar_url text, calling_card text, aliases text[],
  team_id uuid, team_name text, team_tag text, team_logo_url text, team_names text[],
  seasons integer, maps integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric,
  matches integer, series_wins integer, series_losses integer, mvps integer, championships integer,
  recent_maps integer, recent_kills integer, recent_deaths integer, last_played timestamptz,
  hidden boolean, hidden_reason text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;

  return query
  with everything as materialized (select * from public.stat_lines()),
  l as materialized (select * from everything e where p_season_id is null or e.season_id = p_season_id),
  tot as (
    select l.player_key,
           (array_agg(l.user_id) filter (where l.user_id is not null))[1] as user_id,
           (array_agg(l.name order by l.scheduled_at desc))[1] as name,
           (array_agg(l.avatar_url order by l.scheduled_at desc))[1] as avatar_url,
           (array_agg(l.calling_card order by l.scheduled_at desc))[1] as calling_card,
           count(distinct l.season_id)::int as seasons,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           count(*) filter (where l.map_won)::int as map_wins,
           max(l.scheduled_at) as last_played
      from l group by l.player_key
  ),
  per_match as (
    select l.player_key, l.match_id, bool_or(l.match_won) as won, bool_or(l.match_won is not null) as decided
      from l group by l.player_key, l.match_id
  ),
  series as (
    select pm.player_key, count(*)::int as matches,
           count(*) filter (where pm.won)::int as wins,
           count(*) filter (where pm.decided and not pm.won)::int as losses
      from per_match pm group by pm.player_key
  ),
  -- MVP = best K/D in the match across both teams among players with 2+ maps (ties all count), as player_breakdown.
  match_ranks as (
    select l.match_id, l.player_key,
           rank() over (partition by l.match_id
                        order by sum(l.kills)::numeric / greatest(sum(l.deaths), 1) desc, sum(l.kills) desc) as rk
      from l group by l.match_id, l.player_key
    having count(*) >= 2
  ),
  mvps as (select r.player_key, count(*)::int as n from match_ranks r where r.rk = 1 group by r.player_key),
  recent as (
    select r.player_key, count(*)::int as maps, sum(r.kills)::int as kills, sum(r.deaths)::int as deaths
      from (select l.player_key, l.kills, l.deaths,
                   row_number() over (partition by l.player_key order by l.scheduled_at desc, l.map_number desc) as n
              from l) r
     where r.n <= 10
     group by r.player_key
  ),
  -- Championships: seasons whose champion is a team the player played for (stats) or was rostered on.
  played_for as (
    select distinct e.player_key, e.season_id, e.team_id from everything e
    union
    select t.player_key, tm.season_id, tm.team_id
      from tot t join public.team_members tm on tm.user_id = t.user_id
  ),
  champs as (
    select pf.player_key, count(distinct s.id)::int as n
      from played_for pf
      join public.seasons s on s.id = pf.season_id and s.champion_team_id = pf.team_id
     where p_season_id is null or s.id = p_season_id
     group by pf.player_key
  ),
  -- The team shown: their current roster spot in the running season, else (all-time) the team of
  -- their latest map, or (one season) the team they played the most maps for that season.
  latest_team as (
    select distinct on (l.player_key) l.player_key, l.team_id
      from l
     group by l.player_key, l.team_id
     order by l.player_key,
              case when p_season_id is null then 0 else count(*) end desc,
              max(l.scheduled_at) desc
  ),
  current_team as (
    select distinct on (tm.user_id) tm.user_id, tm.team_id
      from public.team_members tm
      join public.seasons s on s.id = tm.season_id and s.status in ('signups', 'regular', 'playoffs')
     where tm.left_at is null and (p_season_id is null or tm.season_id = p_season_id)
     order by tm.user_id, tm.joined_at desc
  ),
  team_list as (
    select x.player_key, array_agg(distinct x.label) as names
      from (select l.player_key, t.name || ' [' || t.tag || ']' as label
              from l join public.teams t on t.id = l.team_id) x
     group by x.player_key
  )
  select t.player_key,
         t.user_id,
         case when t.user_id is not null then 'player'
              when t.player_key like 'm:%' then 'member'
              when t.player_key like 'i:%' then 'imported'
              else 'other' end,
         t.name,
         p.activision_id,
         p.discord_username,
         t.avatar_url,
         t.calling_card,
         public.analysis_aliases(t.player_key, t.user_id),
         tm.id, tm.name, tm.tag, tm.logo_url,
         coalesce(tl.names, '{}'),
         t.seasons, t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2),
         t.map_wins,
         round(t.map_wins * 100.0 / t.maps, 1),
         coalesce(se.matches, 0), coalesce(se.wins, 0), coalesce(se.losses, 0),
         coalesce(mv.n, 0), coalesce(ch.n, 0),
         coalesce(rc.maps, 0), coalesce(rc.kills, 0), coalesce(rc.deaths, 0),
         t.last_played,
         hr.reason is not null,
         hr.reason
    from tot t
    left join public.profiles p on p.id = t.user_id
    left join current_team ct on ct.user_id = t.user_id
    left join latest_team lt on lt.player_key = t.player_key
    left join public.teams tm on tm.id = coalesce(ct.team_id, lt.team_id)
    left join team_list tl on tl.player_key = t.player_key
    left join series se on se.player_key = t.player_key
    left join mvps mv on mv.player_key = t.player_key
    left join champs ch on ch.player_key = t.player_key
    left join recent rc on rc.player_key = t.player_key
    left join lateral (select public.analysis_hidden_reason(t.player_key, t.user_id) as reason) hr on true
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name;
end;
$$;
revoke all on function public.admin_player_analysis(uuid) from public, anon;
grant execute on function public.admin_player_analysis(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- The player page: everything about one player key, as raw-ish rows the site aggregates per
-- selected season (lib/analysis.ts). Null when the key has no counted map.
-- ---------------------------------------------------------------------------------------------
create function public.admin_player_career(p_player_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_name text;
  v_result jsonb;
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;

  select (array_agg(s.user_id) filter (where s.user_id is not null))[1], (array_agg(s.name order by s.scheduled_at desc))[1]
    into v_user, v_name
    from public.stat_lines() s where s.player_key = p_player_key;
  if v_name is null then
    return null;
  end if;

  with everything as materialized (select * from public.stat_lines()),
  mine as materialized (select * from everything e where e.player_key = p_player_key),
  my_matches as (select distinct m.match_id from mine m),
  match_ranks as (
    select e.match_id, e.player_key,
           rank() over (partition by e.match_id
                        order by sum(e.kills)::numeric / greatest(sum(e.deaths), 1) desc, sum(e.kills) desc) as rk
      from everything e
     where e.match_id in (select match_id from my_matches)
     group by e.match_id, e.player_key
    having count(*) >= 2
  ),
  roster as (
    select tm.season_id, tm.team_id, tm.role::text as role, tm.joined_at, tm.left_at, tm.is_emergency,
           t.captain_id = v_user as is_captain, t.co_captain_id = v_user as is_co_captain, 'roster' as source
      from public.team_members tm join public.teams t on t.id = tm.team_id
     where v_user is not null and tm.user_id = v_user
    union all
    select t.season_id, ip.team_id, ip.role::text, ip.imported_at, null::timestamptz, false,
           ip.is_captain, false, 'import'
      from public.imported_players ip join public.teams t on t.id = ip.team_id
     where (v_user is not null and ip.user_id = v_user)
        or (p_player_key like 'i:%' and ip.id::text = substr(p_player_key, 3))
  ),
  season_ids as (
    select distinct m.season_id from mine m union select r.season_id from roster r
  ),
  team_ids as (
    select m.team_id from mine m union select m.opponent_id from mine m union select r.team_id from roster r
  ),
  boards as (
    select s.id as season_id, b.player_key, b.kills, b.ord,
           least(5, greatest(1, ceil(max(b.maps_played) over (partition by s.id) / 2.0)))::int as min_maps,
           b.maps_played
      from season_ids si
      join public.seasons s on s.id = si.season_id
      cross join lateral public.season_leaderboard(s.id) with ordinality as b(player_key, user_id, name, avatar_url, calling_card,
                 team_id, team_name, team_tag, team_logo_url, maps_played, kills, deaths, kd, map_wins, win_pct,
                 incomplete, incomplete_reason, ord)
  ),
  ranked as (
    select bd.season_id, bd.player_key, bd.min_maps,
           row_number() over (partition by bd.season_id order by bd.ord) as rnk,
           count(*) over (partition by bd.season_id) as of_n
      from boards bd where bd.maps_played >= bd.min_maps
  )
  select jsonb_build_object(
    'player', jsonb_build_object(
      'player_key', p_player_key,
      'user_id', v_user,
      'kind', case when v_user is not null then 'player' when p_player_key like 'm:%' then 'member'
                   when p_player_key like 'i:%' then 'imported' else 'other' end,
      'name', v_name,
      'activision_id', p.activision_id,
      'discord_username', p.discord_username,
      'avatar_url', coalesce(p.avatar_url, (select m.avatar_url from mine m where m.avatar_url is not null order by m.scheduled_at desc limit 1)),
      'calling_card', p.calling_card,
      'aliases', to_jsonb(public.analysis_aliases(p_player_key, v_user)),
      'hidden_reason', public.analysis_hidden_reason(p_player_key, v_user)
    ),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
               'match_id', m.match_id, 'season_id', m.season_id, 'week', m.week, 'scheduled_at', m.scheduled_at,
               'map_number', m.map_number, 'mode', m.mode_name, 'map', m.map_name, 'team_id', m.team_id,
               'won', m.map_won, 'kills', m.kills, 'deaths', m.deaths)
             order by m.scheduled_at, m.map_number)
        from mine m), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'match_id', x.id, 'season_id', x.season_id, 'week', x.week, 'stage', x.stage,
               'bracket_slot', x.bracket_slot, 'best_of', x.best_of, 'scheduled_at', x.scheduled_at,
               'team_id', x.team_id, 'opponent_id', x.opponent_id,
               'team_series', case when x.home_team_id = x.team_id then x.home_series else x.away_series end,
               'opponent_series', case when x.home_team_id = x.team_id then x.away_series else x.home_series end,
               'won', x.won,
               'mvp', exists (select 1 from match_ranks r where r.match_id = x.id and r.player_key = p_player_key and r.rk = 1))
             order by x.scheduled_at desc)
        from (select mt.id, mt.season_id, mt.week, mt.stage, mt.bracket_slot, mt.best_of, mt.scheduled_at,
                     mt.home_team_id, mt.home_series, mt.away_series,
                     (array_agg(m.team_id))[1] as team_id, (array_agg(m.opponent_id))[1] as opponent_id,
                     bool_or(m.match_won) as won
                from mine m join public.matches mt on mt.id = m.match_id
               group by mt.id) x), '[]'::jsonb),
    'teams', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url,
                                          'season_id', t.season_id, 'status', t.status))
        from public.teams t where t.id in (select team_id from team_ids)), '[]'::jsonb),
    'roster', coalesce((
      select jsonb_agg(jsonb_build_object('season_id', r.season_id, 'team_id', r.team_id, 'role', r.role,
                                          'joined_at', r.joined_at, 'left_at', r.left_at, 'is_emergency', r.is_emergency,
                                          'is_captain', coalesce(r.is_captain, false),
                                          'is_co_captain', coalesce(r.is_co_captain, false), 'source', r.source)
             order by r.joined_at)
        from roster r), '[]'::jsonb),
    'seasons', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', s.id, 'name', s.name, 'status', s.status, 'starts_on', s.starts_on,
               'champion_team_id', s.champion_team_id,
               'champion', s.champion_team_id is not null and (
                  exists (select 1 from mine m where m.season_id = s.id and m.team_id = s.champion_team_id)
                  or exists (select 1 from roster r where r.season_id = s.id and r.team_id = s.champion_team_id)),
               'rank', (select rk.rnk from ranked rk where rk.season_id = s.id and rk.player_key = p_player_key),
               'ranked_of', (select max(rk.of_n) from ranked rk where rk.season_id = s.id),
               'min_maps', (select max(bd.min_maps) from boards bd where bd.season_id = s.id))
             order by s.starts_on nulls last, s.created_at)
        from public.seasons s where s.id in (select season_id from season_ids)), '[]'::jsonb)
  )
  into v_result
  from (select 1) one
  left join public.profiles p on p.id = v_user;

  return v_result;
end;
$$;
revoke all on function public.admin_player_career(text) from public, anon;
grant execute on function public.admin_player_career(text) to authenticated;
