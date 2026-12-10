-- The leaderboard's team column shows the player's own team (Dec 9, 2026).
-- It used to be the team they played the most maps for that season, so a player who subbed for
-- another team (Season 1 had several) could be listed under that team instead of their own.
-- Now: their active roster spot that season (not an emergency spot), else the team they played
-- the most maps for (ties: latest), as before.

create or replace function public.season_leaderboard(p_season_id uuid)
returns table(
  player_key text, user_id uuid, name text, avatar_url text, calling_card text,
  team_id uuid, team_name text, team_tag text, team_logo_url text,
  maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer,
  win_pct numeric, incomplete boolean, incomplete_reason text
)
language sql
stable
security definer
set search_path = ''
as $function$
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
