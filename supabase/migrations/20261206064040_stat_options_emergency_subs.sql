-- Caster stat editor: approved emergency subs for the match are listed with the team they play
-- for (next to that team's roster), flagged is_esub, so casters can pick them without searching.
-- The return type gains a column, so the function is dropped and recreated.

drop function public.stat_player_options(uuid, text);

/**
 * Registered players and server members merged by Discord id: both teams' current rosters and
 * the match's approved emergency subs first (team_id set, sub / emergency sub flagged), then
 * everyone else matching p_search (60 max). Casters, Admin and Staff only. player_key is the
 * Discord id.
 */
create function public.stat_player_options(p_match_id uuid, p_search text default null)
returns table (
  player_key   text,
  display_name text,
  user_id      uuid,
  team_id      uuid,
  is_sub       boolean,
  is_esub      boolean,
  registered   boolean,
  in_server    boolean,
  banned       boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_stats_staff() then
    raise exception 'Only casters, Admin and Staff can enter stats' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;

  return query
  with people as (
    select coalesce(p.discord_id, s.discord_id) as key,
           coalesce(p.activision_id, s.display_name, p.discord_username, 'Player') as name,
           p.id as uid,
           p.id is not null as reg,
           coalesce(s.in_server, false) as srv,
           coalesce(p.banned_until > now(), false) as ban,
           concat_ws(' ', p.activision_id, p.discord_username, s.display_name, s.username) as haystack
      from public.profiles p
      full join public.server_members s on s.discord_id = p.discord_id
     where coalesce(p.discord_id, s.discord_id) is not null
  ),
  roster as (
    select distinct on (z.user_id) z.user_id, z.team_id, z.sub, z.esub
      from (
        select tm.user_id, tm.team_id, tm.role = 'sub' as sub, false as esub, 0 as pri
          from public.team_members tm
         where tm.team_id in (m.home_team_id, m.away_team_id) and tm.left_at is null
        union all
        select rr.user_id, rr.team_id, true, true, 1
          from public.roster_requests rr
         where rr.match_id = p_match_id
           and rr.type = 'emergency_sub'
           and rr.status = 'approved'
           and rr.team_id in (m.home_team_id, m.away_team_id)
      ) z
     order by z.user_id, z.pri
  )
  select x.key, x.name, x.uid, r.team_id, coalesce(r.sub, false), coalesce(r.esub, false), x.reg, x.srv, x.ban
    from people x
    left join roster r on r.user_id = x.uid
   where r.team_id is not null
      or (v_q is not null and x.haystack ilike '%' || public.like_pattern(v_q) || '%')
   order by (r.team_id is null), r.team_id = m.away_team_id, coalesce(r.sub, false), coalesce(r.esub, false), lower(x.name)
   limit 60;
end;
$$;
revoke execute on function public.stat_player_options(uuid, text) from public, anon;
grant execute on function public.stat_player_options(uuid, text) to authenticated;
