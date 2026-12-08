-- Player Integrity (Dec 8, 2026), part 2. Owner brief: during a running season (regular or
-- playoffs, never signups or the offseason) find players doing far better or far worse than the
-- division they play in, and list them for the Integrity Director, who contacts them (screen share
-- to show their previous CoD rank or CMG accounts) and either clears them ("Player is valid") or
-- restricts them from the season. A restricted player is taken off their team and can't join or be
-- invited to any team until an Admin lifts the restriction, optionally placing them in a division.
-- Nothing is automatic: flags only list players for review. Divisions themselves are not changed.
--
-- 1. Role: staff_roles 'integrity' ("Integrity Director"), is_integrity() = Integrity Director or Admin.
-- 2. Flags: integrity_candidates(season) (internal) compares each rostered player with 6+ counted
--    maps in the season against the other players of their team's division (stat_lines(): caster
--    + imported stats, confirmed, counted, non-preseason). Score = 65% K/D percentile + 35% map
--    win % percentile (ties count half; the Player Analysis formula). High flag: 90+ when a
--    higher division exists, 95+ in the top (or only) division (the league is capped at Crimson,
--    rule 2.8). Low flag: 10 or less, only when a lower division exists. Pool of 5+ players.
--    divisions.tier 1 is the top division.
-- 3. integrity_reviews (one per player per season; a cleared player isn't flagged again that
--    season) filled by integrity_refresh() (the bot hourly, or "Check now" on the site).
-- 4. integrity_restrictions (one active per player) + enforcement: separate triggers on
--    team_members (join), team_invites (invite) and free_agent_posts (post), and the lists
--    invitable_players / free_agent_board / can_emergency_sub skip restricted players. A lifted
--    restriction with a division placement limits that season's joins and invites to that division.
-- 5. Audit rows integrity_cleared / integrity_restricted / integrity_lifted with readable lines.
-- Every write goes through SECURITY DEFINER functions; the tables have RLS on and no policies.

-- ---------------------------------------------------------------------------------------------
-- 1. Role helpers and labels.
-- ---------------------------------------------------------------------------------------------
create or replace function public.role_label(p_role text)
 returns text
 language sql
 immutable
 set search_path to ''
as $function$
  select case p_role
           when 'owner' then 'Admin'
           when 'admin' then 'Staff'
           when 'integrity' then 'Integrity Director'
           when 'caster' then 'Caster'
           when 'system' then 'HSL bot'
           else initcap(coalesce(p_role, 'staff'))
         end;
$function$;

comment on function public.role_label(text) is
  'Display label for a staff_roles value: owner = Admin, admin = Staff, integrity = Integrity Director, caster = Caster. Mirrors apps/web/src/lib/roles.ts.';

/** Integrity Director or Admin: the Player Integrity tab. */
create function public.is_integrity()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.staff_roles
     where user_id = (select auth.uid()) and role in ('owner', 'integrity')
  );
$$;
revoke all on function public.is_integrity() from public, anon;
grant execute on function public.is_integrity() to authenticated, service_role;

/** The actor_role written on integrity audit rows. */
create function public.integrity_actor_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_owner() then 'owner' when public.has_role('integrity') then 'integrity' else 'admin' end;
$$;
revoke all on function public.integrity_actor_role() from public, anon, authenticated;

/** The running season (regular season or playoffs), or null. */
create function public.integrity_running_season()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select s.id from public.seasons s where s.status in ('regular', 'playoffs') order by s.created_at desc limit 1;
$$;
revoke all on function public.integrity_running_season() from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. Tables.
-- ---------------------------------------------------------------------------------------------
create table public.integrity_reviews (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- Where they played when flagged (snapshot).
  team_id uuid references public.teams (id) on delete set null,
  division_id uuid references public.divisions (id) on delete set null,
  direction text not null check (direction in ('high', 'low')),
  maps integer not null,
  kills integer not null,
  deaths integer not null,
  map_wins integer not null,
  kd_pct numeric not null,
  win_pct_pct numeric not null,
  score numeric not null,
  pool_size integer not null,
  flagged_at timestamptz not null default now(),
  status text not null default 'open' check (status in ('open', 'valid', 'restricted')),
  -- No foreign key on purpose: a second integrity_reviews → profiles key would make embeds ambiguous.
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_note text check (review_note is null or char_length(review_note) <= 500),
  -- The #integrity post (the bot; service role).
  discord_channel_id text,
  discord_message_id text,
  discord_claimed_at timestamptz,
  discord_outcome_at timestamptz,
  unique (season_id, user_id)
);
create index integrity_reviews_status_idx on public.integrity_reviews (status, flagged_at);
create index integrity_reviews_user_idx on public.integrity_reviews (user_id);
alter table public.integrity_reviews enable row level security;
comment on table public.integrity_reviews is
  'Player Integrity flags (one per player per season). No policies: read and write through integrity_* functions only.';

create table public.integrity_restrictions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  season_id uuid not null references public.seasons (id) on delete cascade,
  review_id uuid references public.integrity_reviews (id) on delete set null,
  -- The team they were taken off (null if they weren't on one).
  team_id uuid references public.teams (id) on delete set null,
  reason text not null check (char_length(btrim(reason)) between 1 and 500),
  created_by uuid,
  created_at timestamptz not null default now(),
  lifted_at timestamptz,
  lifted_by uuid,
  lift_note text check (lift_note is null or char_length(lift_note) <= 500),
  -- Admin's placement when lifting: joins and invites that season only in this division.
  placed_division_id uuid references public.divisions (id) on delete set null
);
create unique index integrity_restrictions_active_idx on public.integrity_restrictions (user_id) where lifted_at is null;
create index integrity_restrictions_review_idx on public.integrity_restrictions (review_id);
create index integrity_restrictions_season_idx on public.integrity_restrictions (season_id);
alter table public.integrity_restrictions enable row level security;
comment on table public.integrity_restrictions is
  'Players restricted from the season by Player Integrity. No policies: read and write through integrity_* functions only.';

-- ---------------------------------------------------------------------------------------------
-- 3. Restriction helpers and enforcement.
-- ---------------------------------------------------------------------------------------------
create function public.integrity_restricted(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.integrity_restrictions r where r.user_id = p_user_id and r.lifted_at is null);
$$;
revoke all on function public.integrity_restricted(uuid) from public, anon, authenticated;
grant execute on function public.integrity_restricted(uuid) to service_role;

/** The division an Admin placed this player in for this season when lifting a restriction (latest), or null. */
create function public.integrity_placed_division(p_user_id uuid, p_season_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select r.placed_division_id
    from public.integrity_restrictions r
   where r.user_id = p_user_id and r.season_id = p_season_id
     and r.lifted_at is not null and r.placed_division_id is not null
   order by r.lifted_at desc
   limit 1;
$$;
revoke all on function public.integrity_placed_division(uuid, uuid) from public, anon, authenticated;

/** Why this player can't join this team (restriction or placement), or null. */
create function public.integrity_join_block(p_user_id uuid, p_team_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_team public.teams;
  v_placed uuid;
begin
  if public.integrity_restricted(p_user_id) then
    return 'This player is restricted from joining a team until league Admins review their placement.';
  end if;
  select * into v_team from public.teams where id = p_team_id;
  if not found then
    return null;
  end if;
  v_placed := public.integrity_placed_division(p_user_id, v_team.season_id);
  if v_placed is not null and v_team.division_id is distinct from v_placed then
    return format('League Admins placed this player in the %s division. They can only join a team there this season.',
                  coalesce((select d.name from public.divisions d where d.id = v_placed), 'assigned'));
  end if;
  return null;
end;
$$;
revoke all on function public.integrity_join_block(uuid, uuid) from public, anon, authenticated;

create function public.team_members_integrity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_block text;
begin
  if new.left_at is null then
    v_block := public.integrity_join_block(new.user_id, new.team_id);
    if v_block is not null then
      raise exception '%', v_block using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.team_members_integrity() from public, anon, authenticated;
create trigger team_members_integrity before insert on public.team_members
  for each row execute function public.team_members_integrity();

create function public.team_invites_integrity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_block text;
begin
  if new.status = 'pending' then
    v_block := public.integrity_join_block(new.user_id, new.team_id);
    if v_block is not null then
      raise exception '%', v_block using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.team_invites_integrity() from public, anon, authenticated;
create trigger team_invites_integrity before insert on public.team_invites
  for each row execute function public.team_invites_integrity();

create function public.free_agent_posts_integrity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.active and (tg_op = 'INSERT' or not old.active) and public.integrity_restricted(new.user_id) then
    raise exception 'This account is restricted from joining a team until league Admins review their placement.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.free_agent_posts_integrity() from public, anon, authenticated;
create trigger free_agent_posts_integrity before insert or update on public.free_agent_posts
  for each row execute function public.free_agent_posts_integrity();

-- Lists: restricted players aren't offered to captains.
CREATE OR REPLACE FUNCTION public.can_emergency_sub(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.profiles p
     where p.id = p_user_id
       and (p.banned_until is null or p.banned_until <= now())
       and public.is_profile_complete(p.id)
       and not public.integrity_restricted(p.id)
       and not exists (
         select 1 from public.team_members tm
           join public.seasons s on s.id = tm.season_id
          where tm.user_id = p.id and tm.left_at is null and not tm.is_emergency
            and s.status in ('signups', 'regular', 'playoffs')
       )
  );
$function$;

CREATE OR REPLACE FUNCTION public.free_agent_board(p_search text DEFAULT NULL::text, p_platform platform DEFAULT NULL::platform, p_role text DEFAULT NULL::text, p_limit integer DEFAULT 30, p_offset integer DEFAULT 0)
 RETURNS TABLE(id uuid, discord_username text, avatar_url text, activision_id text, platform platform, preferred_role text, availability text, note text, post_id uuid, posted_at timestamp with time zone, total_count bigint, calling_card text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with viewer as (select (select auth.uid()) is not null as signed_in),
  rows as (
    select p.id,
           case when (select signed_in from viewer) then p.discord_username end as discord_username,
           p.avatar_url, p.activision_id, p.platform,
           fa.preferred_role, fa.availability, fa.note, fa.id as post_id, fa.updated_at as posted_at,
           p.created_at, p.calling_card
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
  )
  select r.id, r.discord_username, r.avatar_url, r.activision_id, r.platform, r.preferred_role,
         r.availability, r.note, r.post_id, r.posted_at, count(*) over (), r.calling_card
    from rows r
   order by (r.post_id is null), r.posted_at desc nulls last, r.created_at desc
   limit least(greatest(p_limit, 1), 60) offset greatest(p_offset, 0);
$function$;

CREATE OR REPLACE FUNCTION public.invitable_players(p_search text, p_limit integer DEFAULT 8)
 RETURNS TABLE(id uuid, discord_username text, avatar_url text, activision_id text, platform platform, listed boolean, calling_card text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.id, p.discord_username, p.avatar_url, p.activision_id, p.platform, p.is_free_agent, p.calling_card
    from public.profiles p
   where (select auth.uid()) is not null
     and length(btrim(coalesce(p_search, ''))) >= 2
     and p.id <> (select auth.uid())
     and (p.banned_until is null or p.banned_until <= now())
     and public.is_profile_complete(p.id)
     and not public.integrity_restricted(p.id)
     -- Not on a team in the current season.
     and not exists (
       select 1 from public.team_members tm
        join public.seasons s on s.id = tm.season_id
       where tm.user_id = p.id and tm.left_at is null and not tm.is_emergency
         and s.status in ('signups', 'regular', 'playoffs')
     )
     and (p.activision_id ilike public.like_pattern(p_search) or p.discord_username ilike public.like_pattern(p_search))
   order by p.is_free_agent desc, p.activision_id
   limit least(greatest(coalesce(p_limit, 8), 1), 20);
$function$;

-- ---------------------------------------------------------------------------------------------
-- 4. Flags.
-- ---------------------------------------------------------------------------------------------
/** Minimum counted maps in the season before a player can be flagged. */
create function public.integrity_min_maps()
returns integer
language sql
immutable
set search_path = ''
as $$ select 6 $$;

/**
 * Every rostered player in a running season with enough maps, scored against their division
 * (internal). flagged = 'high' / 'low' / null.
 */
create function public.integrity_candidates(p_season_id uuid)
returns table (
  user_id uuid, team_id uuid, division_id uuid, maps integer, kills integer, deaths integer, map_wins integer,
  kd_pct numeric, win_pct_pct numeric, score numeric, pool_size integer, has_higher boolean, has_lower boolean, flagged text
)
language sql
stable
security definer
set search_path = ''
as $$
  with season as (
    select s.id from public.seasons s where s.id = p_season_id and s.status in ('regular', 'playoffs')
  ),
  roster as (
    select distinct on (tm.user_id) tm.user_id, t.id as team_id, t.division_id
      from public.team_members tm
      join public.teams t on t.id = tm.team_id
     where tm.season_id = (select id from season) and tm.left_at is null and not tm.is_emergency
       and t.status = 'approved'
     order by tm.user_id, tm.joined_at desc
  ),
  stats as (
    select l.user_id, count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           (count(*) filter (where l.map_won))::int as map_wins
      from public.stat_lines() l
     where l.season_id = (select id from season) and l.user_id is not null
     group by l.user_id
  ),
  base as (
    select r.user_id, r.team_id, r.division_id, s.maps, s.kills, s.deaths, s.map_wins,
           case when s.deaths = 0 then s.kills::numeric else s.kills::numeric / s.deaths end as kd,
           s.map_wins::numeric / s.maps as wp,
           coalesce(r.division_id::text, '-') as grp
      from roster r
      join stats s on s.user_id = r.user_id
     where s.maps >= public.integrity_min_maps()
  ),
  pct as (
    select b.*,
           (select count(*) from base o where o.grp = b.grp)::int as n,
           100.0 * ((select count(*) from base o where o.grp = b.grp and o.kd < b.kd)
                    + (select count(*) from base o where o.grp = b.grp and o.kd = b.kd) / 2.0)
             / (select count(*) from base o where o.grp = b.grp) as kd_pct,
           100.0 * ((select count(*) from base o where o.grp = b.grp and o.wp < b.wp)
                    + (select count(*) from base o where o.grp = b.grp and o.wp = b.wp) / 2.0)
             / (select count(*) from base o where o.grp = b.grp) as win_pct_pct
      from base b
  ),
  tiers as (
    select p.*,
           d.tier,
           exists (select 1 from public.divisions d2 where d2.season_id = (select id from season) and d.tier is not null and d2.tier < d.tier) as has_higher,
           exists (select 1 from public.divisions d2 where d2.season_id = (select id from season) and d.tier is not null and d2.tier > d.tier) as has_lower
      from pct p
      left join public.divisions d on d.id = p.division_id
  )
  select t.user_id, t.team_id, t.division_id, t.maps, t.kills, t.deaths, t.map_wins,
         round(t.kd_pct, 1), round(t.win_pct_pct, 1),
         round(0.65 * t.kd_pct + 0.35 * t.win_pct_pct, 1) as score,
         t.n, t.has_higher, t.has_lower,
         case
           when t.n < 5 then null
           when 0.65 * t.kd_pct + 0.35 * t.win_pct_pct >= case when t.has_higher then 90 else 95 end then 'high'
           when t.has_lower and 0.65 * t.kd_pct + 0.35 * t.win_pct_pct <= 10 then 'low'
         end
    from tiers t;
$$;
revoke all on function public.integrity_candidates(uuid) from public, anon, authenticated;

/**
 * Adds a review for every newly flagged player in the running season (one per player per season;
 * a cleared or restricted player isn't flagged again that season). Returns how many were added.
 * The bot calls it hourly (service role); Integrity Directors use integrity_check_now().
 */
create function public.integrity_refresh()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_season uuid := public.integrity_running_season();
  v_added integer;
begin
  if v_season is null then
    return 0;
  end if;
  insert into public.integrity_reviews
    (season_id, user_id, team_id, division_id, direction, maps, kills, deaths, map_wins, kd_pct, win_pct_pct, score, pool_size)
  select v_season, c.user_id, c.team_id, c.division_id, c.flagged, c.maps, c.kills, c.deaths, c.map_wins,
         c.kd_pct, c.win_pct_pct, c.score, c.pool_size
    from public.integrity_candidates(v_season) c
   where c.flagged is not null
     and not public.integrity_restricted(c.user_id)
  on conflict (season_id, user_id) do nothing;
  get diagnostics v_added = row_count;
  return v_added;
end;
$$;
revoke all on function public.integrity_refresh() from public, anon, authenticated;
grant execute on function public.integrity_refresh() to service_role;

create function public.integrity_check_now()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  return public.integrity_refresh();
end;
$$;
revoke all on function public.integrity_check_now() from public, anon;
grant execute on function public.integrity_check_now() to authenticated;

/** The caller shares a team with this player in the running season (Admins are never recused). */
create function public.integrity_recused(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select not public.is_owner() and (
    p_user_id = (select auth.uid())
    or exists (
      select 1
        from public.team_members me
        join public.team_members them on them.team_id = me.team_id
        join public.seasons s on s.id = me.season_id
       where me.user_id = (select auth.uid()) and them.user_id = p_user_id
         and me.left_at is null and them.left_at is null and not me.is_emergency and not them.is_emergency
         and s.status in ('signups', 'regular', 'playoffs')
    )
  );
$$;
revoke all on function public.integrity_recused(uuid) from public, anon, authenticated;

/** One player's contact and team details for the tab. */
create function public.integrity_player_json(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'user_id', p.id,
    'discord_username', p.discord_username,
    'discord_id', p.discord_id,
    'avatar_url', p.avatar_url,
    'activision_id', p.activision_id,
    'platform', p.platform,
    'cod_rank', p.cod_rank,
    'twitch_handle', p.twitch_handle,
    'youtube_handle', p.youtube_handle,
    'x_handle', p.x_handle,
    'tiktok_handle', p.tiktok_handle,
    'in_discord', (select dp.in_server from public.discord_presence dp where dp.user_id = p.id),
    'team', (
      select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url,
                                'division', d.name, 'captain', t.captain_id = p.id, 'co_captain', t.co_captain_id = p.id)
        from public.team_members tm
        join public.teams t on t.id = tm.team_id
        join public.seasons s on s.id = tm.season_id
        left join public.divisions d on d.id = t.division_id
       where tm.user_id = p.id and tm.left_at is null and not tm.is_emergency
         and s.status in ('signups', 'regular', 'playoffs')
       order by tm.joined_at desc
       limit 1
    ),
    'recused', public.integrity_recused(p.id)
  )
    from public.profiles p
   where p.id = p_user_id;
$$;
revoke all on function public.integrity_player_json(uuid) from public, anon, authenticated;

/**
 * Everything the Player Integrity tab shows: the running season, open flags with contact
 * details and live stats, active restrictions and the last 30 reviews.
 */
create function public.integrity_queue()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_season uuid := public.integrity_running_season();
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'season', (
      select jsonb_build_object('id', s.id, 'name', s.name, 'status', s.status,
                                'divisions', (select count(*) from public.divisions d where d.season_id = s.id))
        from public.seasons s where s.id = v_season),
    'min_maps', public.integrity_min_maps(),
    'open', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', r.id, 'season_id', r.season_id, 'direction', r.direction, 'flagged_at', r.flagged_at,
               'maps', r.maps, 'kills', r.kills, 'deaths', r.deaths, 'map_wins', r.map_wins,
               'kd_pct', r.kd_pct, 'win_pct_pct', r.win_pct_pct, 'score', r.score, 'pool_size', r.pool_size,
               'division', (select d.name from public.divisions d where d.id = r.division_id),
               'flag_team', (select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag) from public.teams t where t.id = r.team_id),
               'now', case when c.user_id is not null then
                        jsonb_build_object('maps', c.maps, 'kills', c.kills, 'deaths', c.deaths, 'map_wins', c.map_wins, 'score', c.score) end,
               'player', public.integrity_player_json(r.user_id))
             order by r.flagged_at)
        from public.integrity_reviews r
        left join (select * from public.integrity_candidates(v_season)) c on c.user_id = r.user_id and r.season_id = v_season
       where r.status = 'open'), '[]'::jsonb),
    'restricted', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', x.id, 'season_id', x.season_id, 'review_id', x.review_id, 'reason', x.reason, 'created_at', x.created_at,
               'created_by', (select p.discord_username from public.profiles p where p.id = x.created_by),
               'season', (select s.name from public.seasons s where s.id = x.season_id),
               'team', (select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag) from public.teams t where t.id = x.team_id),
               'divisions', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'name', d.name, 'tier', d.tier) order by d.tier, d.name)
                                        from public.divisions d where d.season_id = x.season_id), '[]'::jsonb),
               'player', public.integrity_player_json(x.user_id))
             order by x.created_at desc)
        from public.integrity_restrictions x
       where x.lifted_at is null), '[]'::jsonb),
    'recent', coalesce((
      select jsonb_agg(q.j order by q.at desc)
        from (
          select greatest(r.reviewed_at, x.lifted_at) as at,
                 jsonb_build_object(
                   'id', r.id, 'direction', r.direction, 'status', r.status, 'reviewed_at', r.reviewed_at,
                   'review_note', r.review_note, 'score', r.score,
                   'reviewed_by', (select p.discord_username from public.profiles p where p.id = r.reviewed_by),
                   'lifted_at', x.lifted_at, 'lift_note', x.lift_note,
                   'placed_division', (select d.name from public.divisions d where d.id = x.placed_division_id),
                   'player', jsonb_build_object('user_id', p.id, 'discord_username', p.discord_username,
                                                'activision_id', p.activision_id, 'avatar_url', p.avatar_url)) as j
            from public.integrity_reviews r
            join public.profiles p on p.id = r.user_id
            left join lateral (
              select x2.* from public.integrity_restrictions x2 where x2.review_id = r.id order by x2.created_at desc limit 1
            ) x on true
           where r.status <> 'open'
           order by greatest(r.reviewed_at, x.lifted_at) desc nulls last
           limit 30
        ) q), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.integrity_queue() from public, anon;
grant execute on function public.integrity_queue() to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. Actions.
-- ---------------------------------------------------------------------------------------------
create function public.integrity_review_for_update(p_review_id uuid)
returns public.integrity_reviews
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.integrity_reviews;
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  select * into r from public.integrity_reviews where id = p_review_id for update;
  if not found then
    raise exception 'Review not found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'This player has already been reviewed' using errcode = 'P0001';
  end if;
  if public.integrity_recused(r.user_id) then
    raise exception 'Recused: you can''t review yourself or a player on your own team' using errcode = '42501';
  end if;
  return r;
end;
$$;
revoke all on function public.integrity_review_for_update(uuid) from public, anon, authenticated;

/** "Player is valid": nothing happens to the player; the flag leaves the tab for the season. */
create function public.integrity_mark_valid(p_review_id uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.integrity_reviews;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  r := public.integrity_review_for_update(p_review_id);
  if char_length(coalesce(v_note, '')) > 500 then
    raise exception 'Keep the note under 500 characters' using errcode = 'P0001';
  end if;
  update public.integrity_reviews
     set status = 'valid', reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_note
   where id = r.id;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), public.integrity_actor_role(), 'integrity_cleared', 'integrity_reviews', r.id::text, null,
          jsonb_build_object('user_id', r.user_id, 'season_id', r.season_id));
end;
$$;
revoke all on function public.integrity_mark_valid(uuid, text) from public, anon;
grant execute on function public.integrity_mark_valid(uuid, text) to authenticated;

/**
 * "Temporarily restrict from season": takes the player off their team in the running season
 * (the co-captain takes over from a captain, otherwise the team waits for Staff to pick one),
 * takes down their free agent post, cancels their pending invites and blocks every join until an
 * Admin lifts it. The player isn't messaged.
 */
create function public.integrity_restrict(p_review_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.integrity_reviews;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_spot public.team_members;
  v_team public.teams;
  v_restriction uuid;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  r := public.integrity_review_for_update(p_review_id);
  if char_length(v_reason) not between 1 and 500 then
    raise exception 'Give a reason (up to 500 characters)' using errcode = 'P0001';
  end if;
  if public.integrity_restricted(r.user_id) then
    raise exception 'This player is already restricted' using errcode = 'P0001';
  end if;

  select tm.* into v_spot
    from public.team_members tm
    join public.seasons s on s.id = tm.season_id
   where tm.user_id = r.user_id and tm.left_at is null and not tm.is_emergency
     and s.status in ('signups', 'regular', 'playoffs')
   order by tm.joined_at desc
   limit 1
   for update of tm;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  if v_spot.id is not null then
    select * into v_team from public.teams where id = v_spot.team_id for update;
    if v_team.captain_id = r.user_id then
      update public.teams
         set captain_id = case when co_captain_id is not null and co_captain_id <> r.user_id then co_captain_id end,
             co_captain_id = null
       where id = v_team.id;
    elsif v_team.co_captain_id = r.user_id then
      update public.teams set co_captain_id = null where id = v_team.id;
    end if;
    update public.team_members set left_at = now() where id = v_spot.id;
  end if;
  update public.free_agent_posts set active = false where user_id = r.user_id and active;
  update public.team_invites set status = 'cancelled', responded_at = now() where user_id = r.user_id and status = 'pending';

  insert into public.integrity_restrictions (user_id, season_id, review_id, team_id, reason, created_by)
  values (r.user_id, r.season_id, r.id, v_spot.team_id, v_reason, auth.uid())
  returning id into v_restriction;
  update public.integrity_reviews
     set status = 'restricted', reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_reason
   where id = r.id;
  perform set_config('hal.internal', v_prev_internal, true);
  perform set_config('hal.no_audit', v_prev_audit, true);

  -- The reason stays private (Integrity Directors and Admins); the public line says what happened.
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), public.integrity_actor_role(), 'integrity_restricted', 'integrity_restrictions', v_restriction::text, null,
          jsonb_build_object('user_id', r.user_id, 'season_id', r.season_id, 'team_id', v_spot.team_id));
end;
$$;
revoke all on function public.integrity_restrict(uuid, text) from public, anon;
grant execute on function public.integrity_restrict(uuid, text) to authenticated;

/** Admins only: lift a restriction, optionally placing the player in one of that season's divisions. */
create function public.admin_lift_integrity_restriction(p_restriction_id uuid, p_division_id uuid default null, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  x public.integrity_restrictions;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if not public.is_owner() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into x from public.integrity_restrictions where id = p_restriction_id for update;
  if not found then
    raise exception 'Restriction not found' using errcode = 'P0002';
  end if;
  if x.lifted_at is not null then
    raise exception 'This restriction was already lifted' using errcode = 'P0001';
  end if;
  if p_division_id is not null and not exists (
    select 1 from public.divisions d where d.id = p_division_id and d.season_id = x.season_id
  ) then
    raise exception 'Pick a division of that season' using errcode = 'P0001';
  end if;
  if char_length(coalesce(v_note, '')) > 500 then
    raise exception 'Keep the note under 500 characters' using errcode = 'P0001';
  end if;
  update public.integrity_restrictions
     set lifted_at = now(), lifted_by = auth.uid(), lift_note = v_note, placed_division_id = p_division_id
   where id = x.id;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), 'owner', 'integrity_lifted', 'integrity_restrictions', x.id::text, null,
          jsonb_build_object('user_id', x.user_id, 'season_id', x.season_id,
                             'division', (select d.name from public.divisions d where d.id = p_division_id)));
end;
$$;
revoke all on function public.admin_lift_integrity_restriction(uuid, uuid, text) from public, anon;
grant execute on function public.admin_lift_integrity_restriction(uuid, uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Bot (#integrity, service role): reviews to post and outcomes to show.
-- ---------------------------------------------------------------------------------------------
/** Claims up to p_limit open reviews not posted yet (a claim older than 10 minutes is retried). */
create function public.integrity_feed_claim(p_limit integer default 10)
returns table (id uuid, direction text, flagged_at timestamptz, maps integer, kills integer, deaths integer, map_wins integer,
               kd_pct numeric, win_pct_pct numeric, score numeric, pool_size integer, division text, season text, player jsonb)
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update public.integrity_reviews r
       set discord_claimed_at = now()
     where r.id in (
       select r2.id from public.integrity_reviews r2
        where r2.status = 'open' and r2.discord_message_id is null
          and (r2.discord_claimed_at is null or r2.discord_claimed_at < now() - interval '10 minutes')
        order by r2.flagged_at
        limit greatest(1, least(coalesce(p_limit, 10), 25))
        for update skip locked)
    returning r.*
  )
  select p.id, p.direction, p.flagged_at, p.maps, p.kills, p.deaths, p.map_wins, p.kd_pct, p.win_pct_pct, p.score, p.pool_size,
         (select d.name from public.divisions d where d.id = p.division_id),
         (select s.name from public.seasons s where s.id = p.season_id),
         public.integrity_player_json(p.user_id)
    from picked p;
$$;
revoke all on function public.integrity_feed_claim(integer) from public, anon, authenticated;
grant execute on function public.integrity_feed_claim(integer) to service_role;

/** Reviewed flags whose #integrity post still shows them as open. */
create function public.integrity_feed_outcomes(p_limit integer default 10)
returns table (id uuid, status text, reviewed_at timestamptz, reviewed_by text, discord_channel_id text, discord_message_id text,
               activision_id text, discord_username text)
language sql
stable
security definer
set search_path = ''
as $$
  select r.id, r.status, r.reviewed_at,
         (select p.discord_username from public.profiles p where p.id = r.reviewed_by),
         r.discord_channel_id, r.discord_message_id, u.activision_id, u.discord_username
    from public.integrity_reviews r
    join public.profiles u on u.id = r.user_id
   where r.status <> 'open' and r.discord_message_id is not null and r.discord_outcome_at is null
   order by r.reviewed_at
   limit greatest(1, least(coalesce(p_limit, 10), 25));
$$;
revoke all on function public.integrity_feed_outcomes(integer) from public, anon, authenticated;
grant execute on function public.integrity_feed_outcomes(integer) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 7. Audit lines.
-- ---------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when p_action in ('integrity_cleared', 'integrity_restricted', 'integrity_lifted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'integrity_cleared' then 'reviewed ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player') || ': no action'
           when 'integrity_restricted' then 'restricted ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || ' from ' || coalesce((select s.name from public.seasons s where s.id::text = p_new ->> 'season_id'), 'the season')
             || coalesce(' and took them off ' || (select t.name from public.teams t where t.id::text = p_new ->> 'team_id'), '')
             || ' pending an Admin review of their placement'
           else 'lifted the integrity restriction on ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || coalesce(' and placed them in the ' || (p_new ->> 'division') || ' division', '')
         end
    when p_action = 'season_ended' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' ended ' || coalesce(p_new ->> 'name', (select s.name from public.seasons s where s.id::text = p_row_id), 'a season')
      || coalesce('. Champion: ' || (p_new ->> 'champion'), '')
      || case when coalesce((p_new ->> 'cancelled_matches')::int, 0) > 0
              then format(' (%s unplayed %s canceled)', p_new ->> 'cancelled_matches',
                          case when p_new ->> 'cancelled_matches' = '1' then 'match' else 'matches' end)
              else '' end
    when p_action = 'result_overridden' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' overrode the result of ' || public.audit_row_label('matches', p_row_id, null) || ': '
      || case when p_old ->> 'status' = 'forfeit' then 'forfeit'
              when p_old ->> 'home_series' is null or p_old ->> 'status' not in ('confirmed', 'disputed') then 'no result'
              else (p_old ->> 'home_series') || '–' || (p_old ->> 'away_series') end
      || ' → ' || (p_new ->> 'home_series') || '–' || (p_new ->> 'away_series')
      || coalesce(' (maps ' || nullif(p_new ->> 'maps', '') || ')', '')
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('leaderboard_hidden', 'leaderboard_unhidden') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'leaderboard_hidden' then ' hid ' else ' put back ' end
      || coalesce(p_new ->> 'name', p_old ->> 'name', 'a player')
      || case p_action when 'leaderboard_hidden' then ' from the leaderboards' else ' on the leaderboards' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'csv_import' then
      format('HSL bot imported %s from the old site: %s teams, %s players, %s matches, %s stat lines',
             coalesce((select s.name from public.seasons s where s.id::text = p_row_id), 'a season'),
             coalesce(p_new ->> 'teams', '0'), coalesce(p_new ->> 'players', '0'),
             coalesce(p_new ->> 'matches', '0'), coalesce(p_new ->> 'stats', '0'))
    when p_action = 'imported_player_linked' then
      case when p_actor_role = 'system' then 'HSL bot' else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end
      || ' linked imported player '
      || coalesce((select ip.name from public.imported_players ip where ip.id::text = p_row_id), 'a player')
      || ' to ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'an account')
      || case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)'
                when p_new ->> 'how' = 'claim' then ' (approved their claim' || coalesce(': ' || (p_new ->> 'reason'), '') || ')'
                else '' end
    when p_action = 'imported_claim_denied' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' denied the claim of ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || ' to imported player ' || coalesce(p_new ->> 'name', 'a player')
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'imported_players_merged' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' merged imported player ' || coalesce(p_old ->> 'name', '?') || ' into ' || coalesce(p_new ->> 'name', '?')
    when p_action = 'captain_set' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' made ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'captain_id'), 'a player')
      || ' captain of ' || coalesce((select t.name from public.teams t where t.id::text = p_row_id), 'a team')
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('stats_saved', 'stats_cleared') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'stats_saved' then 'entered player stats for' else 'cleared the player stats of' end,
        public.audit_row_label('matches', p_row_id, null))
      || case when p_action = 'stats_saved'
              then format(' (%s %s, %s player lines)', p_new ->> 'maps', case when p_new ->> 'maps' = '1' then 'map' else 'maps' end, p_new ->> 'lines')
              else '' end
    when p_action in ('match_uncounted', 'match_counted') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'match_uncounted' then ' stopped counting ' else ' counted ' end
      || public.audit_row_label('matches', p_row_id, null)
      || case p_action when 'match_uncounted' then ' in standings and stats' else ' in standings and stats again' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('time_set', 'deadline_extended', 'forfeit_set') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'time_set' then
             'set the time of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'scheduled_at')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           when 'deadline_extended' then
             'extended the deadline of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'play_by')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           else
             case p_new ->> 'side'
               when 'both' then 'recorded a double forfeit in '
               else 'recorded a forfeit by ' || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'forfeit_team_id'), 'a team') || ' in '
             end || public.audit_row_label('matches', p_row_id, null)
         end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'HSL bot'
                else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
           case p_action when 'insert' then 'added' when 'update' then 'changed' when 'delete' then 'removed'
                else p_action end,
           public.audit_row_label(p_table, p_row_id, coalesce(p_new, p_old)))
         || case when p_action = 'update' then
              ': ' || (
                select string_agg(
                         format('%s %s → %s', replace(k, '_', ' '),
                                coalesce(p_old ->> k, '—'), coalesce(p_new ->> k, '—')),
                         ', ' order by k)
                  from jsonb_object_keys(coalesce(p_new, '{}'::jsonb)) k
              )
            else '' end
  end;
$function$;
