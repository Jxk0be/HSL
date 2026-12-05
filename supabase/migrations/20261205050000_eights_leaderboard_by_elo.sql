-- 8s leaderboard: ranked players by Elo, then win %, then games played (owner decision, Dec 5, 2026; was win % first).
CREATE OR REPLACE FUNCTION public.eights_leaderboard(p_limit integer DEFAULT 15)
 RETURNS TABLE(user_id uuid, name text, discord_id text, wins bigint, losses bigint, played bigint, win_pct numeric, rating integer, ranked boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with lines as (
    select p.id, coalesce(p.activision_id, p.discord_username, 'Player') as name, p.discord_id,
           count(*) filter (where ep.team = m.winner) as wins,
           count(*) filter (where ep.team <> m.winner) as losses,
           count(*) as played
      from public.eights_players ep
      join public.eights_matches m on m.id = ep.match_id and m.status = 'confirmed'
      join public.profiles p on p.id = ep.user_id
     where ep.team is not null
     group by p.id
  )
  select l.id, l.name, l.discord_id, l.wins, l.losses, l.played,
         round(100.0 * l.wins / l.played, 1),
         coalesce(r.rating, public.eights_start_rating()),
         l.played >= public.eights_min_games()
    from lines l
    left join public.eights_ratings r on r.user_id = l.id
   order by 9 desc, 8 desc,
            case when l.played >= public.eights_min_games() then round(100.0 * l.wins / l.played, 1) end desc nulls last,
            6 desc, 2
   limit least(greatest(coalesce(p_limit, 15), 1), 100);
$function$;
