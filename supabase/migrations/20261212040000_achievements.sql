-- Achievements (docs/achievements-levels-plan.md, step 3). Database only; no page shows them yet.
-- A challenge and an achievement are one row: meet the goal and it unlocks. Like XP, everything is worked
-- out from the record by the hsl-progress job. There are NO triggers on matches, stats or 8s (owner
-- decision, Dec 12, 2026), so a result never depends on any of this.

---------------------------------------------------------------- Achievements
create table public.achievements (
  id uuid primary key default gen_random_uuid(),
  name text not null constraint achievements_name_check check (char_length(btrim(name)) between 2 and 40),
  -- The challenge, in words: "30 kills in one Hardpoint map".
  description text not null constraint achievements_description_check check (char_length(btrim(description)) between 2 and 200),
  metric text not null constraint achievements_metric_check check (metric in (
    'maps_played', 'map_wins', 'match_wins', 'kills', 'mvps', 'sweeps', 'seasons_played', 'championships',
    'kills_in_map', 'kd_in_map', 'match_win_streak',
    'eights_games', 'eights_wins', 'eights_win_streak', 'eights_peak_elo',
    'matches_cast', 'stat_sheets', 'manual')),
  target numeric(10, 2) not null default 1 constraint achievements_target_check check (target > 0),
  mode_id uuid references public.game_modes (id),
  season_id uuid references public.seasons (id),
  rarity text not null default 'common' constraint achievements_rarity_check check (rarity in ('common', 'rare', 'epic', 'legendary')),
  -- Key of a built-in icon for the drawn medal; image_url (our bucket only) replaces the whole medal.
  icon text not null default 'medal' constraint achievements_icon_check check (icon ~ '^[a-z0-9-]{2,30}$'),
  image_url text constraint achievements_image_url_check check (image_url ~ '^https://[^/]+/storage/v1/object/public/achievements/'),
  sort_order integer not null default 1000,
  active boolean not null default true,
  -- Set by the first full pass after it is created or its goal changes. Until then unlocks count as
  -- already seen, so nobody gets a message for something they did long ago.
  backfilled_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint achievements_mode_filter_check check (
    mode_id is null or metric in ('maps_played', 'map_wins', 'kills', 'kills_in_map', 'kd_in_map')),
  constraint achievements_season_filter_check check (
    season_id is null or metric not in ('seasons_played', 'eights_games', 'eights_wins', 'eights_win_streak', 'eights_peak_elo', 'manual')),
  constraint achievements_manual_target_check check (metric <> 'manual' or target = 1)
);
create unique index achievements_name_key on public.achievements (lower(btrim(name)));
create index achievements_mode_id_idx on public.achievements (mode_id);
create index achievements_season_id_idx on public.achievements (season_id);
create index achievements_created_by_idx on public.achievements (created_by);

create table public.player_achievements (
  user_id uuid not null references public.profiles (id) on delete cascade,
  achievement_id uuid not null references public.achievements (id) on delete cascade,
  progress numeric(12, 2) not null default 0,
  unlocked_at timestamptz,
  pinned_position smallint constraint player_achievements_pin_check check (pinned_position between 1 and 5),
  seen_at timestamptz,
  -- By-hand achievements: who gave it (or took it back) and why. Not readable by the public.
  granted_by uuid references public.profiles (id) on delete set null,
  grant_reason text constraint player_achievements_reason_check check (char_length(grant_reason) <= 300),
  primary key (user_id, achievement_id),
  constraint player_achievements_pin_unlocked check (pinned_position is null or unlocked_at is not null)
);
create unique index player_achievements_pin_key on public.player_achievements (user_id, pinned_position) where pinned_position is not null;
create index player_achievements_achievement_id_idx on public.player_achievements (achievement_id);
create index player_achievements_granted_by_idx on public.player_achievements (granted_by);
comment on table public.player_achievements is 'Derived by achievements_refresh() (except metric manual). Not audited; by-hand grants write their own audit rows.';

---------------------------------------------------------------- Editing rules
-- Stamps created_by / created_at, and locks the goal once anyone holds the achievement.
create function public.achievements_guard()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from public.player_achievements pa where pa.achievement_id = old.id and pa.unlocked_at is not null) then
      raise exception 'Players already have "%", so it can''t be deleted. Retire it instead: they keep it and nobody new can unlock it.', old.name
        using errcode = 'P0001';
    end if;
    return old;
  end if;
  new.name := btrim(new.name);
  new.description := btrim(new.description);
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.created_by := (select auth.uid());
    new.created_at := now();
    new.backfilled_at := null;
    return new;
  end if;
  -- Only removing the creator's account may change created_by (to null).
  new.created_by := case when new.created_by is null then null else old.created_by end;
  new.created_at := old.created_at;
  if not public.is_internal() then
    new.backfilled_at := old.backfilled_at;
  end if;
  if (new.metric, new.target, new.mode_id, new.season_id) is distinct from (old.metric, old.target, old.mode_id, old.season_id) then
    if exists (select 1 from public.player_achievements pa where pa.achievement_id = old.id and pa.unlocked_at is not null) then
      raise exception 'Players already have "%", so its goal can''t change. Retire it and make a new one instead.', old.name
        using errcode = 'P0001';
    end if;
    new.backfilled_at := null;
  end if;
  return new;
end;
$$;
revoke execute on function public.achievements_guard() from public, anon, authenticated;
create trigger achievements_guard before insert or update or delete on public.achievements
  for each row execute function public.achievements_guard();

---------------------------------------------------------------- RLS
alter table public.achievements enable row level security;
revoke all on public.achievements from anon, authenticated;
grant select on public.achievements to anon, authenticated;
grant insert, update, delete on public.achievements to authenticated;
create policy "achievements: anyone reads" on public.achievements for select to anon, authenticated using (true);
create policy "achievements: admins add" on public.achievements for insert to authenticated with check ((select public.is_admin()));
create policy "achievements: admins edit" on public.achievements for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "achievements: admins delete" on public.achievements for delete to authenticated using ((select public.is_admin()));

alter table public.player_achievements enable row level security;
revoke all on public.player_achievements from anon, authenticated;
grant select (user_id, achievement_id, progress, unlocked_at, pinned_position, seen_at) on public.player_achievements to anon, authenticated;
create policy "player_achievements: anyone reads" on public.player_achievements for select to anon, authenticated using (true);

---------------------------------------------------------------- Storage: achievements/{achievement_id}/art-<ts>.webp
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('achievements', 'achievements', true, 1024 * 1024, array['image/webp', 'image/png'])
on conflict (id) do nothing;
create policy "achievements: admin uploads" on storage.objects for insert to authenticated
  with check (bucket_id = 'achievements' and (select public.is_admin()) and public.try_uuid((storage.foldername(name))[1]) is not null);
create policy "achievements: admin replaces" on storage.objects for update to authenticated
  using (bucket_id = 'achievements' and (select public.is_admin()));
create policy "achievements: admin removes" on storage.objects for delete to authenticated
  using (bucket_id = 'achievements' and (select public.is_admin()));

---------------------------------------------------------------- Counting
-- Every player's value for every active achievement the record can decide (not 'manual'), from the same
-- sources and rules as player_xp_lines(). Null = everyone. Players with nothing to count have no row.
create function public.achievement_values(p_user_ids uuid[] default null)
returns table (user_id uuid, achievement_id uuid, value numeric)
language sql stable security definer set search_path = '' as $$
  with act as materialized (
    select a.id, a.metric, a.mode_id, a.season_id from public.achievements a where a.active and a.metric <> 'manual'
  ),
  lines as materialized (
    select s.user_id, s.match_id, s.season_id, s.scheduled_at, mm.mode_id, s.map_won, s.match_won, s.kills, s.deaths
      from public.stat_lines() s
      join public.match_maps mm on mm.match_id = s.match_id and mm.map_number = s.map_number
     where s.user_id is not null and (p_user_ids is null or s.user_id = any (p_user_ids))
  ),
  played as materialized (
    select l.user_id, l.match_id, l.season_id, l.scheduled_at, coalesce(bool_or(l.match_won), false) as won,
           -- A sweep: they won and the other team took no map.
           coalesce(bool_or(l.match_won), false)
             and min(case when m.winner_team_id = m.home_team_id then m.away_series else m.home_series end) = 0 as sweep
      from lines l join public.matches m on m.id = l.match_id
     group by l.user_id, l.match_id, l.season_id, l.scheduled_at
  ),
  eights as materialized (
    select ep.user_id, em.id, coalesce(em.rated_at, em.resolved_at, em.created_at) as at,
           ep.team = em.winner as won, ep.rating_before + ep.rating_change as rating_after
      from public.eights_players ep
      join public.eights_matches em on em.id = ep.match_id and em.status = 'confirmed'
     where ep.team is not null and (p_user_ids is null or ep.user_id = any (p_user_ids))
  ),
  -- Streaks: within a player's matches in order, wins in a row share (row number - win number).
  league_runs as (
    select r.id, r.user_id, count(*) as n
      from (
        select a.id, p.user_id, p.won,
               row_number() over (partition by a.id, p.user_id order by p.scheduled_at, p.match_id)
                 - row_number() over (partition by a.id, p.user_id, p.won order by p.scheduled_at, p.match_id) as run
          from act a join played p on a.season_id is null or p.season_id = a.season_id
         where a.metric = 'match_win_streak'
      ) r
     where r.won group by r.id, r.user_id, r.run
  ),
  eights_runs as (
    select r.user_id, count(*) as n
      from (
        select e.user_id, e.won,
               row_number() over (partition by e.user_id order by e.at, e.id)
                 - row_number() over (partition by e.user_id, e.won order by e.at, e.id) as run
          from eights e
      ) r
     where r.won group by r.user_id, r.run
  ),
  found as (
    select l.user_id, a.id, case a.metric
             when 'maps_played' then count(*)
             when 'map_wins' then count(*) filter (where l.map_won)
             when 'kills' then sum(l.kills)
             when 'kills_in_map' then max(l.kills)
             -- Cut, never rounded up: 1.999 isn't 2.0. At least 10 kills.
             else trunc(max(l.kills::numeric / greatest(l.deaths, 1)) filter (where l.kills >= 10), 2)
           end as value
      from act a
      join lines l on (a.mode_id is null or l.mode_id = a.mode_id) and (a.season_id is null or l.season_id = a.season_id)
     where a.metric in ('maps_played', 'map_wins', 'kills', 'kills_in_map', 'kd_in_map')
     group by l.user_id, a.id, a.metric
    union all
    select p.user_id, a.id, case a.metric
             when 'match_wins' then count(*) filter (where p.won)
             when 'sweeps' then count(*) filter (where p.sweep)
             else count(distinct p.season_id)
           end
      from act a join played p on a.season_id is null or p.season_id = a.season_id
     where a.metric in ('match_wins', 'sweeps', 'seasons_played')
     group by p.user_id, a.id, a.metric
    union all
    select v.user_id, a.id, count(*)
      from act a
      cross join public.match_mvps() v
      join public.matches m on m.id = v.match_id and (a.season_id is null or m.season_id = a.season_id)
     where a.metric = 'mvps' and v.user_id is not null
     group by v.user_id, a.id
    union all
    select r.user_id, r.id, max(r.n) from league_runs r group by r.user_id, r.id
    union all
    select tm.user_id, a.id, count(distinct s.id)
      from act a
      join public.seasons s on a.season_id is null or s.id = a.season_id
      join public.team_members tm
        on tm.team_id = s.champion_team_id and tm.season_id = s.id and not tm.is_emergency
       and (tm.left_at is null or tm.left_at >= s.ended_at)
     where a.metric = 'championships'
     group by tm.user_id, a.id
    union all
    select e.user_id, a.id, case a.metric
             when 'eights_games' then count(*)
             when 'eights_wins' then count(*) filter (where e.won)
             else max(e.rating_after)
           end
      from act a cross join eights e
     where a.metric in ('eights_games', 'eights_wins', 'eights_peak_elo')
     group by e.user_id, a.id, a.metric
    union all
    select r.user_id, a.id, max(r.n) from act a cross join eights_runs r where a.metric = 'eights_win_streak' group by r.user_id, a.id
    union all
    select w.user_id, a.id, count(*)
      from act a
      join (
        select 'matches_cast' as metric, m.broadcast_by as user_id, m.season_id
          from public.matches m
         where m.status = 'confirmed' and m.stage <> 'preseason' and m.counted and m.broadcast_started_at is not null
        union all
        select 'stat_sheets', cs.entered_by, m.season_id
          from public.caster_stat_sheets cs
          join public.matches m on m.id = cs.match_id and m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
      ) w on w.metric = a.metric and (a.season_id is null or w.season_id = a.season_id)
     where w.user_id is not null
     group by w.user_id, a.id
  )
  select f.user_id, f.id, f.value::numeric
    from found f join public.profiles p on p.id = f.user_id
   where f.value > 0 and (p_user_ids is null or f.user_id = any (p_user_ids));
$$;

-- Saves progress and unlocks, and locks again what a corrected record no longer supports. Retired and
-- by-hand achievements are never touched. Called by progress_refresh(), which holds the lock.
create function public.achievements_refresh(p_user_ids uuid[] default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
  v_internal text := coalesce(current_setting('hal.internal', true), '');
begin
  with vals as materialized (select * from public.achievement_values(p_user_ids)),
  fresh as (
    select v.user_id, v.achievement_id, v.value from vals v
    union all
    -- Had something before, has nothing now.
    select pa.user_id, pa.achievement_id, 0
      from public.player_achievements pa
      join public.achievements a on a.id = pa.achievement_id and a.active and a.metric <> 'manual'
     where (p_user_ids is null or pa.user_id = any (p_user_ids))
       and not exists (select 1 from vals v where v.user_id = pa.user_id and v.achievement_id = pa.achievement_id)
  )
  insert into public.player_achievements as pa (user_id, achievement_id, progress, unlocked_at, seen_at)
  select f.user_id, f.achievement_id, f.value,
         case when f.value >= a.target then now() end,
         case when f.value >= a.target and a.backfilled_at is null then now() end
    from fresh f join public.achievements a on a.id = f.achievement_id
  on conflict (user_id, achievement_id) do update
     set progress = excluded.progress,
         unlocked_at = case when excluded.unlocked_at is not null then coalesce(pa.unlocked_at, excluded.unlocked_at) end,
         -- Kept when it locks again, so earning it back isn't news.
         seen_at = coalesce(pa.seen_at, excluded.seen_at),
         pinned_position = case when excluded.unlocked_at is not null then pa.pinned_position end
   where pa.progress is distinct from excluded.progress
      or (pa.unlocked_at is null) <> (excluded.unlocked_at is null);

  if p_user_ids is null and exists (select 1 from public.achievements where backfilled_at is null and active and metric <> 'manual') then
    perform set_config('hal.no_audit', 'on', true), set_config('hal.internal', 'on', true);
    update public.achievements set backfilled_at = now() where backfilled_at is null and active and metric <> 'manual';
    perform set_config('hal.no_audit', v_prev, true), set_config('hal.internal', v_internal, true);
  end if;
end;
$$;

-- As in xp_levels, plus XP for unlocked achievements.
create or replace function public.player_xp_lines(p_user_ids uuid[] default null)
returns table (user_id uuid, key text, count integer, points integer)
language sql stable security definer set search_path = '' as $$
  with lines as materialized (
    select s.user_id, s.match_id, s.map_won, s.match_won
      from public.stat_lines() s
     where s.user_id is not null and (p_user_ids is null or s.user_id = any (p_user_ids))
  ),
  eights as (
    -- Only the first 10 confirmed games of each Eastern day give XP.
    select e.user_id, e.won
      from (
        select ep.user_id, ep.team = em.winner as won,
               row_number() over (
                 partition by ep.user_id, (t.at at time zone 'America/New_York')::date
                 order by t.at, em.id) as n
          from public.eights_players ep
          join public.eights_matches em on em.id = ep.match_id and em.status = 'confirmed'
          cross join lateral (select coalesce(em.rated_at, em.resolved_at, em.created_at) as at) t
         where ep.team is not null and (p_user_ids is null or ep.user_id = any (p_user_ids))
      ) e
     where e.n <= 10
  ),
  counted as (
    select m.id, m.broadcast_by, m.broadcast_started_at
      from public.matches m
     where m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
  ),
  tally as (
    -- Setup done at any rank (not is_profile_complete(), which a later rank rule can switch off again).
    select p.id as user_id, 'profile_complete' as key, 1 as n
      from public.profiles p
     where p.is_player and p.activision_id is not null and p.platform is not null and p.cod_rank is not null
    union all
    select l.user_id, 'league_map', count(*) from lines l group by 1
    union all
    select l.user_id, 'league_map_win', count(*) from lines l where l.map_won group by 1
    union all
    select l.user_id, 'league_match_win', count(distinct l.match_id) from lines l where l.match_won group by 1
    union all
    select v.user_id, 'league_mvp', count(*) from public.match_mvps() v where v.user_id is not null group by 1
    union all
    select tm.user_id, 'championship', count(distinct s.id)
      from public.seasons s
      join public.team_members tm
        on tm.team_id = s.champion_team_id and tm.season_id = s.id and not tm.is_emergency
       and (tm.left_at is null or tm.left_at >= s.ended_at)
     group by 1
    union all
    select e.user_id, 'eights_game', count(*) from eights e group by 1
    union all
    select e.user_id, 'eights_win', count(*) from eights e where e.won group by 1
    union all
    select c.broadcast_by, 'cast_match', count(*)
      from counted c where c.broadcast_by is not null and c.broadcast_started_at is not null group by 1
    union all
    select cs.entered_by, 'stat_sheet', count(*)
      from public.caster_stat_sheets cs join counted c on c.id = cs.match_id
     where cs.entered_by is not null group by 1
    union all
    -- Retired achievements still pay whoever holds them. progress_refresh() updates these first.
    select pa.user_id, 'achievement_' || ac.rarity, count(*)
      from public.player_achievements pa join public.achievements ac on ac.id = pa.achievement_id
     where pa.unlocked_at is not null group by 1, 2
  )
  select t.user_id, t.key, t.n::integer, (t.n * r.points)::integer
    from tally t
    join public.xp_rules r on r.key = t.key
    join public.profiles p on p.id = t.user_id
   where p_user_ids is null or t.user_id = any (p_user_ids);
$$;

create or replace function public.progress_refresh(p_user_ids uuid[] default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_changed integer;
begin
  perform pg_advisory_xact_lock(hashtext('hsl_progress'));
  perform public.achievements_refresh(p_user_ids);  -- first: unlocks give XP
  with fresh as (
    select p.id as user_id, coalesce(sum(x.points), 0)::integer as xp,
           coalesce(jsonb_object_agg(x.key, jsonb_build_object('count', x.count, 'points', x.points))
                    filter (where x.key is not null), '{}'::jsonb) as sources
      from public.profiles p
      left join public.player_xp_lines(p_user_ids) x on x.user_id = p.id
     where p_user_ids is null or p.id = any (p_user_ids)
     group by p.id
  )
  insert into public.player_progress as pp (user_id, xp, level, sources)
  select f.user_id, f.xp, public.level_for_xp(f.xp), f.sources from fresh f
  on conflict (user_id) do update
     set xp = excluded.xp, level = excluded.level, sources = excluded.sources, updated_at = now()
   where (pp.xp, pp.level, pp.sources) is distinct from (excluded.xp, excluded.level, excluded.sources);
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$$;

---------------------------------------------------------------- What the site reads and writes
-- Every achievement with this player's progress. Retired ones only if they hold them.
create function public.achievements_for(p_user_id uuid)
returns table (id uuid, name text, description text, metric text, target numeric, mode_id uuid, season_id uuid, rarity text,
               icon text, image_url text, active boolean, sort_order integer, xp integer, progress numeric,
               unlocked_at timestamptz, pinned_position smallint, seen_at timestamptz, holders integer)
language sql stable security definer set search_path = '' as $$
  select a.id, a.name, a.description, a.metric, a.target, a.mode_id, a.season_id, a.rarity, a.icon, a.image_url,
         a.active, a.sort_order, r.points, coalesce(pa.progress, 0), pa.unlocked_at, pa.pinned_position, pa.seen_at,
         (select count(*)::integer from public.player_achievements h where h.achievement_id = a.id and h.unlocked_at is not null)
    from public.achievements a
    join public.xp_rules r on r.key = 'achievement_' || a.rarity
    left join public.player_achievements pa on pa.achievement_id = a.id and pa.user_id = p_user_id
   where (a.active or pa.unlocked_at is not null) and exists (select 1 from public.profiles p where p.id = p_user_id)
   order by a.sort_order, a.name;
$$;

-- The signed-in player's showcase: up to 5 unlocked achievements, in this order. An empty list clears it.
create function public.set_pinned_achievements(p_ids uuid[])
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_ids uuid[] := coalesce(p_ids, '{}');
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  if cardinality(v_ids) > 5 then
    raise exception 'You can pin up to 5 achievements' using errcode = 'P0001';
  end if;
  if (select count(distinct x) from unnest(v_ids) x) <> cardinality(v_ids) then
    raise exception 'The same achievement is in the list twice' using errcode = 'P0001';
  end if;
  -- Two saves at once (or a save during the scheduled pass) wait for each other.
  perform 1 from public.player_achievements pa where pa.user_id = v_uid order by pa.achievement_id for update;
  if (select count(*) from public.player_achievements pa
       where pa.user_id = v_uid and pa.achievement_id = any (v_ids) and pa.unlocked_at is not null) <> cardinality(v_ids) then
    raise exception 'You can only pin achievements you''ve unlocked' using errcode = 'P0001';
  end if;
  update public.player_achievements set pinned_position = null where user_id = v_uid and pinned_position is not null;
  update public.player_achievements pa set pinned_position = x.n
    from unnest(v_ids) with ordinality x(id, n)
   where pa.user_id = v_uid and pa.achievement_id = x.id;
end;
$$;

create function public.mark_achievements_seen()
returns void language sql security definer set search_path = '' as $$
  update public.player_achievements set seen_at = now()
   where user_id = (select auth.uid()) and unlocked_at is not null and seen_at is null;
$$;

---------------------------------------------------------------- By-hand achievements
-- Shared checks for giving and taking back. The reason stays on the player_achievements row, which the
-- public can't read; the public audit line says who, what and to whom.
create function public.achievement_by_hand(p_user_id uuid, p_achievement_id uuid, p_reason text, p_give boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  a public.achievements;
  v_has boolean;
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;
  if p_user_id = v_uid and not public.is_owner() then
    raise exception 'Recused: ask another Staff member to change your own achievements' using errcode = '42501';
  end if;
  if v_reason is null or char_length(v_reason) > 300 then
    raise exception 'Give a reason (up to 300 characters)' using errcode = 'P0001';
  end if;
  select * into a from public.achievements where id = p_achievement_id;
  if a.id is null or not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Player or achievement not found' using errcode = 'P0002';
  end if;
  if a.metric <> 'manual' then
    raise exception '"%" unlocks by itself from results, so it can''t be given or taken back by hand', a.name using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtext('hsl_progress'));
  v_has := exists (select 1 from public.player_achievements where user_id = p_user_id and achievement_id = a.id and unlocked_at is not null);
  if p_give and not a.active then
    raise exception '"%" is retired', a.name using errcode = 'P0001';
  elsif p_give and v_has then
    raise exception 'They already have "%"', a.name using errcode = 'P0001';
  elsif not p_give and not v_has then
    raise exception 'They don''t have "%"', a.name using errcode = 'P0001';
  end if;

  if p_give then
    insert into public.player_achievements (user_id, achievement_id, progress, unlocked_at, granted_by, grant_reason)
    values (p_user_id, a.id, 1, now(), v_uid, v_reason)
    on conflict (user_id, achievement_id) do update
       set progress = 1, unlocked_at = now(), granted_by = v_uid, grant_reason = v_reason;
  else
    update public.player_achievements
       set progress = 0, unlocked_at = null, pinned_position = null, granted_by = v_uid, grant_reason = v_reason
     where user_id = p_user_id and achievement_id = a.id;
  end if;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (v_uid, case when public.is_owner() then 'owner' else 'admin' end,
          case when p_give then 'achievement_given' else 'achievement_taken_back' end,
          'player_achievements', a.id::text, null, jsonb_build_object('user_id', p_user_id, 'name', a.name));
  perform public.progress_refresh(array[p_user_id]);
end;
$$;

create function public.admin_grant_achievement(p_user_id uuid, p_achievement_id uuid, p_reason text)
returns void language sql security definer set search_path = '' as $$
  select public.achievement_by_hand(p_user_id, p_achievement_id, p_reason, true);
$$;

create function public.admin_revoke_achievement(p_user_id uuid, p_achievement_id uuid, p_reason text)
returns void language sql security definer set search_path = '' as $$
  select public.achievement_by_hand(p_user_id, p_achievement_id, p_reason, false);
$$;

---------------------------------------------------------------- Readable audit lines
do $$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_row_label(text, text, jsonb)'::regprocedure);
  v_new := replace(v, E'    when ''xp_rules'' then',
    E'    when ''achievements'' then\n      v_label := ''achievement '' || coalesce((select a.name from public.achievements a where a.id = v_id), p_data ->> ''name'', left(coalesce(p_row_id, ''''), 8));\n    when ''xp_rules'' then');
  if v_new = v then raise exception 'audit_row_label: patch point not found'; end if;
  execute v_new;

  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action in (''achievement_given'', ''achievement_taken_back'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''staff'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''achievement_given'' then '' gave the achievement "'' else '' took back the achievement "'' end\n'
    '      || coalesce(p_new ->> ''name'', ''?'') || case p_action when ''achievement_given'' then ''" to '' else ''" from '' end\n'
    '      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> ''user_id''), ''a player'')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$$;

---------------------------------------------------------------- Grants
do $grants$
declare f text;
begin
  foreach f in array array['public.achievement_values(uuid[])', 'public.achievements_refresh(uuid[])',
                           'public.achievement_by_hand(uuid, uuid, text, boolean)', 'public.achievements_for(uuid)',
                           'public.set_pinned_achievements(uuid[])', 'public.mark_achievements_seen()',
                           'public.admin_grant_achievement(uuid, uuid, text)', 'public.admin_revoke_achievement(uuid, uuid, text)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end
$grants$;
grant execute on function public.achievements_for(uuid) to anon, authenticated;
grant execute on function public.set_pinned_achievements(uuid[]), public.mark_achievements_seen(),
  public.admin_grant_achievement(uuid, uuid, text), public.admin_revoke_achievement(uuid, uuid, text) to authenticated;

---------------------------------------------------------------- The 24 starters, then everyone's history
-- Modes are looked up by their place in the series; a starter whose mode doesn't exist is skipped.
insert into public.achievements (name, description, metric, target, mode_id, rarity, icon, sort_order)
select s.name, s.description, s.metric, s.target, g.id, s.rarity, s.icon, 10 * s.n
  from (values
    (1, 'First Blood', 'Play your first league map', 'maps_played', 1, null::int, 'common', 'droplet'),
    (2, 'On the Board', 'Win your first league match', 'match_wins', 1, null, 'common', 'flag'),
    (3, 'Regular', 'Play 25 league maps', 'maps_played', 25, null, 'common', 'calendar'),
    (4, 'Veteran', 'Play 100 league maps', 'maps_played', 100, null, 'epic', 'shield'),
    (5, 'Closer', 'Win 10 league matches', 'match_wins', 10, null, 'rare', 'check'),
    (6, 'Dynasty', 'Win 50 league matches', 'match_wins', 50, null, 'legendary', 'castle'),
    (7, 'Clean Sweep', 'Win a match without losing a map', 'sweeps', 1, null, 'common', 'broom'),
    (8, 'Broom Closet', 'Win 10 matches without losing a map', 'sweeps', 10, null, 'rare', 'broom'),
    (9, 'Heating Up', 'Win 3 league matches in a row', 'match_win_streak', 3, null, 'rare', 'flame'),
    (10, 'Untouchable', 'Win 8 league matches in a row', 'match_win_streak', 8, null, 'legendary', 'flame'),
    (11, 'Hill Holder', '30 kills in one Hardpoint map', 'kills_in_map', 30, 1, 'rare', 'mountain'),
    (12, 'Hill King', '40 kills in one Hardpoint map', 'kills_in_map', 40, 1, 'epic', 'mountain'),
    (13, 'Grand Theft', '50 kills in one Hijack map', 'kills_in_map', 50, 2, 'epic', 'key'),
    (14, 'Silent Round', '10 kills in one S&D map', 'kills_in_map', 10, 3, 'rare', 'bomb'),
    (15, 'One-Man Army', '15 kills in one S&D map', 'kills_in_map', 15, 3, 'epic', 'bomb'),
    (16, 'Double Trouble', '2.0 K/D or better in one map (10+ kills)', 'kd_in_map', 2, null, 'rare', 'swords'),
    (17, 'Centurion', '100 league kills', 'kills', 100, null, 'common', 'crosshair'),
    (18, 'Four Digits', '1,000 league kills', 'kills', 1000, null, 'epic', 'skull'),
    (19, 'Star of the Show', 'Be the match MVP 5 times', 'mvps', 5, null, 'rare', 'star'),
    (20, 'Champion', 'Win an HSL season', 'championships', 1, null, 'legendary', 'crown'),
    (21, 'Pick-up Player', 'Play 10 8s games', 'eights_games', 10, null, 'common', 'users'),
    (22, 'Eights Addict', 'Win 50 8s games', 'eights_wins', 50, null, 'epic', 'repeat'),
    (23, 'Crimson Club', 'Reach 1,200 Elo in 8s', 'eights_peak_elo', 1200, null, 'epic', 'gem'),
    (24, 'Voice of the League', 'Cast 10 league matches', 'matches_cast', 10, null, 'rare', 'mic')
  ) s(n, name, description, metric, target, slot, rarity, icon)
  left join public.game_modes g on g.series_slot = s.slot
 where s.slot is null or g.id is not null;

-- After the seed, so the starters don't fill the audit log.
create trigger audit_staff_change after insert or update or delete on public.achievements
  for each row execute function public.audit_staff_change();

select public.progress_refresh();
