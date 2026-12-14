-- Pick'em: call the winners, no stakes. Anyone signed in can play.
--  * Playoffs: one full bracket per person (7 winners + how many maps the final goes). Closes when round 1
--    starts. Quarterfinals are worth 1 point, semifinals 2, the final 4; closest on the final's maps breaks ties.
--  * Regular season: one pick per match, 1 point each, open until the match starts (or its deadline while no
--    time is set). Ranked per week and for the season; fewer wrong picks breaks ties.
-- Nothing is stored about points: they're worked out from the results every time, so corrections fix themselves.
-- user_id points at auth.users, not profiles, so PostgREST sees no new path between exposed tables.

create table public.pickem_brackets (
  -- Changing the seeds replaces the bracket, which clears its picks.
  season_id uuid not null references public.playoff_brackets (season_id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  picks jsonb not null,
  final_maps smallint not null constraint pickem_brackets_final_maps_check check (final_maps between 4 and 7),
  saved_at timestamptz not null default now(),
  primary key (season_id, user_id)
);
comment on column public.pickem_brackets.picks is 'Bracket slot (QF1 … F) → the team picked to win it';
create index pickem_brackets_user_idx on public.pickem_brackets (user_id);

create table public.pickem_picks (
  match_id uuid not null references public.matches (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,
  saved_at timestamptz not null default now(),
  primary key (match_id, user_id)
);
create index pickem_picks_user_idx on public.pickem_picks (user_id);
create index pickem_picks_team_idx on public.pickem_picks (team_id);

alter table public.pickem_brackets enable row level security;
alter table public.pickem_picks enable row level security;
revoke all on public.pickem_brackets, public.pickem_picks from anon, authenticated;
grant select on public.pickem_brackets, public.pickem_picks to authenticated;
-- Everyone else's picks stay private until they close (pickem_crowd, pickem_leaderboard).
create policy "pickem_brackets: own read" on public.pickem_brackets for select to authenticated using (user_id = (select auth.uid()));
create policy "pickem_picks: own read" on public.pickem_picks for select to authenticated using (user_id = (select auth.uid()));

---------------------------------------------------------------- What's open
create function public.pickem_bracket_open(p_season_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.playoff_brackets b join public.seasons s on s.id = b.season_id
     where b.season_id = p_season_id and s.status in ('regular', 'playoffs')
       and now() < public.try_timestamptz(b.deadlines ->> 'start')
       and not exists (
         select 1 from public.matches m
          where m.season_id = b.season_id and m.bracket_slot is not null
            and (m.status not in ('scheduled', 'checkin_open', 'cancelled')
                 or exists (select 1 from public.match_maps mm where mm.match_id = m.id)))
  );
$$;

-- While no time is agreed, scheduled_at holds the deadline.
create function public.pickem_match_open(m public.matches)
returns boolean language sql stable set search_path = '' as $$
  select m.stage = 'regular' and m.counted and m.status in ('scheduled', 'checkin_open') and now() < m.scheduled_at;
$$;

---------------------------------------------------------------- Saving
create function public.pickem_player()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Sign in to make your picks.' using errcode = '42501';
  end if;
  if exists (select 1 from public.profiles p where p.id = v_uid and p.banned_until > now()) then
    raise exception 'Banned accounts can''t play pick''em.' using errcode = 'P0001';
  end if;
  return v_uid;
end;
$$;

create function public.pickem_save_bracket(p_season_id uuid, p_picks jsonb, p_final_maps integer)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := public.pickem_player();
  v_seeds uuid[];
  v_clean jsonb := '{}';
  v_pick uuid;
  v_sides uuid[];
  s record;
begin
  -- Locked so the seeds can't change under us.
  select b.seeds into v_seeds from public.playoff_brackets b where b.season_id = p_season_id for share;
  if not found then
    raise exception 'The playoff bracket isn''t set yet.' using errcode = 'P0001';
  end if;
  if not public.pickem_bracket_open(p_season_id) then
    raise exception 'Playoff picks are closed: round 1 has started.' using errcode = 'P0001';
  end if;
  if p_final_maps is null or p_final_maps not between 4 and 7 then
    raise exception 'Pick how many maps the final goes: 4 to 7.' using errcode = 'P0001';
  end if;
  for s in select * from public.playoff_slots() order by sort loop
    select array_agg(case when src like 'seed:%' then v_seeds[split_part(src, ':', 2)::int]
                          else (v_clean ->> split_part(src, ':', 2))::uuid end)
      into v_sides
      from unnest(array[s.home_src, s.away_src]) src;
    v_pick := public.try_uuid(p_picks ->> s.slot);
    if v_pick is null then
      raise exception 'Pick a winner for every match first (% is empty).', s.name using errcode = 'P0001';
    end if;
    if v_pick <> all (v_sides) then
      raise exception 'Your % pick isn''t in that match. Check the rounds before it.', s.name using errcode = 'P0001';
    end if;
    v_clean := v_clean || jsonb_build_object(s.slot, v_pick);
  end loop;
  insert into public.pickem_brackets (season_id, user_id, picks, final_maps)
  values (p_season_id, v_uid, v_clean, p_final_maps)
  on conflict (season_id, user_id) do update set picks = excluded.picks, final_maps = excluded.final_maps, saved_at = now();
end;
$$;

create function public.pickem_pick(p_match_id uuid, p_team_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := public.pickem_player();
  m public.matches;
begin
  select * into m from public.matches where id = p_match_id for share;
  if not found or m.stage <> 'regular' then
    raise exception 'That match isn''t part of the weekly pick''em.' using errcode = 'P0001';
  end if;
  if not public.pickem_match_open(m) then
    raise exception 'Picks for this match are closed.' using errcode = 'P0001';
  end if;
  if p_team_id is null or p_team_id not in (m.home_team_id, m.away_team_id) then
    raise exception 'Pick one of the two teams in the match.' using errcode = 'P0001';
  end if;
  insert into public.pickem_picks (match_id, user_id, team_id) values (p_match_id, v_uid, p_team_id)
  on conflict (match_id, user_id) do update set team_id = excluded.team_id, saved_at = now();
end;
$$;

---------------------------------------------------------------- Reading
-- p_stage 'playoff' (everyone with a bracket) or 'regular' (everyone with a settled pick; one week or all).
-- Champion picks stay hidden until picks close. Discord names only for signed-in viewers and the bot.
create function public.pickem_leaderboard(p_season_id uuid, p_stage text, p_week integer default null)
returns table (rank bigint, user_id uuid, name text, avatar_url text, calling_card text, points integer, correct integer, decided integer,
               champion_team_id uuid, final_maps smallint)
language sql stable security definer set search_path = '' as $$
  with won as (
    select s.slot, (2 ^ (s.round - 1))::integer as pts, m.winner_team_id, m.status, m.home_series + m.away_series as maps
      from public.playoff_slots() s
      join public.matches m on m.season_id = p_season_id and m.bracket_slot = s.slot
     where p_stage = 'playoff' and m.status in ('confirmed', 'forfeit') and m.winner_team_id is not null
  ),
  lines as (
    select b.user_id,
           coalesce(sum(w.pts) filter (where b.picks ->> w.slot = w.winner_team_id::text), 0)::integer as points,
           (count(*) filter (where b.picks ->> w.slot = w.winner_team_id::text))::integer as correct,
           count(w.slot)::integer as decided,
           -- A forfeited final has no map count, so nobody is closer.
           abs(b.final_maps - (select f.maps from won f where f.slot = 'F' and f.status = 'confirmed'))::integer as miss,
           case when not public.pickem_bracket_open(p_season_id) then (b.picks ->> 'F')::uuid end as champion,
           case when not public.pickem_bracket_open(p_season_id) then b.final_maps end as final_maps
      from public.pickem_brackets b
      left join won w on true
     where p_stage = 'playoff' and b.season_id = p_season_id
     group by b.user_id, b.picks, b.final_maps
    union all
    select k.user_id,
           (count(*) filter (where k.team_id = m.winner_team_id))::integer,
           (count(*) filter (where k.team_id = m.winner_team_id))::integer,
           count(*)::integer,
           (count(*) filter (where k.team_id <> m.winner_team_id))::integer,
           null, null
      from public.pickem_picks k
      join public.matches m on m.id = k.match_id
     where p_stage = 'regular' and m.season_id = p_season_id and m.stage = 'regular' and m.counted
       and (p_week is null or m.week = p_week)
       and m.status in ('confirmed', 'forfeit') and m.winner_team_id is not null
       and k.team_id in (m.home_team_id, m.away_team_id)
     group by k.user_id
  )
  select rank() over (order by l.points desc, l.miss nulls last), l.user_id,
         coalesce(p.activision_id, case when (select auth.role()) in ('authenticated', 'service_role') then p.discord_username end, 'A Discord member'),
         p.avatar_url, p.calling_card, l.points, l.correct, l.decided, l.champion, l.final_maps
    from lines l join public.profiles p on p.id = l.user_id
   order by 1, 3;
$$;

-- How everyone picked, only for what's closed. `pick` is a bracket slot or a match id.
create function public.pickem_crowd(p_season_id uuid)
returns table (pick text, team_id uuid, picks integer)
language sql stable security definer set search_path = '' as $$
  select e.key, e.value::uuid, count(*)::integer
    from public.pickem_brackets b cross join lateral jsonb_each_text(b.picks) e
   where b.season_id = p_season_id and not public.pickem_bracket_open(p_season_id)
   group by e.key, e.value
  union all
  select m.id::text, k.team_id, count(*)::integer
    from public.pickem_picks k join public.matches m on m.id = k.match_id
   where m.season_id = p_season_id and not public.pickem_match_open(m)
   group by m.id, k.team_id;
$$;

revoke execute on function public.pickem_player(), public.pickem_match_open(public.matches) from public, anon, authenticated;
revoke execute on function public.pickem_save_bracket(uuid, jsonb, integer), public.pickem_pick(uuid, uuid) from public, anon;
grant execute on function public.pickem_save_bracket(uuid, jsonb, integer), public.pickem_pick(uuid, uuid) to authenticated;
revoke execute on function public.pickem_bracket_open(uuid), public.pickem_leaderboard(uuid, text, integer), public.pickem_crowd(uuid) from public;
grant execute on function public.pickem_bracket_open(uuid), public.pickem_leaderboard(uuid, text, integer), public.pickem_crowd(uuid)
  to anon, authenticated, service_role;
