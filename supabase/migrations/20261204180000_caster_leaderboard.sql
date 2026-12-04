-- Step 9: every player stat in the app comes from caster stats (caster_map_stats, step 8).
-- Captain-reported player_map_stats is no longer a source (the table stays, unused).
--
-- Players are keyed by profile id when registered, else by server_members.public_id (an opaque
-- id, so Discord ids never reach the public). Display names: Activision ID when registered, else
-- the Discord server display name. Only confirmed, non-preseason matches count, and only maps
-- that are in the result (a sheet with an extra map is flagged in the caster queue, not counted).
-- Score, avg score and +/- are gone from every public stat.

-- ---------------------------------------------------------------------------------------------
-- 1. An opaque public key for players who haven't signed in yet.
-- ---------------------------------------------------------------------------------------------
alter table public.server_members add column public_id uuid not null default gen_random_uuid();
alter table public.server_members add constraint server_members_public_id_key unique (public_id);

-- ---------------------------------------------------------------------------------------------
-- 2. Every counted stat line, one row per player per map (internal: no grants).
-- ---------------------------------------------------------------------------------------------
create function public.stat_lines()
returns table (
  player_key text, user_id uuid, name text, avatar_url text, calling_card text,
  team_id uuid, opponent_id uuid, match_id uuid, season_id uuid, week integer, scheduled_at timestamptz,
  map_number smallint, mode_name text, map_name text, map_won boolean, match_won boolean,
  kills integer, deaths integer
)
language sql
stable
security definer
set search_path = ''
as $$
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
         c.kills, c.deaths
    from public.caster_map_stats c
    join public.matches m on m.id = c.match_id and m.status = 'confirmed' and m.stage <> 'preseason'
    join public.match_maps mm on mm.match_id = c.match_id and mm.map_number = c.map_number
    left join public.game_modes g on g.id = mm.mode_id
    left join public.maps mp on mp.id = mm.map_id
    left join public.profiles p on p.id = c.user_id
    left join public.server_members sm on sm.discord_id = c.discord_id;
$$;
revoke all on function public.stat_lines() from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Season leaderboard: one row per player with caster stats in the season.
--    Team = the team they played the most maps for (ties: the latest).
-- ---------------------------------------------------------------------------------------------
drop function public.season_leaderboard(uuid);
create function public.season_leaderboard(p_season_id uuid)
returns table (
  player_key text, user_id uuid, name text, avatar_url text, calling_card text,
  team_id uuid, team_name text, team_tag text, team_logo_url text,
  maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric,
  incomplete boolean, incomplete_reason text
)
language sql
stable
security definer
set search_path = ''
as $$
  with l as (
    select * from public.stat_lines() s where s.season_id = p_season_id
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
    left join main_team mt on mt.player_key = t.player_key
    left join public.teams tm on tm.id = mt.team_id
    left join public.player_stat_flags f on f.season_id = p_season_id and f.user_id = t.user_id
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name;
$$;
revoke all on function public.season_leaderboard(uuid) from public;
grant execute on function public.season_leaderboard(uuid) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 4. One registered player's line per season (player page and dashboard). Replaces the
--    player_season_stats_v view.
-- ---------------------------------------------------------------------------------------------
drop view public.player_season_stats_v;
create function public.player_seasons(p_user_id uuid)
returns table (
  season_id uuid, season_name text, team_id uuid, team_name text, team_tag text,
  maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  with l as (
    select * from public.stat_lines() s where s.user_id = p_user_id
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
$$;
revoke all on function public.player_seasons(uuid) from public;
grant execute on function public.player_seasons(uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. A team's players (team page Stats tab): every line played for this team.
-- ---------------------------------------------------------------------------------------------
create function public.team_player_stats(p_team_id uuid)
returns table (
  player_key text, user_id uuid, name text, avatar_url text, calling_card text,
  maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric
)
language sql
stable
security definer
set search_path = ''
as $$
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
   where l.team_id = p_team_id
   group by l.player_key
   order by 9 desc, 7 desc;
$$;
revoke all on function public.team_player_stats(uuid) from public;
grant execute on function public.team_player_stats(uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Player of the week (bot, service role): best K/D with 2+ maps, ties by kills.
-- ---------------------------------------------------------------------------------------------
drop function public.week_top_players(timestamptz, timestamptz, integer);
create function public.week_top_players(p_from timestamptz, p_to timestamptz, p_limit integer default 3)
returns table (player_key text, user_id uuid, discord_id text, name text, team_tag text, maps integer, kills integer, deaths integer, kd numeric)
language sql
stable
security definer
set search_path = ''
as $$
  with l as (
    select * from public.stat_lines() s where s.scheduled_at >= p_from and s.scheduled_at < p_to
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
         coalesce(p.discord_id, sm.discord_id),
         t.name, tm.tag, t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2)
    from tot t
    left join public.profiles p on p.id = t.user_id
    left join public.server_members sm on 'm:' || sm.public_id::text = t.player_key
    left join main_team mt on mt.player_key = t.player_key
    left join public.teams tm on tm.id = mt.team_id
   where t.maps >= 2
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name
   limit least(greatest(coalesce(p_limit, 3), 1), 10);
$$;
revoke all on function public.week_top_players(timestamptz, timestamptz, integer) from public, anon, authenticated;
grant execute on function public.week_top_players(timestamptz, timestamptz, integer) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. Player page breakdown from caster stats. MVP = best K/D in the match (both teams, 2+ maps).
-- ---------------------------------------------------------------------------------------------
create or replace function public.player_breakdown(p_user_id uuid, p_season_id uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with lines as (
    select * from public.stat_lines() s
     where s.user_id = p_user_id and (p_season_id is null or s.season_id = p_season_id)
  ),
  per_match as (
    select match_id, max(scheduled_at) as scheduled_at, max(opponent_id::text)::uuid as opponent_id,
           bool_or(match_won) as won, bool_or(match_won is not null) as decided,
           sum(kills)::int as kills, sum(deaths)::int as deaths, count(*)::int as maps
      from lines group by match_id
  ),
  match_tops as (
    select a.match_id, a.player_key,
           rank() over (partition by a.match_id
                        order by sum(a.kills)::numeric / greatest(sum(a.deaths), 1) desc, sum(a.kills) desc) as rk
      from public.stat_lines() a
     where a.match_id in (select match_id from per_match)
     group by a.match_id, a.player_key
    having count(*) >= 2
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
        'mvps', (select count(*) from match_tops where player_key = p_user_id::text and rk = 1),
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
$$;
revoke all on function public.player_breakdown(uuid, uuid) from public;
grant execute on function public.player_breakdown(uuid, uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 8. Match page / #results: add the player key (unregistered players have no profile id).
-- ---------------------------------------------------------------------------------------------
drop function public.match_caster_stats(uuid);
create function public.match_caster_stats(p_match_id uuid)
returns table (map_number smallint, team_id uuid, player_key text, user_id uuid, player_name text, kills integer, deaths integer)
language sql
stable
security definer
set search_path = ''
as $$
  select c.map_number, c.team_id,
         coalesce(p.id::text, 'm:' || sm.public_id::text, 'l:' || c.id::text),
         p.id,
         coalesce(p.activision_id, sm.display_name, 'Player'),
         c.kills, c.deaths
    from public.caster_map_stats c
    join public.matches m on m.id = c.match_id and m.status = 'confirmed'
    left join public.profiles p on p.id = c.user_id
    left join public.server_members sm on sm.discord_id = c.discord_id
   where c.match_id = p_match_id
   order by c.map_number, c.team_id, c.kills desc;
$$;
revoke all on function public.match_caster_stats(uuid) from public;
grant execute on function public.match_caster_stats(uuid) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------------------------
-- 9. Account removal: caster stats and sheets are league history too.
-- ---------------------------------------------------------------------------------------------
create or replace function public.account_history(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(concat_ws(', ',
    case when exists (select 1 from public.player_map_stats where user_id = p_user)
           or exists (select 1 from public.caster_map_stats where user_id = p_user) then 'match stats' end,
    case when exists (select 1 from public.caster_stat_sheets where entered_by = p_user) then 'stat sheets they entered' end,
    case when exists (select 1 from public.report_submissions where submitted_by = p_user) then 'match reports' end,
    case when exists (select 1 from public.checkins where captain_id = p_user) then 'check-ins' end,
    case when exists (select 1 from public.disputes where opened_by = p_user)
           or exists (select 1 from public.dispute_evidence where added_by = p_user)
           or exists (select 1 from public.dispute_comments where author_id = p_user) then 'disputes' end,
    case when exists (select 1 from public.reschedule_requests where requested_by = p_user) then 'reschedule requests' end,
    case when exists (select 1 from public.roster_requests where requested_by = p_user) then 'emergency sub requests' end,
    case when exists (select 1 from public.penalties where issued_by = p_user) then 'penalties they issued' end,
    case when exists (select 1 from public.teams where captain_id = p_user) then 'a team they captain' end,
    case when exists (select 1 from public.eights_players where user_id = p_user) then '8s matches' end
  ), '');
$$;
