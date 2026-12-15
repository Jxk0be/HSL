-- Divisions as data (Season 2 plan, docs/season2-divisions-plan.md, step 2).
--
-- * divisions.min_rank / max_rank: the rank range a division is for (null = open on that side; both null =
--   no limit, like Season 1's Premier). Every later tag, warning and check reads these: nothing hard-codes
--   "Crimson 2". Ranges in one season may not overlap. The old 'crimson' can't be a bound (it's not a tier).
-- * division_for_rank(season, rank): the division a rank belongs in. A division with a range wins over one
--   without; the old 'crimson' only matches divisions without limits (it says nothing about the tier).
-- * season_player_ranks: the rank a player had when they joined a team or posted as a free agent in that
--   season. Tags and warnings use it, so editing your rank mid-season changes nothing. It's refreshed on each
--   join/post while the season is a draft or in signups, and frozen once the season is regular/playoffs.
--
-- Nothing reads any of this yet, and Season 1's one division has no range, so Season 1 is unchanged.

alter table public.divisions
  add column min_rank public.cod_rank,
  add column max_rank public.cod_rank,
  add constraint divisions_rank_range_check
    check (min_rank is null or max_rank is null or min_rank <= max_rank),
  add constraint divisions_rank_not_legacy_check
    check (min_rank is distinct from 'crimson' and max_rank is distinct from 'crimson');

comment on column public.divisions.min_rank is 'Lowest rank this division is for (null = no lower limit).';
comment on column public.divisions.max_rank is 'Highest rank this division is for (null = no upper limit).';

-- True when the rank fits the range. Internal helper, also used by the overlap check.
create function public.rank_in_range(p_rank public.cod_rank, p_min public.cod_rank, p_max public.cod_rank)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select case
           when p_rank is null then false
           when p_min is null and p_max is null then true
           when p_rank = 'crimson' then false
           else (p_min is null or p_rank >= p_min) and (p_max is null or p_rank <= p_max)
         end;
$$;
revoke all on function public.rank_in_range(public.cod_rank, public.cod_rank, public.cod_rank) from public;
grant execute on function public.rank_in_range(public.cod_rank, public.cod_rank, public.cod_rank)
  to anon, authenticated, service_role;

-- The division a rank belongs in for a season, or null when none fits. Public (divisions are public).
create function public.division_for_rank(p_season uuid, p_rank public.cod_rank)
returns uuid
language sql
stable
set search_path = ''
as $$
  select d.id
    from public.divisions d
   where d.season_id = p_season
     and public.rank_in_range(p_rank, d.min_rank, d.max_rank)
   order by (d.min_rank is null and d.max_rank is null), d.tier, d.name
   limit 1;
$$;
revoke all on function public.division_for_rank(uuid, public.cod_rank) from public;
grant execute on function public.division_for_rank(uuid, public.cod_rank) to anon, authenticated, service_role;

-- Two divisions with a range in the same season may not share a rank.
create function public.divisions_rank_overlap()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_other text;
begin
  -- No range, or the old Crimson as a bound (divisions_rank_not_legacy_check refuses that with its own error).
  if (new.min_rank is null and new.max_rank is null)
     or new.min_rank = 'crimson' or new.max_rank = 'crimson' then
    return new;
  end if;
  select d.name into v_other
    from public.divisions d
   where d.season_id = new.season_id
     and d.id <> new.id
     and (d.min_rank is not null or d.max_rank is not null)
     and coalesce(new.min_rank, 'bronze') <= coalesce(d.max_rank, 'top250')
     and coalesce(d.min_rank, 'bronze') <= coalesce(new.max_rank, 'top250')
   limit 1;
  if v_other is not null then
    raise exception 'This rank range overlaps %''s. Each rank can belong to only one division.', v_other
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.divisions_rank_overlap() from public;

create trigger divisions_rank_overlap
  before insert or update of min_rank, max_rank, season_id on public.divisions
  for each row execute function public.divisions_rank_overlap();

-- Per-season rank snapshot.
create table public.season_player_ranks (
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  rank public.cod_rank not null,
  recorded_at timestamptz not null default now(),
  primary key (season_id, user_id)
);
create index season_player_ranks_user_idx on public.season_player_ranks (user_id);

comment on table public.season_player_ranks is
  'The rank a player had when they joined a team or posted as a free agent in a season. Refreshed while the season is draft/signups, frozen after. Written only by triggers.';

alter table public.season_player_ranks enable row level security;
create policy "own rank snapshots and staff read" on public.season_player_ranks
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
revoke all on public.season_player_ranks from anon, authenticated;
grant select on public.season_player_ranks to authenticated;

-- Records (or, before the season plays, refreshes) a player's rank for a season. Internal.
create function public.record_season_rank(p_season uuid, p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rank public.cod_rank;
  v_status public.season_status;
begin
  if p_season is null or p_user is null then
    return;
  end if;
  select cod_rank into v_rank from public.profiles where id = p_user;
  select status into v_status from public.seasons where id = p_season;
  if v_rank is null or v_status is null then
    return;
  end if;
  if v_status in ('draft', 'signups') then
    insert into public.season_player_ranks (season_id, user_id, rank)
    values (p_season, p_user, v_rank)
    on conflict (season_id, user_id) do update
      set rank = excluded.rank, recorded_at = now()
      where public.season_player_ranks.rank is distinct from excluded.rank;
  else
    insert into public.season_player_ranks (season_id, user_id, rank)
    values (p_season, p_user, v_rank)
    on conflict (season_id, user_id) do nothing;
  end if;
end;
$$;
revoke all on function public.record_season_rank(uuid, uuid) from public, anon, authenticated;

create function public.team_members_record_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not new.is_emergency and new.left_at is null then
    perform public.record_season_rank(new.season_id, new.user_id);
  end if;
  return null;
end;
$$;
revoke all on function public.team_members_record_rank() from public;

create trigger team_members_record_rank
  after insert on public.team_members
  for each row execute function public.team_members_record_rank();

create function public.free_agent_posts_record_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_season uuid := new.season_id;
begin
  if not new.active then
    return null;
  end if;
  if v_season is null then
    select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs');
  end if;
  perform public.record_season_rank(v_season, new.user_id);
  return null;
end;
$$;
revoke all on function public.free_agent_posts_record_rank() from public;

create trigger free_agent_posts_record_rank
  after insert or update of active, availability, preferred_role, note on public.free_agent_posts
  for each row execute function public.free_agent_posts_record_rank();
