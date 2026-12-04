-- division_standings(season, null) now means the whole league. It used to mean "teams with no
-- division", so once Season 1's teams were imported into a division, every page that asks for
-- league-wide standings (leaderboard Teams tab, Home, team page, dashboard, team cards) came back
-- empty. HSL has one division, so the league table and the division table are the same.

CREATE OR REPLACE FUNCTION public.division_standings(p_season_id uuid, p_division_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(rank integer, team_id uuid, name text, tag text, logo_url text, played integer, wins integer, losses integer, maps_won integer, maps_lost integer, map_diff integer, h2h_wins integer, deciding_diff integer, last5 text[], needs_admin_decision boolean)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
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
    select a.*, a.maps_won - a.maps_lost as map_diff from agg a
  ),
  h2h as (
    select a.id,
           (select count(*) from r
             where r.team_id = a.id and r.won
               and r.opponent_id in (
                 select b.id from agg2 b where b.id <> a.id and b.wins = a.wins and b.map_diff = a.map_diff))::int as h2h_wins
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
  select (row_number() over (order by f.wins desc, f.map_diff desc, f.h2h_wins desc, f.deciding_diff desc, f.name))::int,
         f.id, f.name, f.tag, f.logo_url, f.played, f.wins, f.losses, f.maps_won, f.maps_lost, f.map_diff,
         f.h2h_wins, f.deciding_diff, f.last5,
         f.played > 0 and exists (
           select 1 from fin g
            where g.id <> f.id and g.wins = f.wins and g.map_diff = f.map_diff
              and g.h2h_wins = f.h2h_wins and g.deciding_diff = f.deciding_diff
         )
    from fin f
   order by 1;
$function$;
