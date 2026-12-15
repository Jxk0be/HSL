-- Free agents and divisions (Season 2 plan, docs/season2-divisions-plan.md, step 4).
--
-- * player_division(user): the division a player's rank belongs in for the active season (signups/regular/playoffs),
--   only when that season has 2+ divisions. The rank is the season snapshot (season_player_ranks) when there is
--   one, else the profile rank. Public: the rank itself is already public on profiles.
-- * free_agent_board gets p_division (filter) and returns division_id / division_name. Same rows and order as
--   before otherwise, so Season 1 (one division) sees nothing new: both columns are null.

create function public.player_division(p_user uuid)
returns uuid
language sql
stable security definer
set search_path = ''
as $$
  with s as (
    select s.id
      from public.seasons s
     where s.status in ('signups', 'regular', 'playoffs')
       and (select count(*) from public.divisions d where d.season_id = s.id) >= 2
  )
  select public.division_for_rank(
           s.id,
           coalesce((select r.rank from public.season_player_ranks r where r.season_id = s.id and r.user_id = p_user),
                    (select p.cod_rank from public.profiles p where p.id = p_user)))
    from s;
$$;
revoke all on function public.player_division(uuid) from public;
grant execute on function public.player_division(uuid) to anon, authenticated, service_role;

drop function public.free_agent_board(text, public.platform, text, integer, integer);

create function public.free_agent_board(
  p_search text default null,
  p_platform public.platform default null,
  p_role text default null,
  p_limit integer default 30,
  p_offset integer default 0,
  p_division uuid default null
)
returns table(
  id uuid, discord_username text, avatar_url text, activision_id text, platform public.platform,
  preferred_role text, availability text, note text, post_id uuid, posted_at timestamptz, total_count bigint,
  calling_card text, division_id uuid, division_name text
)
language sql
stable security definer
set search_path = ''
as $function$
  with viewer as (select (select auth.uid()) is not null as signed_in),
  rows as (
    select p.id,
           case when (select signed_in from viewer) then p.discord_username end as discord_username,
           p.avatar_url, p.activision_id, p.platform,
           fa.preferred_role, fa.availability, fa.note, fa.id as post_id, fa.updated_at as posted_at,
           p.created_at, p.calling_card,
           public.player_division(p.id) as division_id
      from public.profiles p
      left join public.free_agent_posts fa on fa.user_id = p.id and fa.active
     where p.is_free_agent
       and (p.banned_until is null or p.banned_until <= now())
       and public.is_profile_complete(p.id)
       and not public.integrity_restricted(p.id)
       and (p_platform is null or p.platform = p_platform)
       and (p_role is null or fa.preferred_role = p_role)
       and (
         coalesce(btrim(p_search), '') = ''
         or p.activision_id ilike public.like_pattern(p_search)
         or ((select signed_in from viewer) and p.discord_username ilike public.like_pattern(p_search))
       )
  ),
  filtered as (
    select r.* from rows r where p_division is null or r.division_id = p_division
  )
  select r.id, r.discord_username, r.avatar_url, r.activision_id, r.platform, r.preferred_role,
         r.availability, r.note, r.post_id, r.posted_at, count(*) over (), r.calling_card,
         r.division_id, d.name
    from filtered r
    left join public.divisions d on d.id = r.division_id
   order by (r.post_id is null), r.posted_at desc nulls last, r.created_at desc
   limit least(greatest(p_limit, 1), 60) offset greatest(p_offset, 0);
$function$;
revoke all on function public.free_agent_board(text, public.platform, text, integer, integer, uuid) from public;
grant execute on function public.free_agent_board(text, public.platform, text, integer, integer, uuid)
  to anon, authenticated, service_role;
