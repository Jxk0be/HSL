-- Tournaments: one-off single-elimination events run by Staff from the Control center, apart from the
-- season. Nothing here touches teams, matches, standings or player stats.
--   * Staff create one (draft), open registration, seed the teams, make the bracket and settle results.
--   * A captain registers a team (their league team's name and logo, or a new one) and invites players;
--     everyone accepts for themselves. A team takes a spot once it has enough players (ready_at), in that
--     order; later ones are on the waitlist.
--   * Both captains report the series score. Agreeing settles it and moves the winner on; Staff settle the rest.
-- The tables have no grants: everything goes through the functions below. tournament_activity is the only
-- readable one, so open pages know when to reload.

create table public.tournaments (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 3 and 60),
  description text check (char_length(description) <= 4000),
  status text not null default 'draft' check (status in ('draft', 'open', 'live', 'complete', 'canceled')),
  starts_at timestamptz not null,
  registration_closes_at timestamptz not null,
  max_teams integer not null default 16 check (max_teams in (4, 8, 16, 32, 64)),
  team_size integer not null default 4 check (team_size between 1 and 4),
  max_subs integer not null default 2 check (max_subs between 0 and 3),
  min_rank public.cod_rank check (min_rank <> 'crimson'),
  max_rank public.cod_rank check (max_rank <> 'crimson'),
  -- The mode of every map in order, by name, for the rounds before the semifinals, the semifinals and the
  -- final: three names = a best of 3. Names, so renaming or deleting a mode leaves old tournaments alone.
  modes text[] not null check (cardinality(modes) in (1, 3, 5, 7)),
  semifinal_modes text[] not null check (cardinality(semifinal_modes) in (1, 3, 5, 7)),
  final_modes text[] not null check (cardinality(final_modes) in (1, 3, 5, 7)),
  -- Free text, null = free / no prize. The site never takes or tracks money.
  entry_fee text check (char_length(entry_fee) <= 100),
  prize_pool text check (char_length(prize_pool) <= 100),
  -- No foreign key: tournament_entries already points here.
  winner_entry_id uuid,
  canceled_reason text,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  ended_at timestamptz,
  check (registration_closes_at <= starts_at),
  check (min_rank is null or max_rank is null or min_rank <= max_rank)
);
create index tournaments_created_by_idx on public.tournaments (created_by);

create table public.tournament_entries (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  name text not null check (char_length(name) between 2 and 40),
  tag text not null check (tag ~ '^[A-Za-z0-9]{2,5}$'),
  -- The league team that entered, for its current logo. No foreign key on purpose; the name and tag stay as entered.
  league_team_id uuid,
  captain_id uuid references public.profiles (id) on delete set null,
  status text not null default 'active' check (status in ('active', 'withdrawn', 'removed')),
  removed_reason text,
  -- When the team last reached enough players; null while it's short. Decides who gets the spots.
  ready_at timestamptz,
  seed integer,
  created_at timestamptz not null default now()
);
create unique index tournament_entries_name_idx on public.tournament_entries (tournament_id, lower(name)) where status = 'active';
create index tournament_entries_captain_idx on public.tournament_entries (captain_id);

create table public.tournament_players (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid not null references public.tournament_entries (id) on delete cascade,
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  status text not null default 'invited' check (status in ('invited', 'joined')),
  created_at timestamptz not null default now(),
  joined_at timestamptz,
  unique (entry_id, user_id)
);
-- One team per player per tournament.
create unique index tournament_players_once_idx on public.tournament_players (tournament_id, user_id) where status = 'joined';
create index tournament_players_user_idx on public.tournament_players (user_id);

create table public.tournament_matches (
  id uuid primary key default gen_random_uuid(),
  tournament_id uuid not null references public.tournaments (id) on delete cascade,
  round integer not null,
  slot integer not null,
  modes text[] not null check (cardinality(modes) in (1, 3, 5, 7)),
  best_of integer not null generated always as (cardinality(modes)) stored,
  home_entry_id uuid references public.tournament_entries (id),
  away_entry_id uuid references public.tournament_entries (id),
  status text not null default 'waiting' check (status in ('waiting', 'ready', 'disputed', 'done', 'bye')),
  home_score integer,
  away_score integer,
  winner_entry_id uuid references public.tournament_entries (id),
  forfeit boolean not null default false,
  -- What each captain sent: [home maps, away maps].
  home_report integer[],
  away_report integer[],
  settled_at timestamptz,
  unique (tournament_id, round, slot)
);
create index tournament_matches_home_idx on public.tournament_matches (home_entry_id);
create index tournament_matches_away_idx on public.tournament_matches (away_entry_id);
create index tournament_matches_winner_idx on public.tournament_matches (winner_entry_id);

create table public.tournament_activity (
  tournament_id uuid primary key references public.tournaments (id) on delete cascade,
  changed_at timestamptz not null default now()
);

alter table public.tournaments enable row level security;
alter table public.tournament_entries enable row level security;
alter table public.tournament_players enable row level security;
alter table public.tournament_matches enable row level security;
alter table public.tournament_activity enable row level security;
revoke all on public.tournaments, public.tournament_entries, public.tournament_players, public.tournament_matches, public.tournament_activity
  from anon, authenticated;
grant select on public.tournament_activity to anon, authenticated;
create policy "tournament_activity: public read" on public.tournament_activity for select to anon, authenticated using (true);

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.tournament_activity;
  end if;
end;
$$;

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind in (
  'comment_reply', 'comment_mention', 'match_reminder', 'playoff_seeded', 'playoff_match', 'champion',
  'match_time_proposed', 'match_time_declined', 'match_time_set', 'team_application', 'team_invite',
  'tournament_invite', 'tournament_match', 'tournament_update'));

-- ---------------------------------------------------------------------------------------------
-- Internal helpers (no grants)
-- ---------------------------------------------------------------------------------------------
create function public.tournament_touch(p_tournament uuid)
returns void language sql security definer set search_path = '' as $$
  insert into public.tournament_activity (tournament_id) values (p_tournament)
  on conflict (tournament_id) do update set changed_at = clock_timestamp();
$$;

create function public.tournament_audit(p_action text, p_tournament uuid, p_label text, p_data jsonb default '{}')
returns void language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          p_action, 'tournaments', p_tournament::text, p_data || jsonb_build_object('name', p_label));
$$;

/** Locks the tournament row, so registrations, results and Staff changes run one at a time. */
create function public.tournament_lock(p_tournament uuid)
returns public.tournaments language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
begin
  if auth.uid() is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  select * into t from public.tournaments where id = p_tournament for update;
  if not found or (t.status = 'draft' and not public.is_admin()) then
    raise exception 'That tournament doesn''t exist.' using errcode = 'P0002';
  end if;
  return t;
end;
$$;

/** Staff playing in a tournament can't run it; Admins are exempt, as everywhere (rule 13.3). */
create function public.tournament_can_staff(p_tournament uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.is_owner() or (public.is_admin() and not exists (
    select 1 from public.tournament_players p join public.tournament_entries e on e.id = p.entry_id
     where p.tournament_id = p_tournament and p.user_id = auth.uid() and p.status = 'joined' and e.status = 'active'));
$$;

create function public.tournament_staff_lock(p_tournament uuid)
returns public.tournaments language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  t := public.tournament_lock(p_tournament);
  if not public.tournament_can_staff(p_tournament) then
    raise exception 'Recused: you''re playing in this tournament, so another Staff member has to do this.' using errcode = '42501';
  end if;
  return t;
end;
$$;

/** Why this person can't play in the tournament, or null. */
create function public.tournament_player_problem(p_tournament uuid, p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select case
           when not p.is_player then 'This account isn''t a player account.'
           when p.banned_until > now() then 'Banned players can''t enter tournaments.'
           when p.activision_id is null or p.platform is null then 'Finish your profile first (Activision ID and platform).'
           when t.min_rank is null and t.max_rank is null then null
           when p.cod_rank is null then 'Set your rank on your profile first.'
           when p.cod_rank = 'crimson' then 'Choose your Crimson tier (Crimson 1, 2 or 3) on your profile first.'
           when not public.rank_in_range(p.cod_rank, t.min_rank, t.max_rank) then
             'This tournament is for ' || case
               when t.max_rank is null then public.rank_label(t.min_rank::text) || ' and above'
               when t.min_rank is null then public.rank_label(t.max_rank::text) || ' and below'
               when t.min_rank = t.max_rank then public.rank_label(t.min_rank::text) || ' only'
               else public.rank_label(t.min_rank::text) || ' to ' || public.rank_label(t.max_rank::text) end || '.'
         end
    from public.tournaments t, public.profiles p
   where t.id = p_tournament and p.id = p_user;
$$;

/** "Best of 3 Hijack", or "Best of 3: Hardpoint, Hijack, Hardpoint" when the maps differ. Mirrors formatText() in lib/tournaments.ts. */
create function public.tournament_format_text(p_modes text[])
returns text language sql immutable set search_path = '' as $$
  select 'Best of ' || cardinality(p_modes)
         || case when (select count(distinct m) from unnest(p_modes) m) = 1 then ' ' || p_modes[1] else ': ' || array_to_string(p_modes, ', ') end;
$$;

/** One format from the form. p_known: modes this tournament already uses, which may have been retired since. */
create function public.tournament_read_modes(p_modes jsonb, p_known text[])
returns text[] language plpgsql stable security definer set search_path = '' as $$
declare
  v_modes text[];
begin
  if jsonb_typeof(p_modes) is distinct from 'array' or jsonb_array_length(p_modes) not in (1, 3, 5, 7) then
    raise exception 'A series is a best of 1, 3, 5 or 7, with a mode for every map.' using errcode = 'P0001';
  end if;
  select array_agg(x order by i) into v_modes from jsonb_array_elements_text(p_modes) with ordinality as e(x, i);
  if exists (select 1 from unnest(v_modes) x
              where x is null or not (x = any (coalesce(p_known, '{}')) or exists (select 1 from public.game_modes g where g.name = x and g.active))) then
    raise exception 'Pick a mode for every map.' using errcode = 'P0001';
  end if;
  return v_modes;
end;
$$;

create function public.tournament_require_open(t public.tournaments)
returns void language plpgsql stable set search_path = '' as $$
begin
  if t.status <> 'open' or t.registration_closes_at <= now() then
    raise exception 'Registration is closed, so teams can''t change anymore.' using errcode = 'P0001';
  end if;
end;
$$;

/** Keeps ready_at in step with how many players have joined. */
create function public.tournament_refresh_ready(p_entry uuid)
returns void language sql security definer set search_path = '' as $$
  update public.tournament_entries e
     set ready_at = case
           when e.status = 'active' and (select count(*) from public.tournament_players p where p.entry_id = e.id and p.status = 'joined') >= t.team_size
             then coalesce(e.ready_at, clock_timestamp()) end
    from public.tournaments t
   where e.id = p_entry and t.id = e.tournament_id;
$$;

/** A league team's logo as it is now: replacing a logo deletes the old file, so the address is never copied. */
create function public.tournament_logo(p_team uuid)
returns text language sql stable security definer set search_path = '' as $$
  select logo_url from public.teams where id = p_team;
$$;

create function public.tournament_notify(p_entry uuid, p_kind text, p_key text, p_title text, p_body text)
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  select p.user_id, p_kind, p_key, left(p_title, 200), left(p_body, 300), '/tournaments/' || e.tournament_id, public.tournament_logo(e.league_team_id)
    from public.tournament_entries e
    join public.tournament_players p on p.entry_id = e.id and p.status = 'joined'
   where e.id = p_entry
  on conflict (user_id, ref_key) do nothing;
$$;

/** The seed order of a bracket's first round: 1, 8, 4, 5, 2, 7, 3, 6. Mirrors seedOrder() in lib/tournaments.ts. */
create function public.tournament_seed_order(p_size integer)
returns integer[] language plpgsql immutable set search_path = '' as $$
declare
  o integer[] := array[1];
  n integer := 1;
begin
  while n < p_size loop
    n := n * 2;
    select array_agg(x order by i, k) into o
      from unnest(o) with ordinality as u(s, i)
      cross join lateral (values (1, u.s), (2, n + 1 - u.s)) as v(k, x);
  end loop;
  return o;
end;
$$;

/** Puts a settled match's winner in the next round, or ends the tournament after the final. */
create function public.tournament_advance(p_match uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  m public.tournament_matches;
  n public.tournament_matches;
  v_home text;
  v_away text;
begin
  select * into m from public.tournament_matches where id = p_match;
  update public.tournament_matches x
     set home_entry_id = case when m.slot % 2 = 1 then m.winner_entry_id else x.home_entry_id end,
         away_entry_id = case when m.slot % 2 = 0 then m.winner_entry_id else x.away_entry_id end
   where x.tournament_id = m.tournament_id and x.round = m.round + 1 and x.slot = (m.slot + 1) / 2
  returning * into n;
  if n.id is null then
    update public.tournaments set status = 'complete', winner_entry_id = m.winner_entry_id, ended_at = now()
     where id = m.tournament_id;
    perform public.tournament_notify(m.winner_entry_id, 'tournament_update', 'tourney:' || m.tournament_id || ':won',
      'You won ' || t.name || '!', 'Congratulations.') from public.tournaments t where t.id = m.tournament_id;
    return;
  end if;
  if n.home_entry_id is not null and n.away_entry_id is not null then
    update public.tournament_matches set status = 'ready' where id = n.id;
    select e.name into v_home from public.tournament_entries e where e.id = n.home_entry_id;
    select e.name into v_away from public.tournament_entries e where e.id = n.away_entry_id;
    perform public.tournament_notify(x.id, 'tournament_match', format('tmatch:%s:%s:%s', n.id, n.home_entry_id, n.away_entry_id),
      'Next up: ' || v_home || ' vs ' || v_away, public.tournament_format_text(n.modes) || '. Captains report the score on the tournament page.')
      from unnest(array[n.home_entry_id, n.away_entry_id]) as x(id);
  end if;
end;
$$;

create function public.tournament_settle(p_match uuid, p_home integer, p_away integer, p_winner uuid, p_forfeit boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.tournament_matches
     set home_score = p_home, away_score = p_away, winner_entry_id = p_winner, forfeit = p_forfeit,
         status = 'done', settled_at = now()
   where id = p_match;
  perform public.tournament_advance(p_match);
end;
$$;

/** Takes a result back out of the bracket. Refused once the next match has a report or a result. */
create function public.tournament_unsettle(p_match uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  m public.tournament_matches;
  n public.tournament_matches;
begin
  select * into m from public.tournament_matches where id = p_match;
  select * into n from public.tournament_matches x
   where x.tournament_id = m.tournament_id and x.round = m.round + 1 and x.slot = (m.slot + 1) / 2;
  if n.status in ('done', 'disputed') or n.home_report is not null or n.away_report is not null then
    raise exception 'The next match already has a score. Clear that one first.' using errcode = 'P0001';
  end if;
  update public.tournament_matches x
     set home_entry_id = case when m.slot % 2 = 1 then null else x.home_entry_id end,
         away_entry_id = case when m.slot % 2 = 0 then null else x.away_entry_id end,
         status = 'waiting'
   where x.id = n.id;
  -- The players hear about it again if the same teams end up there.
  delete from public.notifications where kind = 'tournament_match' and ref_key like 'tmatch:' || n.id || ':%';
  update public.tournaments set status = 'live', winner_entry_id = null, ended_at = null
   where id = m.tournament_id and status = 'complete';
  update public.tournament_matches
     set home_score = null, away_score = null, winner_entry_id = null, forfeit = false, settled_at = null,
         home_report = null, away_report = null, status = 'ready'
   where id = p_match;
end;
$$;

create function public.tournament_check_score(p_best_of integer, p_home integer, p_away integer)
returns void language plpgsql immutable set search_path = '' as $$
declare
  v_need integer := p_best_of / 2 + 1;
begin
  if p_home is null or p_away is null or least(p_home, p_away) < 0
     or greatest(p_home, p_away) <> v_need or least(p_home, p_away) >= v_need then
    raise exception 'That isn''t a finished best of %: one team needs exactly % map wins.', p_best_of, v_need using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------------------------
/** Every tournament (drafts only for Staff), newest start first. */
create function public.tournaments_list()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', t.id, 'name', t.name, 'status', t.status, 'starts_at', t.starts_at,
           'registration_closes_at', t.registration_closes_at, 'max_teams', t.max_teams, 'team_size', t.team_size,
           'max_subs', t.max_subs, 'min_rank', t.min_rank, 'max_rank', t.max_rank,
           'modes', t.modes, 'semifinal_modes', t.semifinal_modes, 'final_modes', t.final_modes, 'entry_fee', t.entry_fee, 'prize_pool', t.prize_pool,
           'ready_teams', (select count(*) from public.tournament_entries e where e.tournament_id = t.id and e.status = 'active' and e.ready_at is not null),
           'winner', (select jsonb_build_object('name', e.name, 'tag', e.tag, 'logo_url', public.tournament_logo(e.league_team_id))
                        from public.tournament_entries e where e.id = t.winner_entry_id)
         ) order by t.starts_at desc), '[]')
    from public.tournaments t
   where t.status <> 'draft' or public.is_admin();
$$;

/** One tournament: teams, bracket and what the viewer can do. Null when there's nothing to show. */
create function public.tournament_page(p_tournament uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  t public.tournaments;
  v_me uuid := auth.uid();
  v_admin boolean := auth.uid() is not null and public.is_admin();
  v_staff boolean;
  v_entry uuid;
begin
  select * into t from public.tournaments where id = p_tournament;
  if not found or (t.status = 'draft' and not v_admin) then
    return null;
  end if;
  v_staff := v_me is not null and public.tournament_can_staff(t.id);
  select p.entry_id into v_entry
    from public.tournament_players p join public.tournament_entries e on e.id = p.entry_id
   where p.tournament_id = t.id and p.user_id = v_me and p.status = 'joined' and e.status = 'active';

  return jsonb_build_object(
    'tournament', to_jsonb(t) - 'created_by',
    'can_staff', v_staff,
    'my_entry_id', v_entry,
    'my_problem', case when v_me is not null then public.tournament_player_problem(t.id, v_me) end,
    'my_invites', coalesce((select jsonb_agg(p.entry_id order by p.created_at)
                              from public.tournament_players p join public.tournament_entries e on e.id = p.entry_id
                             where p.tournament_id = t.id and p.user_id = v_me and p.status = 'invited' and e.status = 'active'), '[]'),
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', e.id, 'name', e.name, 'tag', e.tag, 'logo_url', public.tournament_logo(e.league_team_id), 'captain_id', e.captain_id,
               'seed', e.seed, 'ready_at', e.ready_at, 'created_at', e.created_at,
               'players', (select coalesce(jsonb_agg(jsonb_build_object(
                                    'id', p.user_id, 'name', public.notice_name(p.user_id), 'avatar_url', pr.avatar_url,
                                    'rank', pr.cod_rank, 'joined', p.status = 'joined')
                                  order by p.user_id is distinct from e.captain_id, p.status = 'invited', coalesce(p.joined_at, p.created_at)), '[]')
                             from public.tournament_players p join public.profiles pr on pr.id = p.user_id
                            -- Who's still thinking about an invite is only for the team, the person and Staff.
                            where p.entry_id = e.id and (p.status = 'joined' or v_admin or p.user_id = v_me or e.id = v_entry)))
             order by e.seed nulls last, e.ready_at nulls last, e.created_at)
        from public.tournament_entries e
       where e.tournament_id = t.id
         and (e.status = 'active' or exists (select 1 from public.tournament_matches m where e.id in (m.home_entry_id, m.away_entry_id)))), '[]'),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'round', m.round, 'slot', m.slot, 'modes', m.modes, 'best_of', m.best_of, 'status', m.status,
               'home_entry_id', m.home_entry_id, 'away_entry_id', m.away_entry_id,
               'home_score', m.home_score, 'away_score', m.away_score,
               'winner_entry_id', m.winner_entry_id, 'forfeit', m.forfeit,
               'home_reported', m.home_report is not null, 'away_reported', m.away_report is not null,
               -- A captain never sees the other report before it's settled.
               'home_report', case when v_staff or m.home_entry_id = v_entry then to_jsonb(m.home_report) end,
               'away_report', case when v_staff or m.away_entry_id = v_entry then to_jsonb(m.away_report) end)
             order by m.round, m.slot)
        from public.tournament_matches m where m.tournament_id = t.id), '[]'));
end;
$$;

/** Players the captain can still invite, by name. */
create function public.tournament_invite_options(p_entry uuid, p_search text)
returns table (id uuid, name text, avatar_url text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not exists (select 1 from public.tournament_entries e where e.id = p_entry and e.captain_id = auth.uid() and e.status = 'active') then
    raise exception 'Only the team''s captain can invite players.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_search, ''))) < 2 then
    return;
  end if;
  return query
    select p.id, coalesce(p.activision_id, p.discord_username), p.avatar_url
      from public.profiles p
      join public.tournament_entries e on e.id = p_entry
     where (p.activision_id ilike public.like_pattern(p_search) or p.discord_username ilike public.like_pattern(p_search))
       and public.tournament_player_problem(e.tournament_id, p.id) is null
       and not exists (select 1 from public.tournament_players x
                        where x.user_id = p.id and (x.entry_id = p_entry or (x.tournament_id = e.tournament_id and x.status = 'joined')))
     order by p.activision_id
     limit 8;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Teams
-- ---------------------------------------------------------------------------------------------
create function public.tournament_invite_core(p_entry uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.tournament_players (entry_id, tournament_id, user_id)
  select e.id, e.tournament_id, p_user from public.tournament_entries e where e.id = p_entry;
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  select p_user, 'tournament_invite', 'tinvite:' || e.id, left(e.name || ' wants you for ' || t.name, 200),
         public.notice_name(e.captain_id) || ' invited you. Accept or decline on the tournament page.',
         '/tournaments/' || t.id, public.tournament_logo(e.league_team_id)
    from public.tournament_entries e join public.tournaments t on t.id = e.tournament_id
   where e.id = p_entry
  on conflict (user_id, ref_key) do update set read_at = null, created_at = now();
end;
$$;

/**
 * Register a team; the caller is its captain and first player. p_league_team: use that team's name, tag
 * and logo (its captain, co-captain or manager only) and invite its players, starters first.
 */
create function public.tournament_register(p_tournament uuid, p_name text default null, p_tag text default null, p_league_team uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments := public.tournament_lock(p_tournament);
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_tag text := btrim(coalesce(p_tag, ''));
  v_id uuid;
  v_problem text;
  r record;
begin
  perform public.tournament_require_open(t);
  v_problem := public.tournament_player_problem(t.id, auth.uid());
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  if exists (select 1 from public.tournament_players p where p.tournament_id = t.id and p.user_id = auth.uid() and p.status = 'joined') then
    raise exception 'You''re already on a team in this tournament.' using errcode = 'P0001';
  end if;
  if p_league_team is not null then
    if not public.is_captain_of_for(auth.uid(), p_league_team) then
      raise exception 'Only the captain, co-captain or manager can enter a league team.' using errcode = '42501';
    end if;
    select x.name, x.tag into v_name, v_tag
      from public.teams x where x.id = p_league_team and x.status = 'approved' and x.banned_at is null;
    if not found then
      raise exception 'That team can''t enter.' using errcode = 'P0001';
    end if;
  else
    if char_length(v_name) not between 2 and 40 then
      raise exception 'Team names are 2 to 40 characters.' using errcode = 'P0001';
    end if;
    if v_tag !~ '^[A-Za-z0-9]{2,5}$' then
      raise exception 'Tags are 2 to 5 letters or numbers.' using errcode = 'P0001';
    end if;
    if public.comment_blocked(v_name) or public.comment_blocked(v_tag) then
      raise exception 'That name isn''t allowed.' using errcode = 'P0001';
    end if;
  end if;
  if exists (select 1 from public.tournament_entries e where e.tournament_id = t.id and e.status = 'active' and lower(e.name) = lower(v_name)) then
    raise exception 'A team with that name is already in this tournament.' using errcode = 'P0001';
  end if;

  insert into public.tournament_entries (tournament_id, name, tag, league_team_id, captain_id)
  values (t.id, v_name, v_tag, p_league_team, auth.uid()) returning id into v_id;
  delete from public.tournament_players p where p.tournament_id = t.id and p.user_id = auth.uid();
  insert into public.tournament_players (entry_id, tournament_id, user_id, status, joined_at)
  values (v_id, t.id, auth.uid(), 'joined', now());
  if p_league_team is not null then
    for r in
      select m.user_id from public.team_members m
       where m.team_id = p_league_team and m.left_at is null and not m.is_emergency and m.role <> 'manager' and m.user_id <> auth.uid()
         and public.tournament_player_problem(t.id, m.user_id) is null
         and not exists (select 1 from public.tournament_players p where p.tournament_id = t.id and p.user_id = m.user_id and p.status = 'joined')
       order by m.role = 'sub', m.joined_at
       limit t.team_size + t.max_subs - 1
    loop
      perform public.tournament_invite_core(v_id, r.user_id);
    end loop;
  end if;
  perform public.tournament_refresh_ready(v_id);
  perform public.tournament_touch(t.id);
  return v_id;
end;
$$;

/** The entry's captain, while registration is open. */
create function public.tournament_captain_entry(p_entry uuid)
returns public.tournament_entries language plpgsql security definer set search_path = '' as $$
declare
  e public.tournament_entries;
begin
  select * into e from public.tournament_entries where id = p_entry;
  if e.id is null then
    raise exception 'That team doesn''t exist.' using errcode = 'P0002';
  end if;
  perform public.tournament_require_open(public.tournament_lock(e.tournament_id));
  select * into e from public.tournament_entries where id = p_entry;
  if e.status <> 'active' or e.captain_id is distinct from auth.uid() then
    raise exception 'Only the team''s captain can do that.' using errcode = '42501';
  end if;
  return e;
end;
$$;

create function public.tournament_invite(p_entry uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  e public.tournament_entries := public.tournament_captain_entry(p_entry);
  v_problem text;
begin
  if not exists (select 1 from public.profiles p where p.id = p_user) then
    raise exception 'That player doesn''t exist.' using errcode = 'P0002';
  end if;
  v_problem := public.tournament_player_problem(e.tournament_id, p_user);
  if v_problem is not null then
    raise exception 'That player can''t enter this tournament.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.tournament_players p where p.user_id = p_user and (p.entry_id = e.id or (p.tournament_id = e.tournament_id and p.status = 'joined'))) then
    raise exception 'That player is already invited or on a team in this tournament.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.tournament_players p where p.entry_id = e.id)
     >= (select t.team_size + t.max_subs from public.tournaments t where t.id = e.tournament_id) then
    raise exception 'Every spot is taken or has an invite out. Take one back first.' using errcode = 'P0001';
  end if;
  perform public.tournament_invite_core(e.id, p_user);
  perform public.tournament_touch(e.tournament_id);
end;
$$;

create function public.tournament_answer(p_entry uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
  v_problem text;
begin
  t := public.tournament_lock((select e.tournament_id from public.tournament_entries e where e.id = p_entry));
  if not exists (select 1 from public.tournament_players p join public.tournament_entries e on e.id = p.entry_id
                  where p.entry_id = p_entry and p.user_id = auth.uid() and p.status = 'invited' and e.status = 'active') then
    raise exception 'That invite isn''t open anymore.' using errcode = 'P0001';
  end if;
  if p_accept then
    perform public.tournament_require_open(t);
    v_problem := public.tournament_player_problem(t.id, auth.uid());
    if v_problem is not null then
      raise exception '%', v_problem using errcode = 'P0001';
    end if;
    if exists (select 1 from public.tournament_players p where p.tournament_id = t.id and p.user_id = auth.uid() and p.status = 'joined') then
      raise exception 'You''re already on a team in this tournament.' using errcode = 'P0001';
    end if;
    update public.tournament_players set status = 'joined', joined_at = now() where entry_id = p_entry and user_id = auth.uid();
    perform public.tournament_refresh_ready(p_entry);
  end if;
  -- Declining drops this invite; accepting drops the other teams' ones.
  delete from public.tournament_players p
   where p.tournament_id = t.id and p.user_id = auth.uid() and p.status = 'invited' and (p_accept or p.entry_id = p_entry);
  update public.notifications n set read_at = now()
   where n.user_id = auth.uid() and n.read_at is null and n.kind = 'tournament_invite'
     and n.link = '/tournaments/' || t.id and (p_accept or n.ref_key = 'tinvite:' || p_entry);
  perform public.tournament_touch(t.id);
end;
$$;

/** The captain takes a player or an invite off the team, or a player leaves. */
create function public.tournament_remove_player(p_entry uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
  v_captain uuid;
begin
  t := public.tournament_lock((select e.tournament_id from public.tournament_entries e where e.id = p_entry));
  perform public.tournament_require_open(t);
  select e.captain_id into v_captain from public.tournament_entries e where e.id = p_entry and e.status = 'active';
  if auth.uid() is distinct from v_captain and auth.uid() is distinct from p_user then
    raise exception 'Only the team''s captain can do that.' using errcode = '42501';
  end if;
  if p_user = v_captain then
    raise exception 'The captain can''t leave. Withdraw the team instead.' using errcode = 'P0001';
  end if;
  delete from public.tournament_players where entry_id = p_entry and user_id = p_user;
  delete from public.notifications where user_id = p_user and ref_key = 'tinvite:' || p_entry;
  perform public.tournament_refresh_ready(p_entry);
  perform public.tournament_touch(t.id);
end;
$$;

create function public.tournament_drop_entry(p_entry uuid, p_status text, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.tournament_entries set status = p_status, removed_reason = p_reason, ready_at = null, seed = null where id = p_entry;
  delete from public.notifications where ref_key = 'tinvite:' || p_entry;
  delete from public.tournament_players where entry_id = p_entry;
end;
$$;

/** Allowed after registration closes too, until the bracket is made. */
create function public.tournament_withdraw(p_entry uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
begin
  t := public.tournament_lock((select e.tournament_id from public.tournament_entries e where e.id = p_entry));
  if not exists (select 1 from public.tournament_entries e where e.id = p_entry and e.captain_id = auth.uid() and e.status = 'active') then
    raise exception 'Only the team''s captain can do that.' using errcode = '42501';
  end if;
  if t.status <> 'open' then
    raise exception 'The bracket is set. Tell Staff if you can''t play.' using errcode = 'P0001';
  end if;
  perform public.tournament_drop_entry(p_entry, 'withdrawn', null);
  perform public.tournament_touch(t.id);
end;
$$;

/** A captain sends the series score. The second matching report settles the match. */
create function public.tournament_report(p_match uuid, p_home integer, p_away integer)
returns text language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
  m public.tournament_matches;
  v_home boolean;
  v_away boolean;
begin
  t := public.tournament_lock((select x.tournament_id from public.tournament_matches x where x.id = p_match));
  select * into m from public.tournament_matches where id = p_match;
  v_home := exists (select 1 from public.tournament_entries e where e.id = m.home_entry_id and e.captain_id = auth.uid());
  v_away := exists (select 1 from public.tournament_entries e where e.id = m.away_entry_id and e.captain_id = auth.uid());
  if not (v_home or v_away) then
    raise exception 'Only the two captains can report this match.' using errcode = '42501';
  end if;
  if t.status <> 'live' or m.status not in ('ready', 'disputed') then
    raise exception 'This match can''t be reported right now.' using errcode = 'P0001';
  end if;
  if t.starts_at > now() then
    raise exception 'The tournament hasn''t started yet.' using errcode = 'P0001';
  end if;
  perform public.tournament_check_score(m.best_of, p_home, p_away);
  update public.tournament_matches
     set home_report = case when v_home then array[p_home, p_away] else home_report end,
         away_report = case when v_away then array[p_home, p_away] else away_report end
   where id = p_match returning * into m;
  perform public.tournament_touch(t.id);
  if m.home_report is null or m.away_report is null then
    return 'waiting';
  end if;
  if m.home_report = m.away_report then
    perform public.tournament_settle(m.id, p_home, p_away, case when p_home > p_away then m.home_entry_id else m.away_entry_id end, false);
    return 'done';
  end if;
  update public.tournament_matches set status = 'disputed' where id = p_match;
  return 'disputed';
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Staff
-- ---------------------------------------------------------------------------------------------
/** Create (p_tournament null) or edit. Team size, subs and ranks are fixed once a team has registered; only the text, entry and prize after the bracket is made. */
create function public.admin_tournament_save(p_tournament uuid default null, p_data jsonb default '{}')
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
  n public.tournaments;
  v_name text := btrim(coalesce(p_data ->> 'name', ''));
  v_text text := nullif(btrim(coalesce(p_data ->> 'description', '')), '');
  v_entry text := nullif(btrim(coalesce(p_data ->> 'entry_fee', '')), '');
  v_prize text := nullif(btrim(coalesce(p_data ->> 'prize_pool', '')), '');
  v_known text[];
  -- What teams signed up for: the public log says exactly how it changed.
  v_money text := '';
begin
  if p_tournament is not null then
    t := public.tournament_staff_lock(p_tournament);
    if t.status = 'canceled' then
      raise exception 'This tournament is canceled.' using errcode = 'P0001';
    end if;
  elsif not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  if char_length(v_name) not between 3 and 60 then
    raise exception 'The name is 3 to 60 characters.' using errcode = 'P0001';
  end if;
  if char_length(v_text) > 4000 then
    raise exception 'The details are at most 4,000 characters.' using errcode = 'P0001';
  end if;
  if char_length(v_entry) > 100 or char_length(v_prize) > 100 then
    raise exception 'Entry and prize pool are at most 100 characters each.' using errcode = 'P0001';
  end if;
  if v_entry is distinct from t.entry_fee then
    v_money := format(', entry %s → %s', coalesce(t.entry_fee, 'free'), coalesce(v_entry, 'free'));
  end if;
  if v_prize is distinct from t.prize_pool then
    v_money := v_money || format(', prize pool %s → %s', coalesce(t.prize_pool, 'none'), coalesce(v_prize, 'none'));
  end if;
  if t.status in ('live', 'complete') then
    update public.tournaments set name = v_name, description = v_text, entry_fee = v_entry, prize_pool = v_prize where id = t.id;
    perform public.tournament_audit('changed the text of', t.id, 'tournament ' || v_name || v_money);
    perform public.tournament_touch(t.id);
    return t.id;
  end if;

  n.starts_at := (p_data ->> 'starts_at')::timestamptz;
  n.registration_closes_at := (p_data ->> 'registration_closes_at')::timestamptz;
  n.max_teams := (p_data ->> 'max_teams')::integer;
  n.team_size := (p_data ->> 'team_size')::integer;
  n.max_subs := (p_data ->> 'max_subs')::integer;
  n.min_rank := nullif(p_data ->> 'min_rank', '')::public.cod_rank;
  n.max_rank := nullif(p_data ->> 'max_rank', '')::public.cod_rank;
  v_known := t.modes || t.semifinal_modes || t.final_modes;
  n.modes := public.tournament_read_modes(p_data -> 'modes', v_known);
  n.semifinal_modes := public.tournament_read_modes(p_data -> 'semifinal_modes', v_known);
  n.final_modes := public.tournament_read_modes(p_data -> 'final_modes', v_known);
  if n.starts_at is null or n.registration_closes_at is null then
    raise exception 'Pick when registration closes and when the tournament starts.' using errcode = 'P0001';
  end if;
  if n.starts_at is distinct from t.starts_at and n.starts_at <= now() then
    raise exception 'The start has to be in the future.' using errcode = 'P0001';
  end if;
  if n.registration_closes_at > n.starts_at then
    raise exception 'Registration has to close before the tournament starts.' using errcode = 'P0001';
  end if;
  if n.min_rank > n.max_rank then
    raise exception 'The lowest rank is above the highest rank.' using errcode = 'P0001';
  end if;

  if t.id is null then
    insert into public.tournaments (name, description, starts_at, registration_closes_at, max_teams, team_size, max_subs,
                                    min_rank, max_rank, modes, semifinal_modes, final_modes, entry_fee, prize_pool, created_by)
    values (v_name, v_text, n.starts_at, n.registration_closes_at, n.max_teams, n.team_size, n.max_subs,
            n.min_rank, n.max_rank, n.modes, n.semifinal_modes, n.final_modes, v_entry, v_prize, auth.uid())
    returning * into t;
    -- A draft is private until it opens, and the audit log is public: opening it is the first line there.
    perform public.tournament_touch(t.id);
    return t.id;
  end if;

  if (n.team_size, n.max_subs, n.min_rank, n.max_rank) is distinct from (t.team_size, t.max_subs, t.min_rank, t.max_rank)
     and exists (select 1 from public.tournament_entries e where e.tournament_id = t.id and e.status = 'active') then
    raise exception 'Teams have registered, so team size, subs and ranks can''t change anymore.' using errcode = 'P0001';
  end if;
  update public.tournaments
     set name = v_name, description = v_text, starts_at = n.starts_at, registration_closes_at = n.registration_closes_at,
         max_teams = n.max_teams, team_size = n.team_size, max_subs = n.max_subs, min_rank = n.min_rank, max_rank = n.max_rank,
         modes = n.modes, semifinal_modes = n.semifinal_modes, final_modes = n.final_modes, entry_fee = v_entry, prize_pool = v_prize
   where id = t.id;
  if t.status <> 'draft' then
    perform public.tournament_audit('changed the settings of', t.id, 'tournament ' || v_name || v_money);
  end if;
  perform public.tournament_touch(t.id);
  return t.id;
end;
$$;

create function public.admin_tournament_open(p_tournament uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments := public.tournament_staff_lock(p_tournament);
begin
  if t.status <> 'draft' then
    raise exception 'Registration was already opened.' using errcode = 'P0001';
  end if;
  if t.registration_closes_at <= now() then
    raise exception 'The registration deadline is in the past. Change it first.' using errcode = 'P0001';
  end if;
  update public.tournaments set status = 'open' where id = t.id;
  perform public.tournament_audit('opened registration for', t.id, 'tournament ' || t.name);
  perform public.tournament_touch(t.id);
end;
$$;

/** A draft is deleted; anything people have seen is kept as canceled, with a public reason. */
create function public.admin_tournament_cancel(p_tournament uuid, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments := public.tournament_staff_lock(p_tournament);
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if t.status = 'draft' then
    delete from public.tournaments where id = t.id;
    return;
  end if;
  if t.status not in ('open', 'live') then
    raise exception 'This tournament is already over.' using errcode = 'P0001';
  end if;
  if char_length(v_reason) not between 3 and 300 then
    raise exception 'Give a reason (3 to 300 characters). Everyone can see it.' using errcode = 'P0001';
  end if;
  update public.tournaments set status = 'canceled', canceled_reason = v_reason, ended_at = now() where id = t.id;
  delete from public.notifications n using public.tournament_entries e where e.tournament_id = t.id and n.ref_key = 'tinvite:' || e.id;
  perform public.tournament_notify(e.id, 'tournament_update', 'tourney:' || t.id || ':canceled', t.name || ' is canceled', v_reason)
     from public.tournament_entries e where e.tournament_id = t.id and e.status = 'active';
  perform public.tournament_audit('canceled', t.id, format('tournament %s (%s)', t.name, v_reason), jsonb_build_object('reason', v_reason));
  perform public.tournament_touch(t.id);
end;
$$;

/** Before the bracket is made. Afterward a team that can't play forfeits its match. */
create function public.admin_tournament_remove_entry(p_entry uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
  e public.tournament_entries;
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  t := public.tournament_staff_lock((select x.tournament_id from public.tournament_entries x where x.id = p_entry));
  select * into e from public.tournament_entries where id = p_entry;
  if e.id is null or e.status <> 'active' then
    raise exception 'That team isn''t in the tournament.' using errcode = 'P0002';
  end if;
  if t.status <> 'open' then
    raise exception 'The bracket is set. Record a forfeit instead.' using errcode = 'P0001';
  end if;
  if char_length(v_reason) not between 3 and 300 then
    raise exception 'Give a reason (3 to 300 characters). Everyone can see it.' using errcode = 'P0001';
  end if;
  perform public.tournament_notify(e.id, 'tournament_update', 'tremoved:' || e.id, e.name || ' was taken out of ' || t.name, v_reason);
  perform public.tournament_drop_entry(e.id, 'removed', v_reason);
  perform public.tournament_audit('removed', t.id, format('team %s from tournament %s (%s)', e.name, t.name, v_reason), jsonb_build_object('reason', v_reason));
  perform public.tournament_touch(t.id);
end;
$$;

/**
 * Make the bracket from the teams in seed order (every one of them ready). Top seeds get the byes. It can be
 * made again until a score comes in. Registration ends here.
 */
create function public.admin_tournament_build(p_tournament uuid, p_seeds uuid[])
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments := public.tournament_staff_lock(p_tournament);
  v_n integer := coalesce(array_length(p_seeds, 1), 0);
  v_size integer := 2;
  v_rounds integer := 1;
  v_order integer[];
  v_bad text;
  r integer;
  m record;
begin
  if t.status not in ('open', 'live') then
    raise exception 'The bracket can''t be made right now.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.tournament_matches x where x.tournament_id = t.id
              and (x.status in ('done', 'disputed') or x.home_report is not null or x.away_report is not null)) then
    raise exception 'A match already has a score, so the bracket can''t be made again.' using errcode = 'P0001';
  end if;
  if v_n < 2 then
    raise exception 'A bracket needs at least 2 teams.' using errcode = 'P0001';
  end if;
  if v_n > t.max_teams then
    raise exception 'This tournament has room for % teams.', t.max_teams using errcode = 'P0001';
  end if;
  if (select count(distinct e.id) from public.tournament_entries e
       where e.id = any (p_seeds) and e.tournament_id = t.id and e.status = 'active' and e.ready_at is not null) <> v_n then
    raise exception 'The teams changed since you opened this page. Check the list and try again.' using errcode = 'P0001';
  end if;
  select string_agg(distinct format('%s (%s)', public.notice_name(p.user_id), e.name), ', ') into v_bad
    from public.tournament_players p
    join public.tournament_entries e on e.id = p.entry_id
    join public.profiles pr on pr.id = p.user_id
   where p.entry_id = any (p_seeds) and p.status = 'joined' and pr.banned_until > now();
  if v_bad is not null then
    raise exception 'Banned players are on these teams: %. Remove the team first.', v_bad using errcode = 'P0001';
  end if;

  while v_size < v_n loop
    v_size := v_size * 2;
    v_rounds := v_rounds + 1;
  end loop;
  v_order := public.tournament_seed_order(v_size);
  delete from public.tournament_matches x where x.tournament_id = t.id;
  update public.tournament_entries e set seed = array_position(p_seeds, e.id) where e.tournament_id = t.id;
  delete from public.notifications n using public.tournament_entries e where e.tournament_id = t.id and n.ref_key = 'tinvite:' || e.id;
  delete from public.tournament_players p where p.tournament_id = t.id and p.status = 'invited';
  update public.tournaments set status = 'live' where id = t.id;

  for r in 1..v_rounds loop
    insert into public.tournament_matches (tournament_id, round, slot, modes)
    select t.id, r, s, case v_rounds - r when 0 then t.final_modes when 1 then t.semifinal_modes else t.modes end
      from generate_series(1, v_size / (2 ^ r)::integer) s;
  end loop;
  -- A seed past the last team is empty: the top seeds have a bye. The lower number is always home.
  update public.tournament_matches x
     set home_entry_id = p_seeds[v_order[2 * x.slot - 1]], away_entry_id = p_seeds[v_order[2 * x.slot]],
         status = case when v_order[2 * x.slot] > v_n then 'bye' else 'ready' end,
         winner_entry_id = case when v_order[2 * x.slot] > v_n then p_seeds[v_order[2 * x.slot - 1]] end
   where x.tournament_id = t.id and x.round = 1;
  for m in select x.id from public.tournament_matches x where x.tournament_id = t.id and x.status = 'bye' order by x.slot loop
    perform public.tournament_advance(m.id);
  end loop;
  perform public.tournament_notify(e.id, 'tournament_update', 'tourney:' || t.id || ':bracket', 'The ' || t.name || ' bracket is out',
                                   format('%s is seed %s of %s.', e.name, e.seed, v_n))
     from public.tournament_entries e where e.tournament_id = t.id and e.seed is not null;
  perform public.tournament_audit('made the bracket of', t.id, format('tournament %s (%s teams)', t.name, v_n));
  perform public.tournament_touch(t.id);
end;
$$;

/**
 * Settle or correct a match. p_forfeit: the team that forfeits (the scores are then ignored). No scores and no
 * forfeit: clear the result, so it can be played or reported again.
 */
create function public.admin_tournament_result(p_match uuid, p_home integer default null, p_away integer default null, p_forfeit uuid default null, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t public.tournaments;
  m public.tournament_matches;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_need integer;
  v_winner uuid;
  v_label text;
  v_clear boolean := p_home is null and p_away is null and p_forfeit is null;
begin
  t := public.tournament_staff_lock((select x.tournament_id from public.tournament_matches x where x.id = p_match));
  select * into m from public.tournament_matches where id = p_match;
  if t.status not in ('live', 'complete') or m.status not in ('ready', 'disputed', 'done') then
    raise exception 'This match can''t have a score yet.' using errcode = 'P0001';
  end if;
  if char_length(v_reason) not between 3 and 300 then
    raise exception 'Give a reason (3 to 300 characters). Everyone can see it.' using errcode = 'P0001';
  end if;
  v_need := m.best_of / 2 + 1;
  if p_forfeit is not null then
    if p_forfeit not in (m.home_entry_id, m.away_entry_id) then
      raise exception 'That team isn''t in this match.' using errcode = 'P0001';
    end if;
    v_winner := case when p_forfeit = m.home_entry_id then m.away_entry_id else m.home_entry_id end;
    p_home := case when p_forfeit = m.home_entry_id then 0 else v_need end;
    p_away := case when p_forfeit = m.home_entry_id then v_need else 0 end;
  elsif not v_clear then
    perform public.tournament_check_score(m.best_of, p_home, p_away);
    v_winner := case when p_home > p_away then m.home_entry_id else m.away_entry_id end;
  end if;

  if m.status = 'done' and m.winner_entry_id = v_winner then
    -- Same winner: the rest of the bracket stays as it is.
    update public.tournament_matches set home_score = p_home, away_score = p_away, forfeit = p_forfeit is not null where id = m.id;
  else
    if m.status = 'done' then
      perform public.tournament_unsettle(m.id);
    elsif v_clear then
      update public.tournament_matches set home_report = null, away_report = null, status = 'ready' where id = m.id;
    end if;
    if not v_clear then
      perform public.tournament_settle(m.id, p_home, p_away, v_winner, p_forfeit is not null);
    end if;
  end if;

  select format('%s vs %s in tournament %s', h.name, a.name, t.name) into v_label
    from public.tournament_entries h, public.tournament_entries a where h.id = m.home_entry_id and a.id = m.away_entry_id;
  perform public.tournament_audit(
    case when v_clear then 'cleared the score of' when p_forfeit is not null then 'recorded a forfeit in' else 'set the score of' end, t.id,
    v_label || case when v_clear then ''
                    when p_forfeit is not null then format(', so %s wins', (select e.name from public.tournament_entries e where e.id = v_winner))
                    else format(' to %s–%s', p_home, p_away) end || format(' (%s)', v_reason),
    jsonb_build_object('match_id', m.id, 'reason', v_reason));
  perform public.tournament_touch(t.id);
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------------------------
do $$
declare
  f record;
  v_public text[] := array['tournaments_list', 'tournament_page'];
  v_signed_in text[] := array['tournament_invite_options', 'tournament_register', 'tournament_invite', 'tournament_answer',
    'tournament_remove_player', 'tournament_withdraw', 'tournament_report', 'admin_tournament_save', 'admin_tournament_open',
    'admin_tournament_cancel', 'admin_tournament_remove_entry', 'admin_tournament_build', 'admin_tournament_result'];
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p
            where p.pronamespace = 'public'::regnamespace and (p.proname like 'tournament%' or p.proname like 'admin\_tournament%')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname = any (v_public) then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    elsif f.proname = any (v_signed_in) then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end;
$$;
