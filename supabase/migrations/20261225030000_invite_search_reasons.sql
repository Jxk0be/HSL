-- The invite search said "No players without a team match" for anyone it leaves out (a rank that can't
-- play, an unfinished profile, already on a team …). This returns those matches with the reason.
-- It covers the same people as invitable_players() leaves out: keep the two in step.
create function public.invite_search_blocked(p_search text, p_limit integer default 5)
returns table (id uuid, discord_username text, avatar_url text, activision_id text, reason text)
language sql
stable security definer
set search_path = ''
as $$
  with matches as (
    select p.*,
           (lower(btrim(p_search)) in (lower(p.activision_id), lower(split_part(p.activision_id, '#', 1)), lower(p.discord_username))) as exact
      from public.profiles p
     where (select auth.uid()) is not null
       and length(btrim(coalesce(p_search, ''))) >= 2
       and p.id <> (select auth.uid())
       and (p.activision_id ilike public.like_pattern(p_search) or p.discord_username ilike public.like_pattern(p_search))
  ), reasons as (
    select m.id, m.discord_username, m.avatar_url, m.activision_id, m.exact,
           case
             when not m.is_player then 'This account doesn''t play in the league.'
             when m.banned_until > now() then 'Banned from the league.'
             when on_team.name is not null then format('Already on %s this season.', on_team.name)
             when public.integrity_restricted(m.id) then 'Restricted from joining a team until league Admins review their placement.'
             when m.activision_id is null or m.platform is null then 'Their profile isn''t finished. They need to add their Activision ID, platform and rank.'
             when m.cod_rank is null then 'They haven''t set their rank on their profile yet.'
             when m.cod_rank = 'crimson' and public.crimson_tier_required()
               then 'They need to choose their Crimson tier (1, 2 or 3) on their profile.'
             when m.cod_rank = 'iridescent' and m.rank_exception_at is null and public.iridescent_exception_required()
               then 'Iridescent players need an exception approved by Staff first (rule 2.9).'
             when m.cod_rank in ('bronze', 'silver', 'top250')
               then format('Their profile rank is %s, which can''t play in the league (rule 2.8). If that''s wrong, they can change it on their profile.',
                           public.rank_label(m.cod_rank::text))
             when not public.is_profile_complete(m.id) then 'Their profile isn''t finished.'
           end as reason
      from matches m
      left join lateral (
        select t.name
          from public.team_members tm
          join public.seasons s on s.id = tm.season_id
          join public.teams t on t.id = tm.team_id
         where tm.user_id = m.id and tm.left_at is null and not tm.is_emergency
           and s.status in ('signups', 'regular', 'playoffs')
         limit 1
      ) on_team on true
  )
  select r.id, r.discord_username, r.avatar_url, r.activision_id, r.reason
    from reasons r
   where r.reason is not null
   order by r.exact desc nulls last, coalesce(r.activision_id, r.discord_username)
   limit least(greatest(coalesce(p_limit, 5), 1), 20);
$$;
revoke all on function public.invite_search_blocked(text, integer) from public, anon;
grant execute on function public.invite_search_blocked(text, integer) to authenticated, service_role;
