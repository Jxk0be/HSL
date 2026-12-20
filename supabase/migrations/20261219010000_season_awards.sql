-- Season awards (docs/season2-features-plan.md, section 4): the league votes, the site shows the winners, the bot posts them.
--
-- * Categories are fixed: mvp, best_sub, best_captain, most_improved, caster (league-wide) and all_hsl (4 winners).
--   A season with 2+ divisions has its own player awards per division; caster stays league-wide.
-- * Flow: an Admin prepares the nominees once the champion is decided (admin_awards_prepare), Staff check them and may
--   add or remove one with a public reason, an Admin opens voting (admin_awards_open) and it closes by itself 5 days later.
--   Nothing opens on its own, and nothing hangs off matches.
-- * Voters: anyone with an account and a counted map that season (read from the stats, not rosters: ending a season
--   changes those). One ballot, changeable until voting closes, never for yourself or a teammate, only in your own division.
-- * Secret ballot: no function shows another person's votes, or any count before voting closes, Admins included.
-- * Winners are worked out from the votes every time. A tie for the last spot waits for an Admin (admin_award_break_tie).
--
-- A nominee keeps the Discord or imported player id behind an unregistered player, so the award follows them to their
-- profile once they sign in or are linked. team_id and division_id are plain columns and people point at auth.users, so
-- PostgREST sees no new path between existing tables and no embed becomes ambiguous.

create table public.season_awards (
  season_id uuid primary key references public.seasons (id) on delete cascade,
  prepared_at timestamptz not null default now(),
  opened_at timestamptz,
  closes_at timestamptz,
  check ((opened_at is null) = (closes_at is null))
);

create table public.season_award_nominees (
  id uuid primary key default gen_random_uuid(),
  season_id uuid not null references public.season_awards (season_id) on delete cascade,
  category text not null check (category in ('mvp', 'best_sub', 'best_captain', 'most_improved', 'caster', 'all_hsl')),
  division_id uuid,
  player_key text not null,
  user_id uuid references auth.users (id) on delete set null,
  imported_player_id uuid references public.imported_players (id) on delete set null,
  discord_id text,
  name text not null,
  team_id uuid,
  facts jsonb not null default '{}',
  sort integer not null default 0,
  added_reason text check (char_length(added_reason) <= 300),
  removed_at timestamptz,
  removed_reason text check (char_length(removed_reason) <= 300),
  tie_won boolean not null default false,
  unique nulls not distinct (season_id, category, division_id, player_key)
);
create index season_award_nominees_user_idx on public.season_award_nominees (user_id);
create index season_award_nominees_imported_idx on public.season_award_nominees (imported_player_id);

create table public.season_award_ballots (
  season_id uuid not null references public.season_awards (season_id) on delete cascade,
  voter_id uuid not null references auth.users (id) on delete cascade,
  saved_at timestamptz not null default now(),
  primary key (season_id, voter_id)
);
create index season_award_ballots_voter_idx on public.season_award_ballots (voter_id);

create table public.season_award_votes (
  nominee_id uuid not null references public.season_award_nominees (id) on delete cascade,
  voter_id uuid not null references auth.users (id) on delete cascade,
  primary key (nominee_id, voter_id)
);
create index season_award_votes_voter_idx on public.season_award_votes (voter_id);

-- Functions only: no policies, no grants. Not on the audit trigger (it would publish votes); staff functions log themselves.
alter table public.season_awards enable row level security;
alter table public.season_award_nominees enable row level security;
alter table public.season_award_ballots enable row level security;
alter table public.season_award_votes enable row level security;
revoke all on public.season_awards, public.season_award_nominees, public.season_award_ballots, public.season_award_votes
  from anon, authenticated;

---------------------------------------------------------------- Helpers (internal)
create function public.award_label(p_category text)
returns text language sql immutable set search_path = '' as $$
  select case p_category
    when 'mvp' then 'MVP' when 'best_sub' then 'Best Sub' when 'best_captain' then 'Best Captain'
    when 'most_improved' then 'Most Improved' when 'caster' then 'Caster of the Season' when 'all_hsl' then 'All-HSL Team' end;
$$;

create function public.award_spots(p_category text)
returns integer language sql immutable set search_path = '' as $$
  select case when p_category = 'all_hsl' then 4 else 1 end;
$$;

-- The account behind a nominee today (they may have signed in or been linked since).
create function public.award_person(n public.season_award_nominees)
returns uuid language sql stable security definer set search_path = '' as $$
  select coalesce(n.user_id,
                  (select ip.user_id from public.imported_players ip where ip.id = n.imported_player_id),
                  (select p.id from public.profiles p where p.discord_id = n.discord_id));
$$;

-- The teams someone was on that season, newest first (past spots included; emergency subs aren't teammates). With no
-- roster spot at all, the team they played the most maps for.
create function public.award_teams(p_user uuid, p_season_id uuid)
returns uuid[] language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select array_agg(x.team_id order by x.active desc, x.joined desc)
       from (select tm.team_id, bool_or(tm.left_at is null) as active, max(tm.joined_at) as joined
               from public.team_members tm
              where tm.user_id = p_user and tm.season_id = p_season_id and not tm.is_emergency
              group by tm.team_id) x),
    (select array[y.team_id]
       from (select l.team_id from public.stat_lines() l
              where l.user_id = p_user and l.season_id = p_season_id
              group by l.team_id order by count(*) desc, max(l.scheduled_at) desc limit 1) y),
    '{}');
$$;

-- Everyone who could be nominated. `qualifies` = on the list by default; Staff can add the others by hand.
create function public.award_pool(p_season_id uuid)
returns table (category text, division_id uuid, player_key text, user_id uuid, name text, team_id uuid, facts jsonb, qualifies boolean, sort integer)
language sql stable security definer set search_path = '' as $$
  with per_division as (
    select count(*) >= 2 as multi from public.divisions d where d.season_id = p_season_id
  ),
  board as (
    select b.*, case when (select multi from per_division) then t.division_id end as div
      from public.season_leaderboard(p_season_id) b
      left join public.teams t on t.id = b.team_id
      left join public.profiles p on p.id = b.user_id
     where not coalesce(p.banned_until > now(), false) and t.banned_at is null
  ),
  -- The leaderboard's bar: half the most maps anyone played in the division, at most 5.
  ranked as (
    select b.*, b.maps_played >= least(5, ceil(max(b.maps_played) over (partition by b.div) / 2.0)) as enough from board b
  ),
  -- Most Improved: the first half of their maps against the second half.
  halves as (
    select h.player_key,
           round(sum(h.kills) filter (where h.n * 2 <= h.total)::numeric / greatest(sum(h.deaths) filter (where h.n * 2 <= h.total), 1), 2) as early,
           round(sum(h.kills) filter (where h.n * 2 > h.total)::numeric / greatest(sum(h.deaths) filter (where h.n * 2 > h.total), 1), 2) as late
      from (select l.player_key, l.kills, l.deaths,
                   row_number() over (partition by l.player_key order by l.scheduled_at, l.match_id, l.map_number) as n,
                   count(*) over (partition by l.player_key) as total
              from public.regular_stat_lines() l where l.season_id = p_season_id) h
     where h.total >= 4
     group by h.player_key
  ),
  people as (
    select r.*, h.early, h.late,
           jsonb_build_object('maps', r.maps_played, 'kills', r.kills, 'deaths', r.deaths, 'kd', r.kd, 'win_pct', r.win_pct) as base,
           (row_number() over (partition by r.div order by r.enough desc, r.kd desc, r.kills desc, r.name))::int as place,
           coalesce(
             (select tm.role = 'sub' from public.team_members tm
               where tm.user_id = r.user_id and tm.team_id = r.team_id and not tm.is_emergency
               order by (tm.left_at is null) desc, tm.joined_at desc limit 1),
             (select ip.role = 'sub' from public.imported_players ip where 'i:' || ip.id::text = r.player_key),
             false) as is_sub
      from ranked r left join halves h on h.player_key = r.player_key
  )
  select 'mvp', p.div, p.player_key, p.user_id, p.name, p.team_id, p.base, p.enough and p.place <= 5, p.place from people p
  union all
  select 'all_hsl', p.div, p.player_key, p.user_id, p.name, p.team_id, p.base, p.enough, p.place from people p
  union all
  select 'best_sub', p.div, p.player_key, p.user_id, p.name, p.team_id, p.base, p.is_sub, p.place from people p
  union all
  select 'most_improved', p.div, p.player_key, p.user_id, p.name, p.team_id,
         p.base || jsonb_build_object('early', p.early, 'late', p.late),
         p.enough and p.late > p.early,
         (row_number() over (partition by p.div order by p.late - p.early desc, p.name))::int
    from people p where p.early is not null and p.late is not null
  union all
  select 'best_captain', t.div, c.id::text, c.id, coalesce(c.activision_id, 'Player'), t.id,
         jsonb_build_object('wins', t.wins, 'losses', t.losses), true,
         (row_number() over (partition by t.div order by coalesce(t.wins::numeric / nullif(t.wins + t.losses, 0), 0) desc, t.name))::int
    from (select x.id, x.name, x.captain_id, case when (select multi from per_division) then x.division_id end as div,
                 (select count(*) from public.match_results_v r where r.team_id = x.id and r.stage = 'regular' and r.won)::int as wins,
                 (select count(*) from public.match_results_v r where r.team_id = x.id and r.stage = 'regular' and not r.won)::int as losses
            from public.teams x
           where x.season_id = p_season_id and x.status = 'approved' and x.banned_at is null) t
    join public.profiles c on c.id = t.captain_id and not coalesce(c.banned_until > now(), false)
  union all
  -- Their team is kept so teammates can't vote for them. Without an Activision ID they stay "HSL caster", never a Discord name.
  select 'caster', null, p.id::text, p.id, coalesce(p.activision_id, 'HSL caster'),
         (public.award_teams(p.id, p_season_id))[1], jsonb_build_object('casts', x.casts), true,
         (row_number() over (order by x.casts desc, p.activision_id))::int
    from (select m.broadcast_by, count(*)::int as casts from public.matches m
           where m.season_id = p_season_id and m.broadcast_by is not null and m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
           group by m.broadcast_by) x
    join public.profiles p on p.id = x.broadcast_by and not coalesce(p.banned_until > now(), false);
$$;

-- Null category = everyone who qualifies; else that one person (or their removed row, back again).
create function public.award_add(p_season_id uuid, p_category text, p_player_key text, p_reason text)
returns void language sql security definer set search_path = '' as $$
  insert into public.season_award_nominees
    (season_id, category, division_id, player_key, user_id, imported_player_id, discord_id, name, team_id, facts, sort, added_reason)
  select p_season_id, w.category, w.division_id, w.player_key, w.user_id,
         (select ip.id from public.imported_players ip where 'i:' || ip.id::text = w.player_key),
         (select sm.discord_id from public.server_members sm where 'm:' || sm.public_id::text = w.player_key),
         w.name, w.team_id, w.facts, w.sort, p_reason
    from public.award_pool(p_season_id) w
   where (p_category is null and w.qualifies) or (w.category = p_category and w.player_key = p_player_key)
  on conflict (season_id, category, division_id, player_key)
    do update set removed_at = null, removed_reason = null, added_reason = excluded.added_reason;
$$;

-- Where every nominee stands: winner, tied (an Admin decides) or none. Callers check that voting has closed.
create function public.award_tally(p_season_id uuid)
returns table (nominee_id uuid, votes integer, result text)
language sql stable security definer set search_path = '' as $$
  with v as (
    select n.id, n.category, n.division_id, n.tie_won, public.award_spots(n.category) as spots,
           (select count(*) from public.season_award_votes b where b.nominee_id = n.id)::int as votes
      from public.season_award_nominees n where n.season_id = p_season_id and n.removed_at is null
  ),
  r as (
    select v.*, (rank() over (partition by v.category, v.division_id order by v.votes desc) - 1)::int as ahead,
           (count(*) over (partition by v.category, v.division_id, v.votes))::int as level,
           (count(*) filter (where v.tie_won) over (partition by v.category, v.division_id, v.votes))::int as picked
      from v
  )
  select r.id, r.votes,
         case when r.votes = 0 or r.ahead >= r.spots then 'none'
              when r.ahead + r.level <= r.spots then 'winner'
              when r.picked = r.spots - r.ahead then case when r.tie_won then 'winner' else 'none' end
              else 'tied' end
    from r;
$$;

-- Staff step back for themselves and their teammates; Admins don't (as everywhere else).
create function public.award_recused(p_person uuid, p_team uuid, p_season_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select not public.is_owner()
     and (coalesce(p_person = (select auth.uid()), false)
          or coalesce(p_team = any (public.award_teams((select auth.uid()), p_season_id)), false));
$$;

create function public.award_audit(p_season_id uuid, p_action text, p_data jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  select auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, p_action, 'season_awards', p_season_id::text,
         p_data || jsonb_build_object('season', s.name)
    from public.seasons s where s.id = p_season_id;
$$;

create function public.award_reason(p_reason text)
returns text language plpgsql immutable set search_path = '' as $$
begin
  if coalesce(char_length(btrim(p_reason)), 0) not between 1 and 300 then
    raise exception 'Give a reason (up to 300 characters). It goes in the public audit log.' using errcode = 'P0001';
  end if;
  return btrim(p_reason);
end;
$$;

-- Locks the awards row, so nothing changes under a voter and voting can't close halfway.
create function public.award_editable(p_season_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.season_awards a where a.season_id = p_season_id and (a.closes_at is null or a.closes_at > now()) for update;
  if not found then
    raise exception 'Nominees can only change before voting closes.' using errcode = 'P0001';
  end if;
end;
$$;

---------------------------------------------------------------- Staff
create function public.admin_awards_prepare(p_season_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_count integer;
begin
  if not public.is_owner() then
    raise exception 'Only Admins can set up the season awards.' using errcode = '42501';
  end if;
  if public.season_champion(p_season_id) is null
     and not exists (select 1 from public.seasons s where s.id = p_season_id and s.status = 'complete') then
    raise exception 'The awards can be set up once the season has a champion.' using errcode = 'P0001';
  end if;
  insert into public.season_awards (season_id) values (p_season_id)
  on conflict (season_id) do update set prepared_at = now() where public.season_awards.opened_at is null;
  if not found then
    raise exception 'Voting has already been opened, so the nominees can''t be drawn up again.' using errcode = 'P0001';
  end if;
  delete from public.season_award_nominees where season_id = p_season_id;
  perform public.award_add(p_season_id, null, null, null);
  select count(*) into v_count from public.season_award_nominees where season_id = p_season_id;
  perform public.award_audit(p_season_id, 'awards_prepared', jsonb_build_object('nominees', v_count));
  return v_count;
end;
$$;

create function public.admin_awards_open(p_season_id uuid)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  v_closes timestamptz := now() + interval '5 days';
begin
  if not public.is_owner() then
    raise exception 'Only Admins can open voting.' using errcode = '42501';
  end if;
  update public.season_awards set opened_at = now(), closes_at = v_closes
   where season_id = p_season_id and opened_at is null
     and exists (select 1 from public.season_award_nominees n where n.season_id = p_season_id and n.removed_at is null);
  if not found then
    raise exception 'Set up the nominees first. Voting can only be opened once.' using errcode = 'P0001';
  end if;
  perform public.award_audit(p_season_id, 'awards_opened', jsonb_build_object('closes_at', v_closes));
  return v_closes;
end;
$$;

-- People who could still be nominated in one category (removed ones included), for the Add picker.
create function public.admin_award_options(p_season_id uuid, p_category text)
returns table (player_key text, name text, team_tag text, division_name text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;
  return query
    select w.player_key, w.name, t.tag, d.name
      from public.award_pool(p_season_id) w
      left join public.teams t on t.id = w.team_id
      left join public.divisions d on d.id = w.division_id
     where w.category = p_category
       and not exists (select 1 from public.season_award_nominees n
                        where n.season_id = p_season_id and n.category = p_category and n.removed_at is null
                          and n.division_id is not distinct from w.division_id
                          and (n.player_key = w.player_key or public.award_person(n) = w.user_id))
     order by lower(w.name);
end;
$$;

create function public.admin_award_add(p_season_id uuid, p_category text, p_player_key text, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_reason text;
  w record;
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;
  v_reason := public.award_reason(p_reason);
  perform public.award_editable(p_season_id);
  select * into w from public.award_pool(p_season_id) x where x.category = p_category and x.player_key = p_player_key;
  if not found then
    raise exception 'That person isn''t eligible for this award.' using errcode = 'P0001';
  end if;
  if public.award_recused(w.user_id, w.team_id, p_season_id) then
    raise exception 'Recused: you can''t change nominations for yourself or a teammate.' using errcode = '42501';
  end if;
  -- Linked to an account since: bring back their earlier row instead of adding a second one.
  update public.season_award_nominees n set removed_at = null, removed_reason = null, added_reason = v_reason
   where n.season_id = p_season_id and n.category = p_category and n.division_id is not distinct from w.division_id
     and (n.player_key = w.player_key or public.award_person(n) = w.user_id);
  if not found then
    perform public.award_add(p_season_id, p_category, p_player_key, v_reason);
  end if;
  perform public.award_audit(p_season_id, 'award_nominee_added',
    jsonb_build_object('award', public.award_label(p_category), 'player', w.name, 'reason', v_reason));
end;
$$;

create function public.admin_award_remove(p_nominee_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_reason text;
  n public.season_award_nominees;
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;
  v_reason := public.award_reason(p_reason);
  select * into n from public.season_award_nominees where id = p_nominee_id and removed_at is null;
  if not found then
    raise exception 'That nominee was already removed.' using errcode = 'P0001';
  end if;
  perform public.award_editable(n.season_id);
  if public.award_recused(public.award_person(n), n.team_id, n.season_id) then
    raise exception 'Recused: you can''t change nominations for yourself or a teammate.' using errcode = '42501';
  end if;
  update public.season_award_nominees set removed_at = now(), removed_reason = v_reason where id = p_nominee_id;
  -- Their votes go, so those voters can pick someone else.
  delete from public.season_award_votes where nominee_id = p_nominee_id;
  perform public.award_audit(n.season_id, 'award_nominee_removed',
    jsonb_build_object('award', public.award_label(n.category), 'player', n.name, 'reason', v_reason));
end;
$$;

-- p_nominee_ids: the tied people who win, exactly as many as there are spots left.
create function public.admin_award_break_tie(p_nominee_ids uuid[], p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_reason text;
  n public.season_award_nominees;
  v_tied uuid[];
  v_left integer;
  v_names text;
begin
  if not public.is_owner() then
    raise exception 'Only Admins can break a tie.' using errcode = '42501';
  end if;
  v_reason := public.award_reason(p_reason);
  select * into n from public.season_award_nominees where id = p_nominee_ids[1];
  if not found then
    raise exception 'Pick who wins the tie.' using errcode = 'P0001';
  end if;
  perform 1 from public.season_awards a where a.season_id = n.season_id and a.closes_at <= now() for update;
  if not found then
    raise exception 'Voting is still open.' using errcode = 'P0001';
  end if;
  select array_agg(t.nominee_id) filter (where t.result = 'tied'),
         public.award_spots(n.category) - count(*) filter (where t.result = 'winner')
    into v_tied, v_left
    from public.award_tally(n.season_id) t join public.season_award_nominees x on x.id = t.nominee_id
   where x.category = n.category and x.division_id is not distinct from n.division_id;
  if v_tied is null then
    raise exception 'There is no tie to break here.' using errcode = 'P0001';
  end if;
  if not p_nominee_ids <@ v_tied or cardinality(p_nominee_ids) <> v_left
     or (select count(distinct x) from unnest(p_nominee_ids) x) <> v_left then
    raise exception 'Pick exactly % of the tied nominees.', v_left using errcode = 'P0001';
  end if;
  update public.season_award_nominees set tie_won = true where id = any (p_nominee_ids);
  select string_agg(x.name, ', ' order by x.name) into v_names from public.season_award_nominees x where x.id = any (p_nominee_ids);
  perform public.award_audit(n.season_id, 'award_tie_decided',
    jsonb_build_object('award', public.award_label(n.category), 'player', v_names, 'reason', v_reason));
end;
$$;

---------------------------------------------------------------- Voting
-- Null = this person can vote.
create function public.award_vote_problem(p_user uuid, p_season_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when not exists (select 1 from public.season_awards a where a.season_id = p_season_id and a.closes_at > now())
      then 'Voting isn''t open.'
    when p_user is null then 'Sign in to vote.'
    when exists (select 1 from public.profiles p where p.id = p_user and p.banned_until > now())
      then 'Banned accounts can''t vote.'
    when not exists (select 1 from public.stat_lines() l where l.user_id = p_user and l.season_id = p_season_id)
      then 'Only people who played a map this season can vote.'
  end;
$$;

-- Why this nominee isn't yours to vote for: 'self', 'division' or 'teammate'. Null = fine.
create function public.award_block(n public.season_award_nominees, p_user uuid, p_teams uuid[], p_division uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
    when public.award_person(n) = p_user then 'self'
    when n.division_id is not null and n.division_id is distinct from p_division then 'division'
    when n.team_id = any (p_teams) then 'teammate'
  end;
$$;

create function public.my_award_ballot(p_season_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_teams uuid[] := public.award_teams(v_uid, p_season_id);
  v_div uuid := (select t.division_id from public.teams t where t.id = v_teams[1]);
begin
  return jsonb_build_object(
    'problem', public.award_vote_problem(v_uid, p_season_id),
    'division_id', v_div,
    'saved_at', (select b.saved_at from public.season_award_ballots b where b.season_id = p_season_id and b.voter_id = v_uid),
    'votes', coalesce((select jsonb_agg(v.nominee_id) from public.season_award_votes v
                         join public.season_award_nominees n on n.id = v.nominee_id
                        where n.season_id = p_season_id and v.voter_id = v_uid), '[]'),
    'blocked', coalesce((select jsonb_object_agg(x.id, x.block)
                           from (select n.id, public.award_block(n, v_uid, v_teams, v_div) as block
                                   from public.season_award_nominees n
                                  where n.season_id = p_season_id and n.removed_at is null) x
                          where x.block is not null), '{}'));
end;
$$;

-- The whole ballot in one call; it replaces the last one. Awards can be left empty.
create function public.save_award_ballot(p_season_id uuid, p_nominee_ids uuid[])
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_ids uuid[] := array(select distinct x from unnest(p_nominee_ids) x where x is not null);
  v_teams uuid[];
  v_div uuid;
  v_problem text;
  r record;
begin
  -- Shared with other voters, against Staff changing the nominees under us.
  perform 1 from public.season_awards a where a.season_id = p_season_id for share;
  v_problem := public.award_vote_problem(v_uid, p_season_id);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  if cardinality(v_ids) = 0 then
    raise exception 'Pick at least one person first.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.season_award_nominees n
       where n.id = any (v_ids) and n.season_id = p_season_id and n.removed_at is null) <> cardinality(v_ids) then
    raise exception 'The nominees changed. Reload the page and check your picks.' using errcode = 'P0001';
  end if;
  v_teams := public.award_teams(v_uid, p_season_id);
  v_div := (select t.division_id from public.teams t where t.id = v_teams[1]);
  for r in select n.name, public.award_block(n, v_uid, v_teams, v_div) as block
             from public.season_award_nominees n where n.id = any (v_ids) loop
    if r.block = 'self' then
      raise exception 'You can''t vote for yourself.' using errcode = 'P0001';
    elsif r.block = 'teammate' then
      raise exception 'You can''t vote for a teammate (%).', r.name using errcode = 'P0001';
    elsif r.block = 'division' then
      raise exception 'You can only vote in your own division (% is in another one).', r.name using errcode = 'P0001';
    end if;
  end loop;
  for r in select n.category, count(*) as picks from public.season_award_nominees n where n.id = any (v_ids) group by n.category loop
    if r.picks > public.award_spots(r.category) then
      raise exception 'Too many picks for %: the most is %.', public.award_label(r.category), public.award_spots(r.category) using errcode = 'P0001';
    end if;
  end loop;
  -- First, so two saves of the same ballot queue up here.
  insert into public.season_award_ballots (season_id, voter_id) values (p_season_id, v_uid)
  on conflict (season_id, voter_id) do update set saved_at = now();
  delete from public.season_award_votes v using public.season_award_nominees n
   where n.id = v.nominee_id and n.season_id = p_season_id and v.voter_id = v_uid;
  insert into public.season_award_votes (nominee_id, voter_id) select x, v_uid from unnest(v_ids) x;
end;
$$;

---------------------------------------------------------------- Reading
-- One season's awards: null until voting opens (Staff see the draft). Votes and results only once it closed.
create function public.season_awards_page(p_season_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  a public.season_awards;
  v_staff boolean := coalesce(public.is_admin(), false);
  v_closed boolean;
begin
  select * into a from public.season_awards where season_id = p_season_id;
  if not found or (a.opened_at is null and not v_staff) then
    return null;
  end if;
  v_closed := coalesce(a.closes_at <= now(), false);
  return (
    with tally as (
      select * from public.award_tally(p_season_id) where v_closed
    ),
    n as (
      select x.*, public.award_person(x) as person from public.season_award_nominees x
       where x.season_id = p_season_id and (x.removed_at is null or v_staff)
    )
    select jsonb_build_object(
      'season_id', s.id, 'season_name', s.name,
      'status', case when a.opened_at is null then 'draft' when v_closed then 'closed' else 'open' end,
      'closes_at', a.closes_at,
      'ballots', (select count(*) from public.season_award_ballots b where b.season_id = s.id),
      'divisions', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'name', d.name) order by d.tier, d.name)
                               from public.divisions d where d.id in (select n.division_id from n)), '[]'),
      'nominees', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'id', n.id, 'category', n.category, 'division_id', n.division_id,
                 'user_id', case when p.is_player then p.id end,
                 'name', coalesce(p.activision_id, n.name), 'avatar_url', coalesce(p.avatar_url, sm.avatar_url),
                 'team', case when t.id is not null then jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url) end,
                 'facts', n.facts, 'votes', y.votes, 'result', y.result,
                 'removed_reason', n.removed_reason)
               order by coalesce(y.votes, 0) desc, n.sort, n.name)
          from n
          left join public.profiles p on p.id = n.person
          left join public.server_members sm on sm.discord_id = n.discord_id
          left join public.teams t on t.id = n.team_id
          left join tally y on y.nominee_id = n.id), '[]'))
      from public.seasons s where s.id = p_season_id);
end;
$$;

-- Seasons with awards, newest first (drafts only for Staff).
create function public.award_seasons()
returns table (season_id uuid, season_name text, status text, closes_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select s.id, s.name, case when a.opened_at is null then 'draft' when a.closes_at <= now() then 'closed' else 'open' end, a.closes_at
    from public.season_awards a join public.seasons s on s.id = a.season_id
   where a.opened_at is not null or coalesce(public.is_admin(), false)
   order by s.created_at desc;
$$;

-- Every award won, for the player page, season hub, Hall of Champions and the bot.
create function public.award_winners(p_user uuid default null, p_season_id uuid default null)
returns table (season_id uuid, season_name text, category text, division_name text, user_id uuid, name text, avatar_url text,
               calling_card text, team_id uuid, team_name text, team_tag text, team_logo_url text)
language sql stable security definer set search_path = '' as $$
  select s.id, s.name, n.category, d.name, case when p.is_player then p.id end, coalesce(p.activision_id, n.name),
         coalesce(p.avatar_url, sm.avatar_url), p.calling_card, t.id, t.name, t.tag, t.logo_url
    from public.season_awards a
    join public.seasons s on s.id = a.season_id
    cross join lateral public.award_tally(a.season_id) y
    join public.season_award_nominees n on n.id = y.nominee_id
    left join public.profiles p on p.id = public.award_person(n)
    left join public.server_members sm on sm.discord_id = n.discord_id
    left join public.teams t on t.id = n.team_id
    left join public.divisions d on d.id = n.division_id
   where a.closes_at <= now() and y.result = 'winner'
     and (p_season_id is null or a.season_id = p_season_id)
     and (p_user is null or p.id = p_user)
   order by s.created_at desc, d.tier nulls last,
            array_position(array['mvp', 'best_captain', 'most_improved', 'best_sub', 'all_hsl', 'caster'], n.category), y.votes desc, n.name;
$$;

---------------------------------------------------------------- Grants
revoke execute on function public.award_label(text), public.award_spots(text), public.award_person(public.season_award_nominees),
  public.award_teams(uuid, uuid), public.award_pool(uuid), public.award_add(uuid, text, text, text), public.award_tally(uuid),
  public.award_recused(uuid, uuid, uuid), public.award_audit(uuid, text, jsonb), public.award_reason(text), public.award_editable(uuid),
  public.award_vote_problem(uuid, uuid), public.award_block(public.season_award_nominees, uuid, uuid[], uuid)
  from public, anon, authenticated;
revoke execute on function public.admin_awards_prepare(uuid), public.admin_awards_open(uuid), public.admin_award_options(uuid, text),
  public.admin_award_add(uuid, text, text, text), public.admin_award_remove(uuid, text), public.admin_award_break_tie(uuid[], text),
  public.my_award_ballot(uuid), public.save_award_ballot(uuid, uuid[]) from public, anon;
grant execute on function public.admin_awards_prepare(uuid), public.admin_awards_open(uuid), public.admin_award_options(uuid, text),
  public.admin_award_add(uuid, text, text, text), public.admin_award_remove(uuid, text), public.admin_award_break_tie(uuid[], text),
  public.my_award_ballot(uuid), public.save_award_ballot(uuid, uuid[]) to authenticated;
revoke execute on function public.season_awards_page(uuid), public.award_seasons(), public.award_winners(uuid, uuid) from public;
grant execute on function public.season_awards_page(uuid), public.award_seasons(), public.award_winners(uuid, uuid)
  to anon, authenticated, service_role;

---------------------------------------------------------------- Readable audit lines
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action in (''awards_prepared'', ''awards_opened'', ''award_nominee_added'', ''award_nominee_removed'', ''award_tie_decided'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''owner'')) || '' '' || coalesce(p_actor_name, ''unknown'') || case p_action\n'
    '        when ''awards_prepared'' then '' drew up the award nominees for '' || coalesce(p_new ->> ''season'', ''a season'')\n'
    '        when ''awards_opened'' then '' opened award voting for '' || coalesce(p_new ->> ''season'', ''a season'')\n'
    '        else case p_action when ''award_nominee_added'' then '' nominated '' when ''award_nominee_removed'' then '' removed the nomination of ''\n'
    '             else '' broke a tie in favor of '' end || coalesce(p_new ->> ''player'', ''a player'')\n'
    '             || '' for '' || coalesce(p_new ->> ''award'', ''an award'') || '' ('' || coalesce(p_new ->> ''season'', ''a season'')\n'
    '             || ''). Reason: '' || coalesce(p_new ->> ''reason'', '''') end\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
