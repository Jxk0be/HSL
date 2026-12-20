-- Playoffs and champions per division (docs/after-season1-playoffs.md section 2). A season whose teams are
-- in 2+ divisions gets one bracket, one pick'em and one champion per division, all on the season's playoff
-- night. With one division everything works as before: Season 1's bracket, matches and champion don't change.
-- A division with 4 to 7 teams plays the same bracket, and the top seeds without an opponent get a bye.

-- ---- 1. Tables ------------------------------------------------------------------------------
alter table public.pickem_brackets drop constraint pickem_brackets_season_id_fkey;
alter table public.pickem_brackets drop constraint pickem_brackets_pkey;
alter table public.playoff_brackets drop constraint playoff_brackets_pkey;

alter table public.playoff_brackets add column id uuid not null default gen_random_uuid();
alter table public.playoff_brackets add primary key (id);
create unique index playoff_brackets_one_per_division on public.playoff_brackets (season_id, division_id) nulls not distinct;
create index playoff_brackets_division_idx on public.playoff_brackets (division_id);
alter table public.playoff_brackets drop constraint playoff_brackets_seeds_check;
alter table public.playoff_brackets add constraint playoff_brackets_seeds_check check (cardinality(seeds) between 4 and 8);

alter table public.pickem_brackets add column bracket_id uuid;
update public.pickem_brackets p set bracket_id = b.id from public.playoff_brackets b where b.season_id = p.season_id;
alter table public.pickem_brackets alter column bracket_id set not null;
alter table public.pickem_brackets add primary key (bracket_id, user_id);
alter table public.pickem_brackets add constraint pickem_brackets_bracket_id_fkey
  foreign key (bracket_id) references public.playoff_brackets (id) on delete cascade;
create index pickem_brackets_season_idx on public.pickem_brackets (season_id);

-- Each slot once per division.
drop index public.matches_bracket_slot_once;
create unique index matches_bracket_slot_once on public.matches (season_id, division_id, bracket_slot) nulls not distinct
  where bracket_slot is not null and status <> 'cancelled';

-- No foreign key on purpose: a second key between teams and divisions would break their embeds.
alter table public.divisions add column champion_team_id uuid;
comment on column public.divisions.champion_team_id is 'Set by admin_end_season. seasons.champion_team_id is the top division''s.';

-- Every ended season's champions: one per division.
create view public.season_champions_v with (security_invoker = true) as
  select d.season_id, d.id as division_id, d.champion_team_id as team_id
    from public.divisions d join public.seasons s on s.id = d.season_id
   where d.champion_team_id is not null and s.status = 'complete'
  union all
  select s.id, null, s.champion_team_id
    from public.seasons s
   where s.champion_team_id is not null
     and not exists (select 1 from public.divisions d where d.season_id = s.id and d.champion_team_id is not null);
revoke all on public.season_champions_v from anon, authenticated;
grant select on public.season_champions_v to anon, authenticated;

-- ---- 2. Which brackets a season has ------------------------------------------------------------
-- One row per bracket the season plays: each division with approved teams, or the whole league
-- (division_id null) while fewer than two divisions have any. `teams` = who could be seeded.
create function public.playoff_groups(p_season_id uuid)
returns table (division_id uuid, division_name text, tier smallint, teams integer)
language sql stable security definer set search_path = '' as $$
  with t as (
    select x.division_id, count(*) filter (where x.banned_at is null)::int as n
      from public.teams x where x.season_id = p_season_id and x.status = 'approved' group by x.division_id
  ),
  multi as (select count(*) >= 2 as yes from t where t.division_id is not null)
  select d.id, d.name, d.tier, t.n
    from t join public.divisions d on d.id = t.division_id
   where (select yes from multi)
  union all
  select null::uuid, null::text, null::smallint, (select coalesce(sum(t.n), 0)::int from t)
   where not (select yes from multi)
   order by 3, 2;
$$;

-- The bracket for a division; without one, the only (or top) bracket.
create function public.playoff_bracket_id(p_season_id uuid, p_division_id uuid default null)
returns uuid
language sql stable security definer set search_path = '' as $$
  select b.id from public.playoff_brackets b left join public.divisions d on d.id = b.division_id
   where b.season_id = p_season_id and (p_division_id is null or b.division_id = p_division_id)
   order by d.tier nulls last, d.name limit 1;
$$;

drop function public.regular_matches_left(uuid);
create function public.regular_matches_left(p_season_id uuid, p_division_id uuid default null)
returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.matches m
   where m.season_id = p_season_id and m.stage = 'regular' and m.status not in ('confirmed', 'forfeit', 'cancelled')
     and (p_division_id is null
          or exists (select 1 from public.teams t where t.id in (m.home_team_id, m.away_team_id) and t.division_id = p_division_id));
$$;

-- ---- 3. The bracket ------------------------------------------------------------------------------
drop function public.playoff_source_team(uuid, uuid[], text);
CREATE OR REPLACE FUNCTION public.playoff_source_team(p_season_id uuid, p_division_id uuid, p_seeds uuid[], p_src text)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  x public.matches;
  f record;
begin
  if p_src like 'seed:%' then
    return p_seeds[split_part(p_src, ':', 2)::int];
  end if;
  -- A quarterfinal whose lower seed doesn't exist is a bye.
  select * into f from public.playoff_slots() where slot = split_part(p_src, ':', 2);
  if f.away_src like 'seed:%' and split_part(f.away_src, ':', 2)::int > cardinality(p_seeds) then
    return case when split_part(p_src, ':', 1) = 'W' then p_seeds[split_part(f.home_src, ':', 2)::int] end;
  end if;
  select * into x from public.matches
   where season_id = p_season_id and division_id is not distinct from p_division_id and bracket_slot = split_part(p_src, ':', 2) and status in ('confirmed', 'forfeit');
  if not found or x.winner_team_id is null then
    return null;
  end if;
  if split_part(p_src, ':', 1) = 'W' then
    return x.winner_team_id;
  end if;
  return case when x.winner_team_id = x.home_team_id then x.away_team_id else x.home_team_id end;
end;
$function$;

CREATE FUNCTION public.playoff_advance_bracket(p_bracket_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  b public.playoff_brackets;
  v_season uuid;
  s record;
  x public.matches;
  v_home uuid;
  v_away uuid;
  t uuid;
  v_start timestamptz;
  v_limit timestamptz;
  v_at timestamptz;
  v_week integer;
  v_starts date;
  v_tz text;
  v_n integer := 0;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  select * into b from public.playoff_brackets where id = p_bracket_id for update;
  if not found then
    return 0;
  end if;
  v_season := b.season_id;
  select starts_on, coalesce(timezone, 'America/New_York') into v_starts, v_tz from public.seasons where id = v_season;
  v_start := coalesce(public.try_timestamptz(b.deadlines ->> 'start'), now());
  v_limit := public.playoff_time_limit(v_start, public.try_timestamptz(b.deadlines ->> 'start_by'), v_tz);
  v_week := greatest(1, ((date_trunc('week', v_start at time zone v_tz))::date - date_trunc('week', v_starts::timestamp)::date) / 7 + 1);
  perform set_config('hal.playoff_advancing', 'on', true);
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);

  for s in select * from public.playoff_slots() order by sort loop
    v_home := public.playoff_source_team(v_season, b.division_id, b.seeds, s.home_src);
    v_away := public.playoff_source_team(v_season, b.division_id, b.seeds, s.away_src);
    -- The better seed is home (picks first).
    if v_home is not null and v_away is not null
       and array_position(b.seeds, v_away) < array_position(b.seeds, v_home) then
      t := v_home; v_home := v_away; v_away := t;
    end if;

    select * into x from public.matches where season_id = v_season and division_id is not distinct from b.division_id and bracket_slot = s.slot and status <> 'cancelled';
    if x.id is null then
      if v_home is not null and v_away is not null then
        -- Round 1 at the night's start time, later rounds then or straight after the round before.
        -- The two teams in round 1 or 2 can agree on another time up to play_by, while there's
        -- still time to (an hour's notice).
        v_at := case when s.round = 1 then v_start else greatest(v_start, now()) end;
        insert into public.matches (season_id, division_id, week, stage, playoff_round, bracket_slot, best_of,
                                    home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
        values (v_season, b.division_id, v_week, 'playoff', s.round, s.slot, s.best_of,
                v_home, v_away, v_at, v_at, false, case when s.round <= 2 and v_limit > now() + interval '1 hour' then v_limit end)
        returning * into x;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'insert', 'matches', x.id::text, null,
                jsonb_build_object('stage', 'playoff', 'bracket_slot', s.slot, 'home_team_id', v_home, 'away_team_id', v_away,
                                   'best_of', s.best_of, 'scheduled_at', v_at, 'reason', s.name || ': both teams are known'));
        v_n := v_n + 1;
      end if;
    elsif x.status in ('scheduled', 'checkin_open') and not exists (select 1 from public.report_submissions where match_id = x.id) then
      if v_home is null or v_away is null then
        perform public.desk_close_pending(x.id);
        update public.matches set status = 'cancelled' where id = x.id;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'update', 'matches', x.id::text, jsonb_build_object('status', x.status),
                jsonb_build_object('status', 'cancelled', 'reason', s.name || ': an earlier result changed, so this match isn''t set any more'));
      elsif x.home_team_id <> v_home or x.away_team_id <> v_away then
        -- A time the old pair proposed or agreed on doesn't bind the new one.
        perform public.desk_close_pending(x.id);
        update public.matches
           set home_team_id = v_home, away_team_id = v_away,
               scheduled_at = case when play_by is null then scheduled_at else default_at end
         where id = x.id;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'update', 'matches', x.id::text,
                jsonb_build_object('home_team_id', x.home_team_id, 'away_team_id', x.away_team_id),
                jsonb_build_object('home_team_id', v_home, 'away_team_id', v_away, 'reason', s.name || ': an earlier result changed'));
      end if;
    end if;
  end loop;

  perform set_config('hal.no_audit', v_prev_audit, true);
  perform set_config('hal.internal', v_prev_internal, true);
  perform set_config('hal.playoff_advancing', '', true);
  return v_n;
end;
$function$;

create or replace function public.playoff_advance(p_season_id uuid)
returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_n integer := 0;
begin
  for v_id in select id from public.playoff_brackets where season_id = p_season_id order by id loop
    v_n := v_n + public.playoff_advance_bracket(v_id);
  end loop;
  return v_n;
end;
$$;

-- Builds each division's bracket once that division's regular season is settled.
create or replace function public.playoff_auto_generate(p_season_id uuid)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  g record;
  v_seeds uuid[];
  v_division uuid;
  v_id uuid;
  v_made boolean := false;
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  perform pg_advisory_xact_lock(hashtextextended('playoff_auto:' || p_season_id::text, 0));
  if not exists (select 1 from public.seasons where id = p_season_id and status in ('regular', 'playoffs'))
     or exists (select 1 from public.matches where season_id = p_season_id and stage = 'playoff' and bracket_slot is null and status <> 'cancelled') then
    return false;
  end if;
  for g in select * from public.playoff_groups(p_season_id) loop
    if public.playoff_bracket_id(p_season_id, g.division_id) is not null
       or not exists (select 1 from public.matches m
                       where m.season_id = p_season_id and m.stage = 'regular' and m.status <> 'cancelled'
                         and (g.division_id is null
                              or exists (select 1 from public.teams t where t.id in (m.home_team_id, m.away_team_id) and t.division_id = g.division_id)))
       or public.regular_matches_left(p_season_id, g.division_id) > 0 then
      continue;
    end if;
    select array_agg(team_id order by rank) into v_seeds
      from (select ds.team_id, ds.rank from public.division_standings(p_season_id, g.division_id) ds
             where not exists (select 1 from public.teams bt where bt.id = ds.team_id and bt.banned_at is not null)
             order by ds.rank limit 8) x;
    if coalesce(cardinality(v_seeds), 0) < 4 then
      continue;
    end if;
    select coalesce(g.division_id, t.division_id) into v_division from public.teams t where t.id = v_seeds[1];

    perform set_config('hal.no_audit', 'on', true);
    insert into public.playoff_brackets (season_id, division_id, format, seeds, deadlines, created_by)
    values (p_season_id, v_division, 'single_elim_8', v_seeds, public.playoff_night(p_season_id), null)
    returning id into v_id;
    perform set_config('hal.no_audit', v_prev_audit, true);
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (null, 'system', 'insert', 'playoff_brackets', v_id::text, null,
            jsonb_build_object('seeds', to_jsonb(v_seeds), 'deadlines', public.playoff_night(p_season_id),
                               'reason', 'Every regular-season match ' || coalesce('in ' || g.division_name || ' ', '') || 'is settled: the top '
                                         || cardinality(v_seeds) || ' in the standings are seeded'));
    perform public.playoff_advance_bracket(v_id);
    v_made := true;
  end loop;
  return v_made;
end;
$$;

CREATE OR REPLACE FUNCTION public.playoff_generate(p_season_id uuid, p_seeds uuid[], p_deadlines jsonb, p_replace boolean DEFAULT false)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_division uuid;
  v_old uuid;
  v_id uuid;
  v_group record;
  v_count integer := coalesce(cardinality(p_seeds), 0);
  v_need integer;
  v_start timestamptz := public.try_timestamptz(p_deadlines ->> 'start');
  v_by timestamptz := public.try_timestamptz(p_deadlines ->> 'start_by');
begin
  if not public.is_owner() then
    raise exception 'Admins only: only an Admin can set up the playoffs' using errcode = '42501';
  end if;
  if not exists (select 1 from public.seasons where id = p_season_id) then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  -- The seeds' division (whole league with one division); fewer than 8 teams there: all of them, 4 at least.
  select division_id into v_division from public.teams where id = p_seeds[1] and season_id = p_season_id;
  select * into v_group from public.playoff_groups(p_season_id) g where g.division_id is null or g.division_id = v_division limit 1;
  v_need := least(8, greatest(4, coalesce(v_group.teams, 8)));
  if v_count <> v_need or (select count(distinct x) from unnest(p_seeds) x) <> v_count then
    raise exception 'Pick % different teams for seeds 1 to %', v_need, v_need using errcode = 'P0001';
  end if;
  if (select count(*) from public.teams where id = any (p_seeds) and season_id = p_season_id and status = 'approved') <> v_count then
    raise exception 'Every seed must be an approved team in this season' using errcode = 'P0001';
  end if;
  if v_group.division_id is not null
     and exists (select 1 from public.teams where id = any (p_seeds) and division_id is distinct from v_group.division_id) then
    raise exception 'Every seed must be a team in %', v_group.division_name using errcode = 'P0001';
  end if;
  v_old := public.playoff_bracket_id(p_season_id, v_group.division_id);
  if v_start is null then
    raise exception 'Set the time round 1 starts' using errcode = 'P0001';
  end if;
  if v_by is null or v_by < v_start then
    raise exception 'Set the time round 1 must start by (at or after the start time)' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.matches where season_id = p_season_id and stage = 'playoff' and bracket_slot is null and status <> 'cancelled') then
    raise exception 'This season already has playoff matches made the old way. Remove them on Content → Matches first.' using errcode = 'P0001';
  end if;

  if v_old is not null then
    select division_id into v_division from public.playoff_brackets where id = v_old;
    if not p_replace then
      raise exception 'The bracket is already set. Use Start over to replace it.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.matches m
                where m.season_id = p_season_id and m.division_id is not distinct from v_division and m.bracket_slot is not null
                  and (m.status not in ('scheduled', 'checkin_open', 'cancelled')
                       or exists (select 1 from public.report_submissions r where r.match_id = m.id)
                       or exists (select 1 from public.match_maps mm where mm.match_id = m.id))) then
      raise exception 'A playoff match has already been played or reported, so the bracket can''t start over' using errcode = 'P0001';
    end if;
    perform set_config('hal.internal', 'on', true);
    delete from public.matches where season_id = p_season_id and division_id is not distinct from v_division and bracket_slot is not null;
    perform set_config('hal.internal', '', true);
    delete from public.playoff_brackets where id = v_old;
  end if;

  select division_id into v_division from public.teams where id = p_seeds[1];
  insert into public.playoff_brackets (season_id, division_id, format, seeds, deadlines, created_by)
  values (p_season_id, v_division, 'single_elim_8', p_seeds,
          jsonb_build_object('start', v_start, 'start_by', v_by), auth.uid())
  returning id into v_id;
  return public.playoff_advance_bracket(v_id);
end;
$function$;

-- Both quarterfinals can be byes, so a semifinal can be made for the start too: it moves with the night.
CREATE OR REPLACE FUNCTION public.admin_set_playoff_night(p_season_id uuid, p_start timestamp with time zone, p_start_by timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_night jsonb;
  v_limit timestamptz;
  v_old timestamptz := public.try_timestamptz(public.playoff_night(p_season_id) ->> 'start');
begin
  if not public.is_owner() then
    raise exception 'Admins only: only an Admin can set the playoff night' using errcode = '42501';
  end if;
  if p_start is null or p_start_by is null or p_start_by < p_start then
    raise exception 'Set when round 1 starts and the time it must start by (at or after the start)' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.matches where season_id = p_season_id and bracket_slot is not null
              and status not in ('scheduled', 'checkin_open', 'cancelled')) then
    raise exception 'The quarterfinals have started, so the playoff night can''t move' using errcode = 'P0001';
  end if;
  update public.seasons set playoffs_start_at = p_start, playoffs_start_by = p_start_by where id = p_season_id;
  if not found then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  v_night := jsonb_build_object('start', p_start, 'start_by', p_start_by);
  update public.playoff_brackets set deadlines = v_night where season_id = p_season_id;
  select public.playoff_time_limit(p_start, p_start_by, coalesce(timezone, 'America/New_York')) into v_limit from public.seasons where id = p_season_id;
  perform set_config('hal.internal', 'on', true);
  -- A time the two teams agreed on stays, unless it's now past the start-by time.
  update public.matches
     set scheduled_at = case when scheduled_at = default_at or scheduled_at > p_start_by then p_start else scheduled_at end,
         default_at = p_start, play_by = v_limit
   where season_id = p_season_id and (bracket_slot like 'QF%' or (bracket_slot is not null and default_at = v_old))
     and status in ('scheduled', 'checkin_open');
  perform set_config('hal.internal', '', true);
end;
$function$;

-- ---- 4. Champions --------------------------------------------------------------------------------
-- Each decided bracket's winner: one row per division (division_id null in a season without divisions).
create function public.season_champions(p_season_id uuid)
returns table (division_id uuid, team_id uuid)
language sql stable security definer set search_path = '' as $$
  select b.division_id, f.winner_team_id
    from public.playoff_brackets b
    join public.matches f on f.season_id = b.season_id and f.division_id is not distinct from b.division_id
                         and f.bracket_slot = 'F' and f.status in ('confirmed', 'forfeit')
    left join public.divisions d on d.id = b.division_id
   where b.season_id = p_season_id and f.winner_team_id is not null
   order by d.tier nulls last, d.name;
$$;

-- The winner of an older season's playoffs (no bracket row): the last round's, once no playoff match is left.
create function public.season_champion_old_format(p_season_id uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select m.winner_team_id from public.matches m
   where m.season_id = p_season_id and m.stage = 'playoff' and m.status in ('confirmed', 'forfeit')
     and m.winner_team_id is not null
     and not exists (select 1 from public.playoff_brackets b where b.season_id = p_season_id)
     and not exists (select 1 from public.matches o
                      where o.season_id = p_season_id and o.stage = 'playoff'
                        and o.status not in ('confirmed', 'forfeit', 'cancelled'))
   order by m.playoff_round desc nulls last, m.scheduled_at desc
   limit 1;
$$;

-- What's missing before every division has its champion; null once they do. A division too small for a
-- bracket (under 4 teams) isn't waited for.
create or replace function public.season_champion_problem(p_season_id uuid)
returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  g record;
  v_bracket public.playoff_brackets;
  v_in text;
begin
  if public.season_champion_old_format(p_season_id) is not null then
    return null;
  end if;
  if not exists (select 1 from public.playoff_brackets where season_id = p_season_id)
     and exists (select 1 from public.matches m where m.season_id = p_season_id and m.stage = 'playoff' and m.status <> 'cancelled') then
    return 'The playoffs aren''t finished yet.';
  end if;
  for g in select * from public.playoff_groups(p_season_id) loop
    v_in := coalesce(g.division_name || ': ', '');
    select * into v_bracket from public.playoff_brackets where id = public.playoff_bracket_id(p_season_id, g.division_id);
    if not found then
      if g.division_id is not null and g.teams < 4 then
        continue;
      end if;
      return v_in || 'No playoffs have been played yet. Set the bracket on the Playoffs tab.';
    end if;
    if not exists (select 1 from public.season_champions(p_season_id) c where c.division_id is not distinct from v_bracket.division_id) then
      if exists (select 1 from public.matches f
                  where f.season_id = p_season_id and f.division_id is not distinct from v_bracket.division_id
                    and f.bracket_slot = 'F' and f.status <> 'cancelled') then
        return v_in || 'The final isn''t settled yet.';
      end if;
      return v_in || 'The playoffs aren''t finished yet: the final hasn''t been played.';
    end if;
  end loop;
  if not exists (select 1 from public.season_champions(p_season_id)) then
    return 'No playoffs have been played yet. Set the bracket on the Playoffs tab.';
  end if;
  return null;
end;
$$;

-- The season's champion once every division is decided: the top division's.
create or replace function public.season_champion(p_season_id uuid)
returns uuid
language sql stable security definer set search_path = '' as $$
  select case when public.season_champion_problem(p_season_id) is null
              then coalesce((select c.team_id from public.season_champions(p_season_id) c limit 1),
                            public.season_champion_old_format(p_season_id)) end;
$$;

CREATE OR REPLACE FUNCTION public.season_end_preview(p_season_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.seasons;
  v_champ uuid;
begin
  if not public.is_owner() then
    raise exception 'Only Admins can end a season.' using errcode = '42501';
  end if;
  select * into s from public.seasons where id = p_season_id;
  if not found then
    raise exception 'Season not found.' using errcode = 'P0001';
  end if;
  v_champ := public.season_champion(p_season_id);
  return jsonb_build_object(
    'season_id', s.id,
    'name', s.name,
    'status', s.status,
    'champion', (select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url)
                   from public.teams t where t.id = v_champ),
    'champions', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url,
                                          'division', case when (select count(*) from public.playoff_groups(p_season_id)) > 1 then dv.name end)
                       order by dv.tier)
        from public.season_champions(p_season_id) c
        join public.teams t on t.id = c.team_id
        left join public.divisions dv on dv.id = c.division_id), '[]'::jsonb),
    'champion_problem', public.season_champion_problem(p_season_id),
    'unplayed_matches', (select count(*) from public.matches m where m.season_id = p_season_id
                           and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')),
    'disputed_matches', (select count(*) from public.matches m where m.season_id = p_season_id and m.status = 'disputed'),
    'team_roles', (select count(*) from public.teams t where t.season_id = p_season_id and t.discord_role_id is not null),
    'team_channels', (select count(*) from public.teams t where t.season_id = p_season_id and t.discord_channel_id is not null)
                     + (select count(*) from public.teams t where t.season_id = p_season_id and t.discord_voice_channel_id is not null),
    'match_channels', (select count(*) from public.matches m where m.season_id = p_season_id and m.discord_match_channel_id is not null),
    'preseason_channels', (select count(*) from public.preseason_pairings pp where pp.season_id = p_season_id and pp.discord_channel_id is not null),
    'players', (select count(distinct tm.user_id) from public.team_members tm join public.teams t on t.id = tm.team_id
                 where t.season_id = p_season_id and tm.left_at is null and not tm.is_emergency)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_end_season(p_season_id uuid, p_confirm text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.seasons;
  v_champ uuid;
  v_champ_label text;
  v_cancelled integer;
  v_free integer;
begin
  if not public.is_owner() then
    raise exception 'Only Admins can end a season.' using errcode = '42501';
  end if;
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Season not found.' using errcode = 'P0001';
  end if;
  if s.status not in ('regular', 'playoffs') then
    raise exception 'Only a season in the regular season or playoffs can be ended.' using errcode = 'P0001';
  end if;
  if lower(btrim(coalesce(p_confirm, ''))) <> lower(btrim(s.name)) then
    raise exception 'Type the season name exactly to confirm.' using errcode = 'P0001';
  end if;
  v_champ := public.season_champion(p_season_id);
  if v_champ is null then
    raise exception 'The season can''t end without a champion. %', public.season_champion_problem(p_season_id) using errcode = 'P0001';
  end if;
  -- Several divisions: "Saints [SNT] (HSL Ascension), Jokerz [JKRZ] (HSL Genesis)".
  select string_agg(t.name || ' [' || t.tag || ']' || case when n.several then ' (' || d.name || ')' else '' end, ', ' order by d.tier)
    into v_champ_label
    from public.season_champions(p_season_id) c
    join public.teams t on t.id = c.team_id
    left join public.divisions d on d.id = c.division_id
    cross join (select count(*) > 1 as several from public.season_champions(p_season_id)) n;
  if v_champ_label is null then
    select t.name || ' [' || t.tag || ']' into v_champ_label from public.teams t where t.id = v_champ;
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform set_config('hal.quiet_sync', 'on', true);

  -- Nobody played these: cancel them (with any pending time proposals and reschedules).
  update public.match_time_proposals set status = 'cancelled', responded_at = now()
   where status = 'pending'
     and match_id in (select m.id from public.matches m where m.season_id = p_season_id
                       and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports'));
  update public.reschedule_requests set status = 'cancelled', responded_at = now()
   where status = 'pending'
     and match_id in (select m.id from public.matches m where m.season_id = p_season_id
                       and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports'));
  with c as (
    update public.matches set status = 'cancelled'
     where season_id = p_season_id and status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')
    returning id
  )
  select count(*) into v_cancelled from c;

  update public.divisions d set champion_team_id = c.team_id
    from public.season_champions(p_season_id) c where d.id = c.division_id;

  perform set_config('hal.season_ending', 'on', true);
  update public.seasons
     set status = 'complete', ended_at = now(), ended_by = auth.uid(), champion_team_id = v_champ
   where id = p_season_id;
  perform set_config('hal.season_ending', 'off', true);

  -- Everyone who played this season is a free agent again (Season 2 starts with no teams).
  update public.profiles p
     set is_free_agent = true
   where not p.is_free_agent
     and p.is_player
     and exists (select 1 from public.team_members tm join public.teams t on t.id = tm.team_id
                  where tm.user_id = p.id and t.season_id = p_season_id and tm.left_at is null and not tm.is_emergency)
     and not exists (select 1 from public.team_members tm
                      join public.seasons x on x.id = tm.season_id
                     where tm.user_id = p.id and tm.left_at is null and not tm.is_emergency
                       and x.status in ('signups', 'regular', 'playoffs'));
  get diagnostics v_free = row_count;

  perform set_config('hal.quiet_sync', 'off', true);
  perform set_config('hal.no_audit', 'off', true);
  perform set_config('hal.internal', 'off', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), 'owner', 'season_ended', 'seasons', p_season_id::text,
          jsonb_build_object('status', s.status),
          jsonb_build_object('status', 'complete', 'name', s.name, 'champion_team_id', v_champ, 'champion', v_champ_label,
                             'cancelled_matches', v_cancelled, 'free_agents', v_free));

  insert into public.season_discord_cleanup (season_id, requested_by)
  values (p_season_id, auth.uid())
  on conflict (season_id) do update
    set requested_at = now(), requested_by = excluded.requested_by, finished_at = null, attempts = 0,
        user_cursor = null, last_error = null, lease_until = null, counts = '{}'::jsonb;
  perform public.discord_sync_enqueue('season_cleanup', jsonb_build_object('season_id', p_season_id));

  return jsonb_build_object('champion_team_id', v_champ, 'champion', v_champ_label,
                            'cancelled_matches', v_cancelled, 'free_agents', v_free);
end;
$function$;

CREATE OR REPLACE FUNCTION public.hall_of_champions()
 RETURNS TABLE(season_id uuid, season_name text, division_name text, team_id uuid, team_name text, team_tag text, logo_url text, opponent_name text, opponent_tag text, champion_series smallint, opponent_series smallint, final_at timestamp with time zone, starters text[])
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with finals as (
    select distinct on (m.season_id, m.division_id)
      m.*
    from public.matches m
    join public.seasons s on s.id = m.season_id
    -- A running season lists each division's champion as soon as its final is settled.
    where (s.status = 'complete'
           or (s.status in ('regular', 'playoffs')
               and (exists (select 1 from public.season_champions(s.id) c where c.division_id is not distinct from m.division_id)
                    or public.season_champion_old_format(s.id) is not null)))
      and m.stage = 'playoff'
      and m.status in ('confirmed', 'forfeit')
      and m.winner_team_id is not null
    order by m.season_id, m.division_id, m.playoff_round desc nulls last, m.scheduled_at desc
  )
  select
    s.id,
    s.name,
    d.name,
    w.id,
    w.name,
    w.tag,
    w.logo_url,
    l.name,
    l.tag,
    (case when f.winner_team_id = f.home_team_id then f.home_series else f.away_series end)::smallint,
    (case when f.winner_team_id = f.home_team_id then f.away_series else f.home_series end)::smallint,
    f.scheduled_at,
    coalesce(
      (select array_agg(p.activision_id order by p.activision_id)
         from public.checkins c
         join public.profiles p on p.id = any (c.player_ids)
        where c.match_id = f.id and c.team_id = f.winner_team_id and p.activision_id is not null),
      '{}'
    )
  from finals f
  join public.seasons s on s.id = f.season_id
  left join public.divisions d on d.id = f.division_id
  join public.teams w on w.id = f.winner_team_id
  join public.teams l on l.id = case when f.winner_team_id = f.home_team_id then f.away_team_id else f.home_team_id end
  order by max(f.scheduled_at) over (partition by s.id) desc, d.tier nulls last, f.scheduled_at desc;
$function$;

CREATE OR REPLACE FUNCTION public.notifications_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_n integer := 0;
  v_rows integer;
  r record;
  b record;
  i integer;
  v_kind text;
  v_champ uuid;
begin
  -- Reminders: matches with an agreed time in the next 24 hours; "within the hour" from 65 minutes.
  -- The time is part of the key, so a moved match is reminded again.
  for r in
    select m.id, m.scheduled_at, m.home_team_id, m.away_team_id, h.tag as htag, a.tag as atag,
           h.logo_url as hlogo, a.logo_url as alogo
      from public.matches m
      join public.teams h on h.id = m.home_team_id
      join public.teams a on a.id = m.away_team_id
     where m.status in ('scheduled', 'checkin_open') and not m.time_tbd
       and m.scheduled_at > now() and m.scheduled_at <= now() + interval '24 hours'
  loop
    v_kind := case when r.scheduled_at <= now() + interval '65 minutes' then '1h' else '24h' end;
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select u.uid, 'match_reminder',
           format('match:%s:%s:%s', r.id, v_kind, extract(epoch from r.scheduled_at)::bigint),
           case v_kind when '1h' then 'Starting soon: ' else 'Match coming up: ' end || r.htag || ' vs ' || r.atag,
           case v_kind when '1h' then 'Check-in opens 15 minutes before the start.' else 'Your team plays within 24 hours.' end,
           '/matches/' || r.id,
           case when u.team = r.home_team_id then r.hlogo else r.alogo end,
           r.scheduled_at
      from (select x.uid, r.home_team_id as team from public.notice_team_members(r.home_team_id) as x(uid)
            union
            select x.uid, r.away_team_id from public.notice_team_members(r.away_team_id) as x(uid)
            union
            select rr.user_id, rr.team_id from public.roster_requests rr
             where rr.match_id = r.id and rr.type = 'emergency_sub' and rr.status = 'approved') u
    on conflict (user_id, ref_key) do nothing;
    get diagnostics v_rows = row_count;
    v_n := v_n + v_rows;
  end loop;

  -- Times League Staff set on the Scheduling desk (the outbox keeps them): both rosters. Same key as
  -- a time the teams agreed, so nobody hears twice.
  for r in
    select distinct on (m.id, (o.payload ->> 'at')::timestamptz) m.id, (o.payload ->> 'at')::timestamptz as at
      from public.notifications_outbox o
      join public.matches m on m.id = (o.payload ->> 'match_id')::uuid
     where o.type = 'match_staff_action' and o.payload ->> 'action' = 'time_set'
       and o.created_at > now() - interval '1 hour'
       and m.scheduled_at = (o.payload ->> 'at')::timestamptz and not m.time_tbd
  loop
    v_n := v_n + public.notice_match_time_set(r.id, 'League Staff set the time.');
  end loop;

  -- Playoffs of the running season.
  for b in
    select pb.season_id, pb.division_id, pb.seeds, pb.deadlines, s.name as season_name
      from public.playoff_brackets pb
      join public.seasons s on s.id = pb.season_id
     where s.status in ('regular', 'playoffs')
  loop
    -- Seeded: seed i plays seed 9 - i in the quarterfinals. The time is the team's own quarterfinal
    -- (teams can move it, rule 6.8), else the playoff night.
    for i in 1..cardinality(b.seeds) loop
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
      select x.uid, 'playoff_seeded', 'playoffs:' || b.season_id || ':seeded',
             'You''re in the playoffs',
             case when o.id is null then format('%s is seed %s, with a bye to the semifinals.', t.tag, i)
                  else format('%s is seed %s. Quarterfinal vs %s.', t.tag, i, o.tag) end,
             coalesce('/matches/' || qf.id, '/playoffs'), t.logo_url,
             coalesce(qf.at, (b.deadlines ->> 'start')::timestamptz)
        from public.teams t
        left join public.teams o on o.id = b.seeds[9 - i]
        left join lateral public.notice_quarterfinal(b.season_id, t.id) qf on true
        cross join lateral public.notice_team_members(t.id) as x(uid)
       where t.id = b.seeds[i]
      on conflict (user_id, ref_key) do nothing;
      get diagnostics v_rows = row_count;
      v_n := v_n + v_rows;

      -- Already told: keep the time and link right when the quarterfinal moves (stays read or unread).
      update public.notifications n
         set event_at = coalesce(qf.at, (b.deadlines ->> 'start')::timestamptz),
             link = coalesce('/matches/' || qf.id, '/playoffs')
        from public.notice_quarterfinal(b.season_id, b.seeds[i]) qf
       where n.kind = 'playoff_seeded' and n.ref_key = 'playoffs:' || b.season_id || ':seeded'
         and n.user_id in (select public.notice_team_members(b.seeds[i]))
         and (n.event_at is distinct from coalesce(qf.at, (b.deadlines ->> 'start')::timestamptz)
              or n.link is distinct from coalesce('/matches/' || qf.id, '/playoffs'));
    end loop;

    -- Through to a semifinal or the final.
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select x.uid, 'playoff_match', 'pmatch:' || m.id,
           case when m.bracket_slot = 'F' then 'Final: ' else 'Semifinal: ' end || h.tag || ' vs ' || a.tag,
           format('Your team advanced. Best of %s.', m.best_of),
           '/matches/' || m.id,
           case when side.team = m.home_team_id then h.logo_url else a.logo_url end,
           case when m.time_tbd then null else m.scheduled_at end
      from public.matches m
      join public.teams h on h.id = m.home_team_id
      join public.teams a on a.id = m.away_team_id
      cross join lateral (values (m.home_team_id), (m.away_team_id)) as side(team)
      cross join lateral public.notice_team_members(side.team) as x(uid)
     where m.season_id = b.season_id and m.stage = 'playoff' and m.bracket_slot in ('SF1', 'SF2', 'F')
       and m.status <> 'cancelled'
    on conflict (user_id, ref_key) do nothing;
    get diagnostics v_rows = row_count;
    v_n := v_n + v_rows;

    -- A semifinal or final that moved: its notices follow.
    update public.notifications n
       set event_at = case when m.time_tbd then null else m.scheduled_at end
      from public.matches m
     where m.season_id = b.season_id and m.stage = 'playoff' and m.bracket_slot in ('SF1', 'SF2', 'F')
       and n.kind = 'playoff_match' and n.ref_key = 'pmatch:' || m.id
       and n.event_at is distinct from (case when m.time_tbd then null else m.scheduled_at end);

    v_champ := (select c.team_id from public.season_champions(b.season_id) c where c.division_id is not distinct from b.division_id);
    if v_champ is not null then
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
      select x.uid, 'champion', 'champion:' || b.season_id, 'Champions!',
             format('%s won %s. Congratulations.', t.name, b.season_name
               || case when (select count(*) from public.playoff_brackets x where x.season_id = b.season_id) > 1
                       then ', ' || (select dv.name from public.divisions dv where dv.id = b.division_id) else '' end), '/playoffs', t.logo_url
        from public.teams t
        cross join lateral public.notice_team_members(t.id) as x(uid)
       where t.id = v_champ
      on conflict (user_id, ref_key) do nothing;
      get diagnostics v_rows = row_count;
      v_n := v_n + v_rows;
    end if;
  end loop;

  delete from public.notifications where created_at < now() - interval '90 days';
  return v_n;
end;
$function$;

CREATE OR REPLACE FUNCTION public.player_xp_lines(p_user_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS TABLE(user_id uuid, key text, count integer, points integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        on tm.team_id in (select c.team_id from public.season_champions_v c where c.season_id = s.id) and tm.season_id = s.id and not tm.is_emergency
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
$function$;

CREATE OR REPLACE FUNCTION public.achievement_values(p_user_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS TABLE(user_id uuid, achievement_id uuid, value numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        on tm.team_id in (select c.team_id from public.season_champions_v c where c.season_id = s.id) and tm.season_id = s.id and not tm.is_emergency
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
$function$;

CREATE OR REPLACE FUNCTION public.admin_player_analysis(p_season_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(player_key text, user_id uuid, kind text, name text, activision_id text, discord_username text, avatar_url text, calling_card text, aliases text[], team_id uuid, team_name text, team_tag text, team_logo_url text, team_names text[], seasons integer, maps integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric, matches integer, series_wins integer, series_losses integer, mvps integer, championships integer, recent_maps integer, recent_kills integer, recent_deaths integer, last_played timestamp with time zone, hidden boolean, hidden_reason text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
#variable_conflict use_column
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;

  return query
  with everything as materialized (select * from public.regular_stat_lines()),
  l as materialized (select * from everything e where p_season_id is null or e.season_id = p_season_id),
  tot as (
    select l.player_key,
           (array_agg(l.user_id) filter (where l.user_id is not null))[1] as user_id,
           (array_agg(l.name order by l.scheduled_at desc))[1] as name,
           (array_agg(l.avatar_url order by l.scheduled_at desc))[1] as avatar_url,
           (array_agg(l.calling_card order by l.scheduled_at desc))[1] as calling_card,
           count(distinct l.season_id)::int as seasons,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           count(*) filter (where l.map_won)::int as map_wins,
           max(l.scheduled_at) as last_played
      from l group by l.player_key
  ),
  per_match as (
    select l.player_key, l.match_id, bool_or(l.match_won) as won, bool_or(l.match_won is not null) as decided
      from l group by l.player_key, l.match_id
  ),
  series as (
    select pm.player_key, count(*)::int as matches,
           count(*) filter (where pm.won)::int as wins,
           count(*) filter (where pm.decided and not pm.won)::int as losses
      from per_match pm group by pm.player_key
  ),
  -- MVP = best K/D in the match across both teams among players with 2+ maps (ties all count), as player_breakdown.
  match_ranks as (
    select l.match_id, l.player_key,
           rank() over (partition by l.match_id
                        order by sum(l.kills)::numeric / greatest(sum(l.deaths), 1) desc, sum(l.kills) desc) as rk
      from l group by l.match_id, l.player_key
    having count(*) >= 2
  ),
  mvps as (select r.player_key, count(*)::int as n from match_ranks r where r.rk = 1 group by r.player_key),
  recent as (
    select r.player_key, count(*)::int as maps, sum(r.kills)::int as kills, sum(r.deaths)::int as deaths
      from (select l.player_key, l.kills, l.deaths,
                   row_number() over (partition by l.player_key order by l.scheduled_at desc, l.map_number desc) as n
              from l) r
     where r.n <= 10
     group by r.player_key
  ),
  -- Championships: seasons whose champion is a team the player played for (stats) or was rostered on.
  played_for as (
    select distinct e.player_key, e.season_id, e.team_id from everything e
    union
    select t.player_key, tm.season_id, tm.team_id
      from tot t join public.team_members tm on tm.user_id = t.user_id
  ),
  champs as (
    select pf.player_key, count(distinct s.id)::int as n
      from played_for pf
      join public.seasons s on s.id = pf.season_id and pf.team_id in (select c.team_id from public.season_champions_v c where c.season_id = s.id)
     where p_season_id is null or s.id = p_season_id
     group by pf.player_key
  ),
  -- The team shown: their current roster spot in the running season, else (all-time) the team of
  -- their latest map, or (one season) the team they played the most maps for that season.
  latest_team as (
    select distinct on (l.player_key) l.player_key, l.team_id
      from l
     group by l.player_key, l.team_id
     order by l.player_key,
              case when p_season_id is null then 0 else count(*) end desc,
              max(l.scheduled_at) desc
  ),
  current_team as (
    select distinct on (tm.user_id) tm.user_id, tm.team_id
      from public.team_members tm
      join public.seasons s on s.id = tm.season_id and s.status in ('signups', 'regular', 'playoffs')
     where tm.left_at is null and (p_season_id is null or tm.season_id = p_season_id)
     order by tm.user_id, tm.joined_at desc
  ),
  team_list as (
    select x.player_key, array_agg(distinct x.label) as names
      from (select l.player_key, t.name || ' [' || t.tag || ']' as label
              from l join public.teams t on t.id = l.team_id) x
     group by x.player_key
  )
  select t.player_key,
         t.user_id,
         case when t.user_id is not null then 'player'
              when t.player_key like 'm:%' then 'member'
              when t.player_key like 'i:%' then 'imported'
              else 'other' end,
         t.name,
         p.activision_id,
         p.discord_username,
         t.avatar_url,
         t.calling_card,
         public.analysis_aliases(t.player_key, t.user_id),
         tm.id, tm.name, tm.tag, tm.logo_url,
         coalesce(tl.names, '{}'),
         t.seasons, t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2),
         t.map_wins,
         round(t.map_wins * 100.0 / t.maps, 1),
         coalesce(se.matches, 0), coalesce(se.wins, 0), coalesce(se.losses, 0),
         coalesce(mv.n, 0), coalesce(ch.n, 0),
         coalesce(rc.maps, 0), coalesce(rc.kills, 0), coalesce(rc.deaths, 0),
         t.last_played,
         hr.reason is not null,
         hr.reason
    from tot t
    left join public.profiles p on p.id = t.user_id
    left join current_team ct on ct.user_id = t.user_id
    left join latest_team lt on lt.player_key = t.player_key
    left join public.teams tm on tm.id = coalesce(ct.team_id, lt.team_id)
    left join team_list tl on tl.player_key = t.player_key
    left join series se on se.player_key = t.player_key
    left join mvps mv on mv.player_key = t.player_key
    left join champs ch on ch.player_key = t.player_key
    left join recent rc on rc.player_key = t.player_key
    left join lateral (select public.analysis_hidden_reason(t.player_key, t.user_id) as reason) hr on true
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_player_career(p_player_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid;
  v_name text;
  v_result jsonb;
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;

  select (array_agg(s.user_id) filter (where s.user_id is not null))[1], (array_agg(s.name order by s.scheduled_at desc))[1]
    into v_user, v_name
    from public.regular_stat_lines() s where s.player_key = p_player_key;
  if v_name is null then
    return null;
  end if;

  with everything as materialized (select * from public.regular_stat_lines()),
  mine as materialized (select * from everything e where e.player_key = p_player_key),
  my_matches as (select distinct m.match_id from mine m),
  match_ranks as (
    select e.match_id, e.player_key,
           rank() over (partition by e.match_id
                        order by sum(e.kills)::numeric / greatest(sum(e.deaths), 1) desc, sum(e.kills) desc) as rk
      from everything e
     where e.match_id in (select match_id from my_matches)
     group by e.match_id, e.player_key
    having count(*) >= 2
  ),
  roster as (
    select tm.season_id, tm.team_id, tm.role::text as role, tm.joined_at, tm.left_at, tm.is_emergency,
           t.captain_id = v_user as is_captain, t.co_captain_id = v_user as is_co_captain, 'roster' as source
      from public.team_members tm join public.teams t on t.id = tm.team_id
     where v_user is not null and tm.user_id = v_user
    union all
    select t.season_id, ip.team_id, ip.role::text, ip.imported_at, null::timestamptz, false,
           ip.is_captain, false, 'import'
      from public.imported_players ip join public.teams t on t.id = ip.team_id
     where (v_user is not null and ip.user_id = v_user)
        or (p_player_key like 'i:%' and ip.id::text = substr(p_player_key, 3))
  ),
  season_ids as (
    select distinct m.season_id from mine m union select r.season_id from roster r
  ),
  team_ids as (
    select m.team_id from mine m union select m.opponent_id from mine m union select r.team_id from roster r
  ),
  boards as (
    select s.id as season_id, b.player_key, b.kills, b.ord,
           least(5, greatest(1, ceil(max(b.maps_played) over (partition by s.id) / 2.0)))::int as min_maps,
           b.maps_played
      from season_ids si
      join public.seasons s on s.id = si.season_id
      cross join lateral public.season_leaderboard(s.id) with ordinality as b(player_key, user_id, name, avatar_url, calling_card,
                 team_id, team_name, team_tag, team_logo_url, maps_played, kills, deaths, kd, map_wins, win_pct,
                 incomplete, incomplete_reason, ord)
  ),
  ranked as (
    select bd.season_id, bd.player_key, bd.min_maps,
           row_number() over (partition by bd.season_id order by bd.ord) as rnk,
           count(*) over (partition by bd.season_id) as of_n
      from boards bd where bd.maps_played >= bd.min_maps
  )
  select jsonb_build_object(
    'player', jsonb_build_object(
      'player_key', p_player_key,
      'user_id', v_user,
      'kind', case when v_user is not null then 'player' when p_player_key like 'm:%' then 'member'
                   when p_player_key like 'i:%' then 'imported' else 'other' end,
      'name', v_name,
      'activision_id', p.activision_id,
      'discord_username', p.discord_username,
      'avatar_url', coalesce(p.avatar_url, (select m.avatar_url from mine m where m.avatar_url is not null order by m.scheduled_at desc limit 1)),
      'calling_card', p.calling_card,
      'aliases', to_jsonb(public.analysis_aliases(p_player_key, v_user)),
      'hidden_reason', public.analysis_hidden_reason(p_player_key, v_user)
    ),
    'lines', coalesce((
      select jsonb_agg(jsonb_build_object(
               'match_id', m.match_id, 'season_id', m.season_id, 'week', m.week, 'scheduled_at', m.scheduled_at,
               'map_number', m.map_number, 'mode', m.mode_name, 'map', m.map_name, 'team_id', m.team_id,
               'won', m.map_won, 'kills', m.kills, 'deaths', m.deaths)
             order by m.scheduled_at, m.map_number)
        from mine m), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'match_id', x.id, 'season_id', x.season_id, 'week', x.week, 'stage', x.stage,
               'bracket_slot', x.bracket_slot, 'best_of', x.best_of, 'scheduled_at', x.scheduled_at,
               'team_id', x.team_id, 'opponent_id', x.opponent_id,
               'team_series', case when x.home_team_id = x.team_id then x.home_series else x.away_series end,
               'opponent_series', case when x.home_team_id = x.team_id then x.away_series else x.home_series end,
               'won', x.won,
               'mvp', exists (select 1 from match_ranks r where r.match_id = x.id and r.player_key = p_player_key and r.rk = 1))
             order by x.scheduled_at desc)
        from (select mt.id, mt.season_id, mt.week, mt.stage, mt.bracket_slot, mt.best_of, mt.scheduled_at,
                     mt.home_team_id, mt.home_series, mt.away_series,
                     (array_agg(m.team_id))[1] as team_id, (array_agg(m.opponent_id))[1] as opponent_id,
                     bool_or(m.match_won) as won
                from mine m join public.matches mt on mt.id = m.match_id
               group by mt.id) x), '[]'::jsonb),
    'teams', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url,
                                          'season_id', t.season_id, 'status', t.status))
        from public.teams t where t.id in (select team_id from team_ids)), '[]'::jsonb),
    'roster', coalesce((
      select jsonb_agg(jsonb_build_object('season_id', r.season_id, 'team_id', r.team_id, 'role', r.role,
                                          'joined_at', r.joined_at, 'left_at', r.left_at, 'is_emergency', r.is_emergency,
                                          'is_captain', coalesce(r.is_captain, false),
                                          'is_co_captain', coalesce(r.is_co_captain, false), 'source', r.source)
             order by r.joined_at)
        from roster r), '[]'::jsonb),
    'seasons', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', s.id, 'name', s.name, 'status', s.status, 'starts_on', s.starts_on,
               'champion_team_id', s.champion_team_id,
               'champion_team_ids', coalesce((select jsonb_agg(c.team_id) from public.season_champions_v c where c.season_id = s.id), '[]'::jsonb),
               'champion', exists (
                  select 1 from public.season_champions_v c
                   where c.season_id = s.id
                     and (exists (select 1 from mine m where m.season_id = s.id and m.team_id = c.team_id)
                          or exists (select 1 from roster r where r.season_id = s.id and r.team_id = c.team_id))),
               'rank', (select rk.rnk from ranked rk where rk.season_id = s.id and rk.player_key = p_player_key),
               'ranked_of', (select max(rk.of_n) from ranked rk where rk.season_id = s.id),
               'min_maps', (select max(bd.min_maps) from boards bd where bd.season_id = s.id))
             order by s.starts_on nulls last, s.created_at)
        from public.seasons s where s.id in (select season_id from season_ids)), '[]'::jsonb)
  )
  into v_result
  from (select 1) one
  left join public.profiles p on p.id = v_user;

  return v_result;
end;
$function$;

-- ---- 5. Pick'em: one bracket per division ---------------------------------------------------------
-- p_division_id null = the only (or top) bracket, so one-division seasons and older callers don't change.
drop function public.pickem_crowd(uuid);
drop function public.pickem_leaderboard(uuid, text, integer);
drop function public.pickem_save_bracket(uuid, jsonb, integer);
drop function public.pickem_bracket_open(uuid);
CREATE OR REPLACE FUNCTION public.pickem_bracket_open(p_season_id uuid, p_division_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.playoff_brackets b join public.seasons s on s.id = b.season_id
     where b.id = public.playoff_bracket_id(p_season_id, p_division_id) and s.status in ('regular', 'playoffs')
       and now() < coalesce(
             (select min(q.scheduled_at) from public.matches q
               where q.season_id = b.season_id and q.division_id is not distinct from b.division_id and q.bracket_slot is not null and q.status <> 'cancelled'),
             public.try_timestamptz(b.deadlines ->> 'start'))
       and not exists (
         select 1 from public.matches m
          where m.season_id = b.season_id and m.division_id is not distinct from b.division_id and m.bracket_slot is not null
            and (m.status not in ('scheduled', 'checkin_open', 'cancelled')
                 or exists (select 1 from public.match_maps mm where mm.match_id = m.id)))
  );
$function$;

CREATE OR REPLACE FUNCTION public.pickem_crowd(p_season_id uuid, p_division_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(pick text, team_id uuid, picks integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select e.key, e.value::uuid, count(*)::integer
    from public.pickem_brackets b cross join lateral jsonb_each_text(b.picks) e
   where b.bracket_id = public.playoff_bracket_id(p_season_id, p_division_id) and not public.pickem_bracket_open(p_season_id, p_division_id)
   group by e.key, e.value
  union all
  select m.id::text, k.team_id, count(*)::integer
    from public.pickem_picks k join public.matches m on m.id = k.match_id
   where m.season_id = p_season_id and not public.pickem_match_open(m)
   group by m.id, k.team_id;
$function$;

CREATE OR REPLACE FUNCTION public.pickem_leaderboard(p_season_id uuid, p_stage text, p_week integer DEFAULT NULL::integer, p_division_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(rank bigint, user_id uuid, name text, avatar_url text, calling_card text, points integer, correct integer, decided integer, champion_team_id uuid, final_maps smallint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with br as (select b.* from public.playoff_brackets b where b.id = public.playoff_bracket_id(p_season_id, p_division_id)),
  won as (
    select s.slot, (2 ^ (s.round - 1))::integer as pts, m.winner_team_id, m.status, m.home_series + m.away_series as maps
      from public.playoff_slots() s
      cross join br
      join public.matches m on m.season_id = p_season_id and m.division_id is not distinct from br.division_id and m.bracket_slot = s.slot
     where p_stage = 'playoff' and m.status in ('confirmed', 'forfeit') and m.winner_team_id is not null
  ),
  lines as (
    select b.user_id,
           coalesce(sum(w.pts) filter (where b.picks ->> w.slot = w.winner_team_id::text), 0)::integer as points,
           (count(*) filter (where b.picks ->> w.slot = w.winner_team_id::text))::integer as correct,
           count(w.slot)::integer as decided,
           -- A forfeited final has no map count, so nobody is closer.
           abs(b.final_maps - (select f.maps from won f where f.slot = 'F' and f.status = 'confirmed'))::integer as miss,
           case when not public.pickem_bracket_open(p_season_id, p_division_id) then (b.picks ->> 'F')::uuid end as champion,
           case when not public.pickem_bracket_open(p_season_id, p_division_id) then b.final_maps end as final_maps
      from public.pickem_brackets b
      left join won w on true
     where p_stage = 'playoff' and b.bracket_id = (select id from br)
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
$function$;

CREATE OR REPLACE FUNCTION public.pickem_save_bracket(p_season_id uuid, p_picks jsonb, p_final_maps integer, p_division_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := public.pickem_player();
  v_bracket uuid := public.playoff_bracket_id(p_season_id, p_division_id);
  v_seeds uuid[];
  v_clean jsonb := '{}';
  v_pick uuid;
  v_sides uuid[];
  s record;
begin
  -- Locked so the seeds can't change under us.
  select b.seeds into v_seeds from public.playoff_brackets b where b.id = v_bracket for share;
  if not found then
    raise exception 'The playoff bracket isn''t set yet.' using errcode = 'P0001';
  end if;
  if not public.pickem_bracket_open(p_season_id, p_division_id) then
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
    -- A bye: the only team there goes through.
    if s.round = 1 and cardinality(array_remove(v_sides, null)) = 1 then
      v_clean := v_clean || jsonb_build_object(s.slot, (array_remove(v_sides, null))[1]);
      continue;
    end if;
    v_pick := public.try_uuid(p_picks ->> s.slot);
    if v_pick is null then
      raise exception 'Pick a winner for every match first (% is empty).', s.name using errcode = 'P0001';
    end if;
    if v_pick <> all (v_sides) then
      raise exception 'Your % pick isn''t in that match. Check the rounds before it.', s.name using errcode = 'P0001';
    end if;
    v_clean := v_clean || jsonb_build_object(s.slot, v_pick);
  end loop;
  insert into public.pickem_brackets (bracket_id, season_id, user_id, picks, final_maps)
  values (v_bracket, p_season_id, v_uid, v_clean, p_final_maps)
  on conflict (bracket_id, user_id) do update set picks = excluded.picks, final_maps = excluded.final_maps, saved_at = now();
end;
$function$;

-- ---- 6. Grants -------------------------------------------------------------------------------------
revoke execute on function public.playoff_groups(uuid), public.playoff_bracket_id(uuid, uuid), public.regular_matches_left(uuid, uuid),
  public.playoff_source_team(uuid, uuid, uuid[], text), public.playoff_advance_bracket(uuid), public.season_champions(uuid),
  public.season_champion_old_format(uuid), public.pickem_bracket_open(uuid, uuid), public.pickem_crowd(uuid, uuid),
  public.pickem_leaderboard(uuid, text, integer, uuid), public.pickem_save_bracket(uuid, jsonb, integer, uuid)
  from public, anon, authenticated;
grant execute on function public.regular_matches_left(uuid, uuid), public.season_champions(uuid), public.pickem_bracket_open(uuid, uuid),
  public.pickem_crowd(uuid, uuid), public.pickem_leaderboard(uuid, text, integer, uuid) to anon, authenticated, service_role;
grant execute on function public.pickem_save_bracket(uuid, jsonb, integer, uuid) to authenticated;
