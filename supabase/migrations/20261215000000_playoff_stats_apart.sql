-- Playoff stats stay apart from regular-season stats (owner, Dec 15, 2026).
-- Caster stats from playoff matches no longer count toward any regular-season number: the season
-- leaderboard, team player stats, a player's season lines and breakdown, player of the week,
-- Player Analysis and Player Integrity. They are read on their own with p_stage = 'playoff' on
-- season_leaderboard / team_player_stats / player_seasons. XP, achievements, match MVPs and
-- match_caster_stats (one match) keep every stage.

-- 1. stat_lines() gains the match's stage (last column). Internal, no grants.
drop function public.stat_lines();

create function public.stat_lines()
 RETURNS TABLE(player_key text, user_id uuid, name text, avatar_url text, calling_card text, team_id uuid, opponent_id uuid, match_id uuid, season_id uuid, week integer, scheduled_at timestamp with time zone, map_number smallint, mode_name text, map_name text, map_won boolean, match_won boolean, kills integer, deaths integer, stage public.match_stage)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(p.id::text, 'm:' || sm.public_id::text, 'l:' || c.id::text),
         p.id,
         coalesce(p.activision_id, sm.display_name, 'Player'),
         coalesce(p.avatar_url, sm.avatar_url),
         p.calling_card,
         c.team_id,
         case when m.home_team_id = c.team_id then m.away_team_id else m.home_team_id end,
         m.id, m.season_id, m.week::int, m.scheduled_at,
         c.map_number, g.name, mp.name,
         mm.winner_team_id = c.team_id,
         case when m.winner_team_id is not null then m.winner_team_id = c.team_id end,
         c.kills, c.deaths, m.stage
    from public.caster_map_stats c
    join public.matches m on m.id = c.match_id and m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
    join public.match_maps mm on mm.match_id = c.match_id and mm.map_number = c.map_number
    left join public.game_modes g on g.id = mm.mode_id
    left join public.maps mp on mp.id = mm.map_id
    left join public.profiles p on p.id = c.user_id
    left join public.server_members sm on sm.discord_id = c.discord_id
  union all
  select coalesce(p.id::text, 'i:' || ip.id::text),
         p.id,
         coalesce(p.activision_id, ip.name),
         p.avatar_url,
         p.calling_card,
         s.team_id,
         case when m.home_team_id = s.team_id then m.away_team_id else m.home_team_id end,
         m.id, m.season_id, m.week::int, m.scheduled_at,
         s.map_number, g.name, mp.name,
         mm.winner_team_id = s.team_id,
         case when m.winner_team_id is not null then m.winner_team_id = s.team_id end,
         s.kills, s.deaths, m.stage
    from public.imported_map_stats s
    join public.imported_players ip on ip.id = s.imported_player_id
    join public.matches m on m.id = s.match_id and m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
    join public.match_maps mm on mm.match_id = s.match_id and mm.map_number = s.map_number
    left join public.game_modes g on g.id = mm.mode_id
    left join public.maps mp on mp.id = mm.map_id
    left join public.profiles p on p.id = ip.user_id;
$function$;
revoke all on function public.stat_lines() from public, anon, authenticated;

-- 2. Regular-season lines only. Internal, no grants.
create function public.regular_stat_lines()
 RETURNS TABLE(player_key text, user_id uuid, name text, avatar_url text, calling_card text, team_id uuid, opponent_id uuid, match_id uuid, season_id uuid, week integer, scheduled_at timestamp with time zone, map_number smallint, mode_name text, map_name text, map_won boolean, match_won boolean, kills integer, deaths integer, stage public.match_stage)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select * from public.stat_lines() s where s.stage = 'regular';
$function$;
revoke all on function public.regular_stat_lines() from public, anon, authenticated;

-- 3. Regular season only from now on.
CREATE OR REPLACE FUNCTION public.admin_player_analysis(p_season_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(player_key text, user_id uuid, kind text, name text, activision_id text, discord_username text, avatar_url text, calling_card text, aliases text[], team_id uuid, team_name text, team_tag text, team_logo_url text, team_names text[], seasons integer, maps integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric, matches integer, series_wins integer, series_losses integer, mvps integer, championships integer, recent_maps integer, recent_kills integer, recent_deaths integer, last_played timestamp with time zone, hidden boolean, hidden_reason text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;

  return query
  with everything as materialized (select * from public.regular_stat_lines()),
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
$function$;

CREATE OR REPLACE FUNCTION public.admin_player_career(p_player_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    from public.regular_stat_lines() s where s.player_key = p_player_key;
  if v_name is null then
    return null;
  end if;

  with everything as materialized (select * from public.regular_stat_lines()),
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
$function$;

CREATE OR REPLACE FUNCTION public.integrity_candidates(p_season_id uuid)
 RETURNS TABLE(user_id uuid, team_id uuid, division_id uuid, maps integer, kills integer, deaths integer, map_wins integer, kd_pct numeric, win_pct_pct numeric, score numeric, pool_size integer, has_higher boolean, has_lower boolean, flagged text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with season as (
    select s.id from public.seasons s where s.id = p_season_id and s.status in ('regular', 'playoffs')
  ),
  roster as (
    select distinct on (tm.user_id) tm.user_id, t.id as team_id, t.division_id
      from public.team_members tm
      join public.teams t on t.id = tm.team_id
     where tm.season_id = (select id from season) and tm.left_at is null and not tm.is_emergency
       and t.status = 'approved'
     order by tm.user_id, tm.joined_at desc
  ),
  stats as (
    select l.user_id, count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           (count(*) filter (where l.map_won))::int as map_wins
      from public.regular_stat_lines() l
     where l.season_id = (select id from season) and l.user_id is not null
     group by l.user_id
  ),
  base as (
    select r.user_id, r.team_id, r.division_id, s.maps, s.kills, s.deaths, s.map_wins,
           case when s.deaths = 0 then s.kills::numeric else s.kills::numeric / s.deaths end as kd,
           s.map_wins::numeric / s.maps as wp,
           coalesce(r.division_id::text, '-') as grp
      from roster r
      join stats s on s.user_id = r.user_id
     where s.maps >= public.integrity_min_maps()
  ),
  pct as (
    select b.*,
           (select count(*) from base o where o.grp = b.grp)::int as n,
           100.0 * ((select count(*) from base o where o.grp = b.grp and o.kd < b.kd)
                    + (select count(*) from base o where o.grp = b.grp and o.kd = b.kd) / 2.0)
             / (select count(*) from base o where o.grp = b.grp) as kd_pct,
           100.0 * ((select count(*) from base o where o.grp = b.grp and o.wp < b.wp)
                    + (select count(*) from base o where o.grp = b.grp and o.wp = b.wp) / 2.0)
             / (select count(*) from base o where o.grp = b.grp) as win_pct_pct
      from base b
  ),
  tiers as (
    select p.*,
           d.tier,
           exists (select 1 from public.divisions d2 where d2.season_id = (select id from season) and d.tier is not null and d2.tier < d.tier) as has_higher,
           exists (select 1 from public.divisions d2 where d2.season_id = (select id from season) and d.tier is not null and d2.tier > d.tier) as has_lower
      from pct p
      left join public.divisions d on d.id = p.division_id
  )
  select t.user_id, t.team_id, t.division_id, t.maps, t.kills, t.deaths, t.map_wins,
         round(t.kd_pct, 1), round(t.win_pct_pct, 1),
         round(0.65 * t.kd_pct + 0.35 * t.win_pct_pct, 1) as score,
         t.n, t.has_higher, t.has_lower,
         case
           when t.n < 5 then null
           when 0.65 * t.kd_pct + 0.35 * t.win_pct_pct >= case when t.has_higher then 90 else 95 end then 'high'
           when t.has_lower and 0.65 * t.kd_pct + 0.35 * t.win_pct_pct <= 10 then 'low'
         end
    from tiers t;
$function$;

CREATE OR REPLACE FUNCTION public.week_top_players(p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer DEFAULT 3)
 RETURNS TABLE(player_key text, user_id uuid, discord_id text, name text, team_tag text, maps integer, kills integer, deaths integer, kd numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with l as (
    select * from public.regular_stat_lines() s where s.scheduled_at >= p_from and s.scheduled_at < p_to
  ),
  tot as (
    select l.player_key,
           (array_agg(l.user_id) filter (where l.user_id is not null))[1] as user_id,
           (array_agg(l.name order by l.scheduled_at desc))[1] as name,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths
      from l group by l.player_key
  ),
  main_team as (
    select distinct on (l.player_key) l.player_key, l.team_id
      from l group by l.player_key, l.team_id
     order by l.player_key, count(*) desc, max(l.scheduled_at) desc
  )
  select t.player_key, t.user_id,
         coalesce(p.discord_id, sm.discord_id, ip.discord_id),
         t.name, tm.tag, t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2)
    from tot t
    left join public.profiles p on p.id = t.user_id
    left join public.server_members sm on 'm:' || sm.public_id::text = t.player_key
    left join public.imported_players ip on 'i:' || ip.id::text = t.player_key
    left join main_team mt on mt.player_key = t.player_key
    left join public.teams tm on tm.id = mt.team_id
   where t.maps >= 2
     and not public.leaderboard_is_hidden(t.player_key, t.user_id)
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name
   limit least(greatest(coalesce(p_limit, 3), 1), 10);
$function$;

CREATE OR REPLACE FUNCTION public.player_breakdown(p_user_id uuid, p_season_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with lines as (
    select * from public.regular_stat_lines() s
     where s.user_id = p_user_id and (p_season_id is null or s.season_id = p_season_id)
  ),
  per_match as (
    select match_id, max(scheduled_at) as scheduled_at, max(opponent_id::text)::uuid as opponent_id,
           bool_or(match_won) as won, bool_or(match_won is not null) as decided,
           sum(kills)::int as kills, sum(deaths)::int as deaths, count(*)::int as maps
      from lines group by match_id
  )
  select jsonb_build_object(
    'career', (
      select jsonb_build_object(
        'maps', count(*),
        'kills', coalesce(sum(kills), 0),
        'deaths', coalesce(sum(deaths), 0),
        'map_wins', count(*) filter (where map_won),
        'matches', (select count(*) from per_match),
        'wins', (select count(*) from per_match where won),
        'losses', (select count(*) from per_match where decided and not won),
        'mvps', (select count(*) from public.match_mvps() v where v.user_id = p_user_id and v.match_id in (select match_id from per_match)),
        'seasons', count(distinct season_id)
      ) from lines
    ),
    'weeks', coalesce((
      select jsonb_agg(jsonb_build_object('week', week, 'maps', maps, 'kills', kills, 'deaths', deaths) order by week)
        from (select week, count(*) as maps, sum(kills) as kills, sum(deaths) as deaths
                from lines group by week) w
    ), '[]'::jsonb),
    'modes', coalesce((
      select jsonb_agg(jsonb_build_object('name', mode_name, 'maps', maps, 'kills', kills, 'deaths', deaths, 'wins', wins) order by maps desc, mode_name)
        from (select coalesce(mode_name, 'Mode') as mode_name, count(*) as maps, sum(kills) as kills, sum(deaths) as deaths,
                     count(*) filter (where map_won) as wins
                from lines group by 1) x
    ), '[]'::jsonb),
    'maps', coalesce((
      select jsonb_agg(jsonb_build_object('name', map_name, 'maps', maps, 'kills', kills, 'deaths', deaths, 'wins', wins) order by maps desc, map_name)
        from (select coalesce(map_name, 'Map') as map_name, count(*) as maps, sum(kills) as kills, sum(deaths) as deaths,
                     count(*) filter (where map_won) as wins
                from lines group by 1) x
    ), '[]'::jsonb),
    'best_match', (
      select jsonb_build_object('match_id', pm.match_id, 'kills', pm.kills, 'deaths', pm.deaths,
                                'maps', pm.maps, 'won', pm.won, 'scheduled_at', pm.scheduled_at, 'opponent', t.name)
        from per_match pm left join public.teams t on t.id = pm.opponent_id
       order by pm.kills::numeric / greatest(pm.deaths, 1) desc, pm.kills desc limit 1
    )
  );
$function$;

-- 4. A stage to read: 'regular' (default) or 'playoff'.
drop function public.season_leaderboard(uuid);
drop function public.team_player_stats(uuid);
drop function public.player_seasons(uuid);

CREATE FUNCTION public.season_leaderboard(p_season_id uuid, p_stage text DEFAULT 'regular'::text)
 RETURNS TABLE(player_key text, user_id uuid, name text, avatar_url text, calling_card text, team_id uuid, team_name text, team_tag text, team_logo_url text, maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric, incomplete boolean, incomplete_reason text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with l as (
    select * from public.stat_lines() s where s.season_id = p_season_id and s.stage::text = coalesce(p_stage, 'regular')
  ),
  tot as (
    select l.player_key,
           (array_agg(l.user_id) filter (where l.user_id is not null))[1] as user_id,
           (array_agg(l.name order by l.scheduled_at desc))[1] as name,
           (array_agg(l.avatar_url order by l.scheduled_at desc))[1] as avatar_url,
           (array_agg(l.calling_card order by l.scheduled_at desc))[1] as calling_card,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           count(*) filter (where l.map_won)::int as wins
      from l group by l.player_key
  ),
  main_team as (
    select distinct on (l.player_key) l.player_key, l.team_id
      from l
     group by l.player_key, l.team_id
     order by l.player_key, count(*) desc, max(l.scheduled_at) desc
  ),
  roster_team as (
    select distinct on (tm.user_id) tm.user_id, tm.team_id
      from public.team_members tm
     where tm.season_id = p_season_id
       and tm.left_at is null
       and not tm.is_emergency
     order by tm.user_id, tm.joined_at desc
  )
  select t.player_key, t.user_id, t.name, t.avatar_url, t.calling_card,
         tm.id, tm.name, tm.tag, tm.logo_url,
         t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2),
         t.wins,
         round(t.wins * 100.0 / t.maps, 1),
         f.user_id is not null,
         case when f.user_id is not null then coalesce(nullif(btrim(f.note), ''), 'Marked incomplete by league staff') end
    from tot t
    left join roster_team rt on rt.user_id = t.user_id
    left join main_team mt on mt.player_key = t.player_key
    left join public.teams tm on tm.id = coalesce(rt.team_id, mt.team_id)
    left join public.player_stat_flags f on f.season_id = p_season_id and f.user_id = t.user_id
   where not public.leaderboard_is_hidden(t.player_key, t.user_id)
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name;
$function$;
revoke all on function public.season_leaderboard(uuid, text) from public;
grant execute on function public.season_leaderboard(uuid, text) to anon, authenticated, service_role;

CREATE FUNCTION public.team_player_stats(p_team_id uuid, p_stage text DEFAULT 'regular'::text)
 RETURNS TABLE(player_key text, user_id uuid, name text, avatar_url text, calling_card text, maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select l.player_key,
         (array_agg(l.user_id) filter (where l.user_id is not null))[1],
         (array_agg(l.name order by l.scheduled_at desc))[1],
         (array_agg(l.avatar_url order by l.scheduled_at desc))[1],
         (array_agg(l.calling_card order by l.scheduled_at desc))[1],
         count(*)::int, sum(l.kills)::int, sum(l.deaths)::int,
         round(sum(l.kills)::numeric / greatest(sum(l.deaths), 1), 2),
         count(*) filter (where l.map_won)::int,
         round(count(*) filter (where l.map_won) * 100.0 / count(*), 1)
    from public.stat_lines() l
   where l.team_id = p_team_id and l.stage::text = coalesce(p_stage, 'regular')
   group by l.player_key
   order by 9 desc, 7 desc;
$function$;
revoke all on function public.team_player_stats(uuid, text) from public;
grant execute on function public.team_player_stats(uuid, text) to anon, authenticated;

CREATE FUNCTION public.player_seasons(p_user_id uuid, p_stage text DEFAULT 'regular'::text)
 RETURNS TABLE(season_id uuid, season_name text, team_id uuid, team_name text, team_tag text, maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with l as (
    select * from public.stat_lines() s where s.user_id = p_user_id and s.stage::text = coalesce(p_stage, 'regular')
  ),
  main_team as (
    select distinct on (l.season_id) l.season_id, l.team_id
      from l group by l.season_id, l.team_id
     order by l.season_id, count(*) desc, max(l.scheduled_at) desc
  )
  select l.season_id, se.name, mt.team_id, tm.name, tm.tag,
         count(*)::int, sum(l.kills)::int, sum(l.deaths)::int,
         round(sum(l.kills)::numeric / greatest(sum(l.deaths), 1), 2),
         count(*) filter (where l.map_won)::int,
         round(count(*) filter (where l.map_won) * 100.0 / count(*), 1)
    from l
    join public.seasons se on se.id = l.season_id
    left join main_team mt on mt.season_id = l.season_id
    left join public.teams tm on tm.id = mt.team_id
   group by l.season_id, se.name, se.created_at, mt.team_id, tm.name, tm.tag
   order by se.created_at desc;
$function$;
revoke all on function public.player_seasons(uuid, text) from public;
grant execute on function public.player_seasons(uuid, text) to anon, authenticated;

-- 5. Match history keeps every stage and says which one, with the playoff slot.
drop function public.player_match_history(uuid);

create function public.player_match_history(p_user_id uuid)
 RETURNS TABLE(match_id uuid, scheduled_at timestamp with time zone, opponent text, won boolean, kills integer, deaths integer, maps integer, stage text, bracket_slot text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select l.match_id, max(l.scheduled_at), max(t.name), bool_or(l.match_won),
         sum(l.kills)::int, sum(l.deaths)::int, count(*)::int,
         max(l.stage::text), max(m.bracket_slot)
    from public.stat_lines() l
    join public.matches m on m.id = l.match_id
    left join public.teams t on t.id = l.opponent_id
   where l.user_id = p_user_id
   group by l.match_id
   order by 2 desc;
$function$;
revoke all on function public.player_match_history(uuid) from public;
grant execute on function public.player_match_history(uuid) to anon, authenticated;
