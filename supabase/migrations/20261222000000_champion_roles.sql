-- Champion roles on Discord: a gold, display-only role ("Season 1 Champ") for the roster that won an ended
-- season, one per division when a season has several champions. discord-sync makes and gives the roles; this
-- keeps their ids and says who holds a title. Titles come from season_champions_v, holders from the roster the
-- season ended with, the same as championships everywhere else.

-- Written by discord-sync only. The bot's own bookkeeping, so it isn't audited.
create table public.champion_roles (
  season_id uuid not null references public.seasons (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,
  discord_role_id text not null,
  created_at timestamptz not null default now(),
  primary key (season_id, team_id)
);
create index champion_roles_team_idx on public.champion_roles (team_id);
alter table public.champion_roles enable row level security;
revoke all on public.champion_roles from anon, authenticated;
grant select, insert, update, delete on public.champion_roles to service_role;

-- Every title of an ended season with its role, oldest season first and the top division last (each new role
-- goes above the ones before it). division_name only when the season has several champions.
create function public.champion_titles()
returns table (season_id uuid, season_name text, division_name text, team_id uuid, discord_role_id text)
language sql stable security definer set search_path = '' as $$
  select c.season_id, s.name,
         case when count(*) over (partition by c.season_id) > 1 then d.name end,
         c.team_id, r.discord_role_id
    from public.season_champions_v c
    join public.seasons s on s.id = c.season_id and s.status = 'complete'
    left join public.divisions d on d.id = c.division_id
    left join public.champion_roles r on r.season_id = c.season_id and r.team_id = c.team_id
   order by s.ended_at nulls first, s.id, d.tier desc nulls first, d.name;
$$;

-- Who holds which champion role (one player, or everyone): the final roster, no emergency subs.
create function public.champion_role_holders(p_user_id uuid default null)
returns table (user_id uuid, discord_role_id text)
language sql stable security definer set search_path = '' as $$
  select tm.user_id, t.discord_role_id
    from public.champion_titles() t
    join public.team_members tm on tm.team_id = t.team_id and tm.left_at is null and not tm.is_emergency
   where t.discord_role_id is not null and (p_user_id is null or tm.user_id = p_user_id);
$$;

revoke all on function public.champion_titles() from public, anon, authenticated;
revoke all on function public.champion_role_holders(uuid) from public, anon, authenticated;
grant execute on function public.champion_titles() to service_role;
grant execute on function public.champion_role_holders(uuid) to service_role;
