-- One player's 8s record and place, for the "8s rank" block on their public player page.
-- eights_standings() holds the leaderboard's order (Elo, then win %, games, name; owner decision, Dec 5, 2026)
-- with no row limit, so eights_leaderboard() and eights_player_card() can never disagree about a place.

create function public.eights_standings()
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
revoke execute on function public.eights_standings() from public, anon, authenticated;

create or replace function public.eights_leaderboard(p_limit integer default 15)
returns table (user_id uuid, name text, discord_id text, wins bigint, losses bigint, played bigint,
               win_pct numeric, rating integer, ranked boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select s.user_id, s.name, s.discord_id, s.wins, s.losses, s.played, s.win_pct, s.rating, s.ranked
    from public.eights_standings() s
   order by s.place
   limit least(greatest(coalesce(p_limit, 15), 1), 100);
$$;

-- No row for someone with no confirmed 8s game. iridescent_place is their place among players with
-- 10+ games (null with fewer), in the order apps/web/src/lib/eightsTiers.ts uses for Iridescent.
create function public.eights_player_card(p_user_id uuid)
returns table (played integer, wins integer, losses integer, win_pct numeric, rating integer,
               place integer, iridescent_place integer)
language sql
stable
security definer
set search_path = ''
as $$
  with s as (select * from public.eights_standings()),
  top as (
    select t.user_id, row_number() over (order by t.rating desc, t.played desc, t.user_id) as place
      from s t
     where t.played >= 10
  )
  select s.played::integer, s.wins::integer, s.losses::integer, s.win_pct, s.rating,
         s.place::integer, top.place::integer
    from s
    left join top on top.user_id = s.user_id
   where s.user_id = p_user_id;
$$;
revoke execute on function public.eights_player_card(uuid) from public;
grant execute on function public.eights_player_card(uuid) to anon, authenticated, service_role;
