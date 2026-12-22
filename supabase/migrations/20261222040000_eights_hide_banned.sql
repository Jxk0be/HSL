-- Banned players are left out of the 8s leaderboard (site and /8s leaderboard), so everyone below moves
-- up and Iridescent goes to the next player. Their games still count for the others, and they come back
-- by themselves when the ban ends or is lifted.
create or replace function public.eights_standings()
returns table (user_id uuid, name text, discord_id text, wins bigint, losses bigint, played bigint,
               win_pct numeric, rating integer, ranked boolean, place bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with lines as (
    select p.id, coalesce(p.activision_id, p.discord_username, 'Player') as name, p.discord_id,
           count(*) filter (where ep.team = m.winner) as wins,
           count(*) filter (where ep.team <> m.winner) as losses,
           count(*) as played
      from public.eights_players ep
      join public.eights_matches m on m.id = ep.match_id and m.status = 'confirmed'
      join public.profiles p on p.id = ep.user_id
     where ep.team is not null
       and (p.banned_until is null or p.banned_until <= now())
     group by p.id
  ),
  rated as (
    select l.*, round(100.0 * l.wins / l.played, 1) as win_pct,
           coalesce(r.rating, public.eights_start_rating()) as rating,
           l.played >= public.eights_min_games() as ranked
      from lines l
      left join public.eights_ratings r on r.user_id = l.id
  )
  select s.id, s.name, s.discord_id, s.wins, s.losses, s.played, s.win_pct, s.rating, s.ranked,
         row_number() over (order by s.ranked desc, s.rating desc,
                                     case when s.ranked then s.win_pct end desc nulls last,
                                     s.played desc, s.name, s.id)
    from rated s;
$$;
