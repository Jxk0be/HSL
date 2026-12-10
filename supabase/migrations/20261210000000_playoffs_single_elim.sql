-- Playoffs in one night (league meeting, Dec 10, 2026):
--  * 8-team single elimination: QF 1v8, 4v5, 2v7, 3v6 → semifinals → final. Quarterfinals and
--    semifinals are best of 3, the final best of 5. The better seed is home in every match.
--  * No team scheduling: staff set the night's start time (round 1, e.g. 8:30 PM ET) and the time
--    round 1 must start by (e.g. 10 PM ET). Quarterfinals are fixed-time matches at the start
--    time; each later match is created (at the current time) once both its teams are known, so
--    it is played straight after. Staff score each match as it ends.
--  * The champion is named as soon as the final is settled, and shows in the Hall of Champions
--    before the season is ended.
--  * No emergency subs once rosters lock, and never in the playoffs (rule 4.3).
--  * No reschedule requests on playoff matches.
-- No season had a bracket yet (playoff_brackets was empty), so the double-elimination layout is
-- replaced outright.

-- ---- 1. Layout -------------------------------------------------------------------------------
create or replace function public.playoff_slots()
returns table(slot text, round smallint, sort smallint, bracket text, name text, home_src text, away_src text, best_of smallint, deadline_key text)
language sql
immutable
set search_path = ''
as $$
  select x.slot, x.round::smallint, x.sort::smallint, x.bracket, x.name, x.home_src, x.away_src, x.best_of::smallint, x.deadline_key
    from (values
      ('QF1', 1, 1, 'main',  'Quarterfinal 1', 'seed:1', 'seed:8', 3, 'R1'),
      ('QF2', 1, 2, 'main',  'Quarterfinal 2', 'seed:4', 'seed:5', 3, 'R1'),
      ('QF3', 1, 3, 'main',  'Quarterfinal 3', 'seed:2', 'seed:7', 3, 'R1'),
      ('QF4', 1, 4, 'main',  'Quarterfinal 4', 'seed:3', 'seed:6', 3, 'R1'),
      ('SF1', 2, 5, 'main',  'Semifinal 1',    'W:QF1',  'W:QF2',  3, 'R2'),
      ('SF2', 2, 6, 'main',  'Semifinal 2',    'W:QF3',  'W:QF4',  3, 'R2'),
      ('F',   3, 7, 'final', 'Final',          'W:SF1',  'W:SF2',  5, 'R3')
    ) as x(slot, round, sort, bracket, name, home_src, away_src, best_of, deadline_key);
$$;

alter table public.playoff_brackets drop constraint if exists playoff_brackets_format_check;
alter table public.playoff_brackets alter column format set default 'single_elim_8';
alter table public.playoff_brackets add constraint playoff_brackets_format_check check (format = 'single_elim_8');
comment on column public.playoff_brackets.deadlines is
  '{ "start": round 1 start time, "start_by": the time round 1 must start by }';

-- ---- 2. Advancing ----------------------------------------------------------------------------
create or replace function public.playoff_advance(p_season_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  b public.playoff_brackets;
  s record;
  x public.matches;
  v_home uuid;
  v_away uuid;
  t uuid;
  v_start timestamptz;
  v_at timestamptz;
  v_week integer;
  v_starts date;
  v_tz text;
  v_n integer := 0;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  select * into b from public.playoff_brackets where season_id = p_season_id for update;
  if not found then
    return 0;
  end if;
  select starts_on, coalesce(timezone, 'America/New_York') into v_starts, v_tz from public.seasons where id = p_season_id;
  v_start := coalesce(public.try_timestamptz(b.deadlines ->> 'start'), now());
  v_week := greatest(1, ((date_trunc('week', v_start at time zone v_tz))::date - date_trunc('week', v_starts::timestamp)::date) / 7 + 1);
  perform set_config('hal.playoff_advancing', 'on', true);
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);

  for s in select * from public.playoff_slots() order by sort loop
    v_home := public.playoff_source_team(p_season_id, b.seeds, s.home_src);
    v_away := public.playoff_source_team(p_season_id, b.seeds, s.away_src);
    -- The better seed is home (picks first).
    if v_home is not null and v_away is not null
       and array_position(b.seeds, v_away) < array_position(b.seeds, v_home) then
      t := v_home; v_home := v_away; v_away := t;
    end if;

    select * into x from public.matches where season_id = p_season_id and bracket_slot = s.slot and status <> 'cancelled';
    if x.id is null then
      if v_home is not null and v_away is not null then
        -- Round 1 at the night's start time; later rounds are played straight after.
        v_at := case when s.round = 1 then v_start else greatest(v_start, now()) end;
        insert into public.matches (season_id, division_id, week, stage, playoff_round, bracket_slot, best_of,
                                    home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
        values (p_season_id, b.division_id, v_week, 'playoff', s.round, s.slot, s.best_of,
                v_home, v_away, v_at, v_at, false, null)
        returning * into x;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'insert', 'matches', x.id::text, null,
                jsonb_build_object('stage', 'playoff', 'bracket_slot', s.slot, 'home_team_id', v_home, 'away_team_id', v_away,
                                   'best_of', s.best_of, 'scheduled_at', v_at, 'reason', s.name || ': both teams are known'));
        v_n := v_n + 1;
      end if;
    elsif x.status in ('scheduled', 'checkin_open') and not exists (select 1 from public.report_submissions where match_id = x.id) then
      if v_home is null or v_away is null then
        update public.matches set status = 'cancelled' where id = x.id;
        insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
        values (null, 'system', 'update', 'matches', x.id::text, jsonb_build_object('status', x.status),
                jsonb_build_object('status', 'cancelled', 'reason', s.name || ': an earlier result changed, so this match isn''t set any more'));
      elsif x.home_team_id <> v_home or x.away_team_id <> v_away then
        update public.matches set home_team_id = v_home, away_team_id = v_away where id = x.id;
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
$$;
revoke execute on function public.playoff_advance(uuid) from public, anon, authenticated;

-- ---- 3. Setting the bracket ------------------------------------------------------------------
-- p_deadlines: { "start": round 1 start time, "start_by": the time round 1 must start by }.
create or replace function public.playoff_generate(p_season_id uuid, p_seeds uuid[], p_deadlines jsonb, p_replace boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_division uuid;
  v_start timestamptz := public.try_timestamptz(p_deadlines ->> 'start');
  v_by timestamptz := public.try_timestamptz(p_deadlines ->> 'start_by');
begin
  if not public.is_owner() then
    raise exception 'Admins only: only an Admin can set up the playoffs' using errcode = '42501';
  end if;
  if not exists (select 1 from public.seasons where id = p_season_id) then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  if cardinality(p_seeds) <> 8 or (select count(distinct x) from unnest(p_seeds) x) <> 8 then
    raise exception 'Pick 8 different teams for seeds 1 to 8' using errcode = 'P0001';
  end if;
  if (select count(*) from public.teams where id = any (p_seeds) and season_id = p_season_id and status = 'approved') <> 8 then
    raise exception 'Every seed must be an approved team in this season' using errcode = 'P0001';
  end if;
  if v_start is null then
    raise exception 'Set the time round 1 starts' using errcode = 'P0001';
  end if;
  if v_by is null or v_by < v_start then
    raise exception 'Set the time round 1 must start by (at or after the start time)' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.matches where season_id = p_season_id and stage = 'playoff' and bracket_slot is null and status <> 'cancelled') then
    raise exception 'This season already has playoff matches made the old way. Remove them on Content → Matches first.' using errcode = 'P0001';
  end if;

  if exists (select 1 from public.playoff_brackets where season_id = p_season_id) then
    if not p_replace then
      raise exception 'The bracket is already set. Use Start over to replace it.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.matches m
                where m.season_id = p_season_id and m.bracket_slot is not null
                  and (m.status not in ('scheduled', 'checkin_open', 'cancelled')
                       or exists (select 1 from public.report_submissions r where r.match_id = m.id)
                       or exists (select 1 from public.match_maps mm where mm.match_id = m.id))) then
      raise exception 'A playoff match has already been played or reported, so the bracket can''t start over' using errcode = 'P0001';
    end if;
    perform set_config('hal.internal', 'on', true);
    delete from public.matches where season_id = p_season_id and bracket_slot is not null;
    perform set_config('hal.internal', '', true);
    delete from public.playoff_brackets where season_id = p_season_id;
  end if;

  select division_id into v_division from public.teams where id = p_seeds[1];
  insert into public.playoff_brackets (season_id, division_id, format, seeds, deadlines, created_by)
  values (p_season_id, v_division, 'single_elim_8', p_seeds,
          jsonb_build_object('start', v_start, 'start_by', v_by), auth.uid());
  return public.playoff_advance(p_season_id);
end;
$$;
revoke execute on function public.playoff_generate(uuid, uuid[], jsonb, boolean) from public, anon;
grant execute on function public.playoff_generate(uuid, uuid[], jsonb, boolean) to authenticated;

-- ---- 4. Champion -----------------------------------------------------------------------------
create or replace function public.season_champion(p_season_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from public.playoff_brackets b where b.season_id = p_season_id) then (
      select f.winner_team_id from public.matches f
       where f.season_id = p_season_id and f.bracket_slot = 'F' and f.status in ('confirmed', 'forfeit')
    )
    else (
      -- No bracket (older playoff format): the last round's winner, once no playoff match is left.
      select m.winner_team_id from public.matches m
       where m.season_id = p_season_id and m.stage = 'playoff' and m.status in ('confirmed', 'forfeit')
         and m.winner_team_id is not null
         and not exists (select 1 from public.matches o
                          where o.season_id = p_season_id and o.stage = 'playoff'
                            and o.status not in ('confirmed', 'forfeit', 'cancelled'))
       order by m.playoff_round desc nulls last, m.scheduled_at desc
       limit 1
    )
  end;
$$;

create or replace function public.season_champion_problem(p_season_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when public.season_champion(p_season_id) is not null then null
    when exists (select 1 from public.playoff_brackets b where b.season_id = p_season_id) then
      case
        when exists (select 1 from public.matches f where f.season_id = p_season_id and f.bracket_slot = 'F' and f.status <> 'cancelled')
          then 'The final isn''t settled yet.'
        else 'The playoffs aren''t finished yet: the final hasn''t been played.'
      end
    when exists (select 1 from public.matches m where m.season_id = p_season_id and m.stage = 'playoff' and m.status <> 'cancelled')
      then 'The playoffs aren''t finished yet.'
    else 'No playoffs have been played yet. Set the bracket on the Playoffs tab.'
  end;
$$;

-- The Hall of Champions shows a season's champion as soon as its final is settled, before the
-- season is ended.
create or replace function public.hall_of_champions()
returns table(season_id uuid, season_name text, division_name text, team_id uuid, team_name text, team_tag text, logo_url text,
              opponent_name text, opponent_tag text, champion_series smallint, opponent_series smallint, final_at timestamptz, starters text[])
language sql
stable
security definer
set search_path = ''
as $$
  with finals as (
    select distinct on (m.season_id, m.division_id)
      m.*
    from public.matches m
    join public.seasons s on s.id = m.season_id
    where (s.status = 'complete' or (s.status in ('regular', 'playoffs') and public.season_champion(s.id) is not null))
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
  order by f.scheduled_at desc;
$$;

-- ---- 5. No emergency subs after the roster lock or in the playoffs ----------------------------
-- Why a match can't take an emergency sub, or null when it can.
create function public.esub_block_reason(p_match_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when m.stage = 'playoff' then 'There are no emergency subs in the playoffs (rule 4.3).'
    when s.roster_lock_at is not null and now() >= s.roster_lock_at
      then 'Rosters are locked, so there are no more emergency subs this season (rule 4.3).'
  end
  from public.matches m
  join public.seasons s on s.id = m.season_id
  where m.id = p_match_id;
$$;
revoke execute on function public.esub_block_reason(uuid) from public, anon;
grant execute on function public.esub_block_reason(uuid) to authenticated;

create function public.roster_requests_esub_window()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reason text;
begin
  if new.type <> 'emergency_sub' then
    return new;
  end if;
  -- New requests, and staff approving one, close with the roster lock. Declining, withdrawing and
  -- denying still work.
  if tg_op = 'INSERT' or (new.status = 'approved' and old.status is distinct from 'approved') then
    v_reason := public.esub_block_reason(new.match_id);
    if v_reason is not null then
      raise exception '%', v_reason using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.roster_requests_esub_window() from public, anon, authenticated;
create trigger roster_requests_esub_window before insert or update on public.roster_requests
  for each row execute function public.roster_requests_esub_window();

-- #sub-board only lists matches that can still take a sub.
create or replace function public.sub_board()
returns table(match_id uuid, team_id uuid, team_name text, team_tag text, team_channel_id text, opponent_name text, opponent_tag text,
              scheduled_at timestamptz, needed integer, volunteers jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  with upcoming as (
    select m.id, m.home_team_id, m.away_team_id, m.scheduled_at
      from public.matches m
     where m.status in ('scheduled', 'checkin_open')
       and m.scheduled_at > now()
       and m.scheduled_at < now() + interval '7 days'
       and public.esub_block_reason(m.id) is null
  ),
  sides as (
    select u.id as match_id, u.home_team_id as team_id, u.away_team_id as opp_id, u.scheduled_at from upcoming u
    union all
    select u.id, u.away_team_id, u.home_team_id, u.scheduled_at from upcoming u
  ),
  short as (
    select s.*,
           least(4 - public.available_players(s.match_id, s.team_id), 2)
             - (select count(*)::int from public.roster_requests r
                 where r.match_id = s.match_id and r.team_id = s.team_id
                   and r.type = 'emergency_sub' and r.status in ('pending', 'approved')
                   and r.player_declined_at is null) as needed
      from sides s
     where exists (select 1 from public.match_absences a where a.match_id = s.match_id and a.team_id = s.team_id)
  )
  select sh.match_id, sh.team_id, t.name, t.tag, t.discord_channel_id, o.name, o.tag, sh.scheduled_at, sh.needed,
         coalesce((
           select jsonb_agg(jsonb_build_object(
                    'user_id', p.id, 'discord_id', p.discord_id,
                    'name', coalesce(p.activision_id, p.discord_username)) order by v.created_at)
             from public.sub_volunteers v
             join public.profiles p on p.id = v.user_id
            where v.match_id = sh.match_id and v.team_id = sh.team_id
              and public.can_emergency_sub(v.user_id)
         ), '[]'::jsonb)
    from short sh
    join public.teams t on t.id = sh.team_id
    join public.teams o on o.id = sh.opp_id
   where sh.needed > 0
   order by sh.scheduled_at, t.name;
$$;

-- ---- 6. No reschedules in the playoffs --------------------------------------------------------
create function public.reschedule_requests_block_playoffs()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.matches m where m.id = new.match_id and m.stage = 'playoff') then
    raise exception 'Playoff matches can''t be rescheduled: the playoffs are played in one night (rule 6.8)' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke execute on function public.reschedule_requests_block_playoffs() from public, anon, authenticated;
create trigger reschedule_requests_block_playoffs before insert on public.reschedule_requests
  for each row execute function public.reschedule_requests_block_playoffs();
