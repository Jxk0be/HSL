-- Availability poll (Season 2, docs/season2-features-plan.md section 7): players tick the hours they can
-- play a team-scheduled match, and the best shared times show in the matchup channel and on the match page.
-- A helper only (owner, Dec 19, 2026): nothing reads the answers but the poll itself. They never count as
-- proposing a time (rule 6.6), and a suggested time still goes through match_propose_time.

-- Off for every season that already exists, on for new ones.
alter table public.seasons add column availability_poll_enabled boolean not null default false;
alter table public.seasons alter column availability_poll_enabled set default true;

create table public.match_availability (
  match_id uuid not null references public.matches (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- Start times this player can make. Empty = answered, but none of them.
  slots timestamptz[] not null default '{}',
  updated_at timestamptz not null default now(),
  primary key (match_id, user_id)
);
create index match_availability_user_idx on public.match_availability (user_id);
comment on table public.match_availability is 'Availability poll answers. The two teams and staff can read them; written only by save_availability(_as).';

alter table public.match_availability enable row level security;
revoke all on public.match_availability from anon, authenticated;
grant select on public.match_availability to authenticated;
create policy "match_availability: teams and staff read" on public.match_availability
  for select to authenticated using ((select public.is_admin()) or public.is_party_to_match(match_id));

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.match_availability;
  end if;
end $$;

-- Open while a regular-season match of a season with the poll has no agreed time, from the Monday of its
-- week (or as soon as its channel exists) until there's no time left to offer.
create function public.availability_open(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.matches m
      join public.seasons s on s.id = m.season_id
     where m.id = p_match_id
       and s.availability_poll_enabled
       and m.stage = 'regular'
       and m.status = 'scheduled'
       and m.time_tbd
       and m.play_by >= now() + interval '1 hour'
       and (m.discord_match_channel_id is not null
            or now() >= date_trunc('week', m.play_by at time zone s.timezone) at time zone s.timezone)
  );
$$;

-- The start times on offer: on the hour, noon to 11 PM league time, from the match week's Monday to the
-- deadline, and at least an hour away.
create function public.availability_slots(p_match_id uuid)
returns table (day date, at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select d::date, (d + make_interval(hours => h)) at time zone s.timezone
    from public.matches m
    join public.seasons s on s.id = m.season_id
   cross join lateral generate_series(date_trunc('week', m.play_by at time zone s.timezone),
                                      date_trunc('day', m.play_by at time zone s.timezone), interval '1 day') d
   cross join generate_series(12, 23) h
   where m.id = p_match_id
     and (d + make_interval(hours => h)) at time zone s.timezone between now() + interval '1 hour' and m.play_by
   order by 2;
$$;

-- The players who count: everyone on the two rosters now, without managers, emergency subs and banned players.
create function public.availability_players(p_match_id uuid)
returns table (user_id uuid, team_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select tm.user_id, tm.team_id
    from public.matches m
    join public.team_members tm on tm.team_id in (m.home_team_id, m.away_team_id)
    join public.profiles p on p.id = tm.user_id
   where m.id = p_match_id
     and tm.left_at is null
     and not tm.is_emergency
     and tm.role <> 'manager'
     and (p.banned_until is null or p.banned_until <= now());
$$;

-- Everything the poll shows. `best`: up to 3 times 4 or more from both teams can make and that
-- match_time_problem() allows (most players first, then the fuller smaller side, then the earliest).
create function public.availability_state(p_match_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with m as (select * from public.matches where id = p_match_id),
  players as (
    select pl.user_id, pl.team_id, pl.team_id = m.home_team_id as home, a.slots, a.user_id is not null as answered
      from public.availability_players(p_match_id) pl
     cross join m
      left join public.match_availability a on a.match_id = p_match_id and a.user_id = pl.user_id
  ),
  counts as (
    select s.day, s.at,
           count(p.user_id) filter (where p.home)::int as home,
           count(p.user_id) filter (where not p.home)::int as away
      from public.availability_slots(p_match_id) s
      left join players p on s.at = any (p.slots)
     group by s.day, s.at
  ),
  best as (
    select c.at, row_number() over (order by c.home + c.away desc, least(c.home, c.away) desc, c.at) as n
      from counts c
     where c.home >= 4 and c.away >= 4 and public.match_time_problem(p_match_id, c.at) is null
     order by n
     limit 3
  )
  select jsonb_build_object(
    'open', public.availability_open(p_match_id),
    'slots', coalesce((select jsonb_agg(jsonb_build_object('day', day, 'at', at, 'home', home, 'away', away) order by at) from counts), '[]'),
    'best', coalesce((select jsonb_agg(at order by n) from best), '[]'),
    'players', jsonb_build_object('home', (select count(*) from players where home), 'away', (select count(*) from players where not home)),
    'answered', jsonb_build_object('home', (select count(*) from players where home and answered), 'away', (select count(*) from players where not home and answered)),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.user_id, 'team_id', p.team_id, 'discord_username', pr.discord_username,
                                          'activision_id', pr.activision_id, 'answered', p.answered, 'slots', coalesce(to_jsonb(p.slots), '[]'))
                       order by coalesce(pr.discord_username, pr.activision_id))
        from players p join public.profiles pr on pr.id = p.user_id), '[]')
  ) from m;
$$;

-- The site's read: the two teams and staff only.
create function public.match_availability_poll(p_match_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (public.is_admin() or public.is_party_to_match(p_match_id)) then
    raise exception 'Only the two teams and League Staff can see this poll' using errcode = '42501';
  end if;
  return public.availability_state(p_match_id);
end;
$$;

-- Saves a player's answer. With p_day only that league day is replaced (Discord asks day by day).
create function public.save_availability_as(p_actor uuid, p_match_id uuid, p_slots timestamptz[], p_day date default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.availability_players(p_match_id) where user_id = p_actor) then
    raise exception 'Only players on the two teams can answer this poll' using errcode = '42501';
  end if;
  if not public.availability_open(p_match_id) then
    raise exception 'This poll is closed';
  end if;
  insert into public.match_availability as a (match_id, user_id, slots)
  values (p_match_id, p_actor,
          array(select s.at from public.availability_slots(p_match_id) s where s.at = any (p_slots) and (p_day is null or s.day = p_day) order by s.at))
  on conflict (match_id, user_id) do update
    set slots = array(
          select s.at from public.availability_slots(p_match_id) s
           where case when p_day is null or s.day = p_day then s.at = any (p_slots) else s.at = any (a.slots) end
           order by s.at),
        updated_at = now();
  perform public.discord_sync_enqueue('availability_changed', jsonb_build_object('match_id', p_match_id));
end;
$$;

create function public.save_availability(p_match_id uuid, p_slots timestamptz[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.save_availability_as((select auth.uid()), p_match_id, p_slots);
end;
$$;

revoke execute on function public.availability_open(uuid), public.availability_slots(uuid), public.availability_players(uuid),
  public.availability_state(uuid), public.match_availability_poll(uuid), public.save_availability_as(uuid, uuid, timestamptz[], date),
  public.save_availability(uuid, timestamptz[]) from public, anon, authenticated;
grant execute on function public.match_availability_poll(uuid), public.save_availability(uuid, timestamptz[]) to authenticated;
grant execute on function public.availability_open(uuid), public.availability_state(uuid),
  public.save_availability_as(uuid, uuid, timestamptz[], date) to service_role;
