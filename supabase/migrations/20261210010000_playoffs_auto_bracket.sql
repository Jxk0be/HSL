-- The bracket builds itself (owner, Dec 10, 2026): once every regular-season match of the running
-- season is settled (confirmed, forfeit or canceled), the top 8 of division_standings are seeded
-- and the quarterfinals are created. There is no "Set the bracket" button any more.
--  * The playoff night lives on the season: seasons.playoffs_start_at (round 1 starts) and
--    playoffs_start_by (round 1 must start by). Null = the Saturday after the regular season at
--    8:30 PM, by 10 PM (league time). Admins change them with admin_set_playoff_night, which also
--    moves the quarterfinals while none has started.
--  * Admins can still start over with other seeds (playoff_generate) until a match is played,
--    for a tie the rules leave to an admin decision.

alter table public.seasons
  add column playoffs_start_at timestamptz,
  add column playoffs_start_by timestamptz,
  add constraint seasons_playoffs_start_by_check check (playoffs_start_by is null or playoffs_start_at is null or playoffs_start_by >= playoffs_start_at);
grant select (playoffs_start_at, playoffs_start_by) on public.seasons to anon, authenticated;

-- Season 1 (league meeting, Dec 10, 2026): Saturday, Dec 19 at 8:30 PM ET, round 1 starts by 10 PM ET.
update public.seasons
   set playoffs_start_at = '2026-12-19 20:30 America/New_York'::timestamptz,
       playoffs_start_by = '2026-12-19 22:00 America/New_York'::timestamptz
 where id = '11f1e1f2-ed9d-403e-bca1-157c526c39f1';

-- The playoff night as { start, start_by } (the playoff_brackets.deadlines shape).
create function public.playoff_night(p_season_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
           'start', coalesce(s.playoffs_start_at, d.start_at),
           'start_by', coalesce(s.playoffs_start_by, coalesce(s.playoffs_start_at, d.start_at) + interval '90 minutes'))
    from public.seasons s
    cross join lateral (
      select ((date_trunc('week', s.starts_on::timestamp)::date + 7 * s.regular_weeks + 5)::timestamp + time '20:30')
               at time zone coalesce(s.timezone, 'America/New_York') as start_at
    ) d
   where s.id = p_season_id;
$$;
grant execute on function public.playoff_night(uuid) to anon, authenticated;

-- How many regular-season matches still need a result (the bracket waits for 0).
create function public.regular_matches_left(p_season_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int from public.matches
   where season_id = p_season_id and stage = 'regular' and status not in ('confirmed', 'forfeit', 'cancelled');
$$;
grant execute on function public.regular_matches_left(uuid) to anon, authenticated;

-- Builds the bracket once the regular season is settled. Internal; returns true when it made one.
create function public.playoff_auto_generate(p_season_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_seeds uuid[];
  v_division uuid;
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  perform pg_advisory_xact_lock(hashtextextended('playoff_auto:' || p_season_id::text, 0));
  if not exists (select 1 from public.seasons where id = p_season_id and status in ('regular', 'playoffs'))
     or exists (select 1 from public.playoff_brackets where season_id = p_season_id)
     or not exists (select 1 from public.matches where season_id = p_season_id and stage = 'regular' and status <> 'cancelled')
     or public.regular_matches_left(p_season_id) > 0
     or exists (select 1 from public.matches where season_id = p_season_id and stage = 'playoff' and bracket_slot is null and status <> 'cancelled') then
    return false;
  end if;
  select array_agg(team_id order by rank) into v_seeds
    from (select team_id, rank from public.division_standings(p_season_id) order by rank limit 8) x;
  if coalesce(cardinality(v_seeds), 0) < 8 then
    return false;
  end if;
  select division_id into v_division from public.teams where id = v_seeds[1];

  perform set_config('hal.no_audit', 'on', true);
  insert into public.playoff_brackets (season_id, division_id, format, seeds, deadlines, created_by)
  values (p_season_id, v_division, 'single_elim_8', v_seeds, public.playoff_night(p_season_id), null);
  perform set_config('hal.no_audit', v_prev_audit, true);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (null, 'system', 'insert', 'playoff_brackets', p_season_id::text, null,
          jsonb_build_object('seeds', to_jsonb(v_seeds), 'deadlines', public.playoff_night(p_season_id),
                             'reason', 'Every regular-season match is settled: the top 8 in the standings are seeded'));
  perform public.playoff_advance(p_season_id);
  return true;
end;
$$;
revoke execute on function public.playoff_auto_generate(uuid) from public, anon, authenticated;

create function public.matches_playoff_auto()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    if old.stage = 'regular' then
      perform public.playoff_auto_generate(old.season_id);
    end if;
  elsif new.stage = 'regular' and old.status is distinct from new.status
        and new.status in ('confirmed', 'forfeit', 'cancelled') then
    perform public.playoff_auto_generate(new.season_id);
  end if;
  return null;
end;
$$;
revoke execute on function public.matches_playoff_auto() from public, anon, authenticated;
create trigger matches_playoff_auto after update of status or delete on public.matches
  for each row execute function public.matches_playoff_auto();

-- Admins: change the playoff night. Moves the quarterfinals too while none has started.
create function public.admin_set_playoff_night(p_season_id uuid, p_start timestamptz, p_start_by timestamptz)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_night jsonb;
begin
  if not public.is_owner() then
    raise exception 'Admins only: only an Admin can set the playoff night' using errcode = '42501';
  end if;
  if p_start is null or p_start_by is null or p_start_by < p_start then
    raise exception 'Set when round 1 starts and the time it must start by (at or after the start)' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.matches where season_id = p_season_id and bracket_slot like 'QF%'
              and status not in ('scheduled', 'checkin_open', 'cancelled')) then
    raise exception 'The quarterfinals have started, so the playoff night can''t move' using errcode = 'P0001';
  end if;
  update public.seasons set playoffs_start_at = p_start, playoffs_start_by = p_start_by where id = p_season_id;
  if not found then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  v_night := jsonb_build_object('start', p_start, 'start_by', p_start_by);
  update public.playoff_brackets set deadlines = v_night where season_id = p_season_id;
  perform set_config('hal.internal', 'on', true);
  update public.matches set scheduled_at = p_start, default_at = p_start
   where season_id = p_season_id and bracket_slot like 'QF%' and status in ('scheduled', 'checkin_open');
  perform set_config('hal.internal', '', true);
end;
$$;
revoke execute on function public.admin_set_playoff_night(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.admin_set_playoff_night(uuid, timestamptz, timestamptz) to authenticated;
