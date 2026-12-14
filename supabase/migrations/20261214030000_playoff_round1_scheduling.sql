-- Playoffs, round 1: the two teams can agree on their own time (owner, Dec 14, 2026).
--  * A quarterfinal keeps its default time (the night's start) unless a captain proposes another one
--    and the other team's captain accepts, with the same functions as regular-season matches:
--    match_propose_time / match_respond_time on the site, /schedule and the buttons in Discord.
--  * matches.play_by on a quarterfinal is the bracket's start-by time, a hard limit (later rounds wait
--    for it). time_tbd stays false: with no agreement the default time stands and nobody forfeits.
--  * Semifinals and the final still have no play_by, so teams can't move them.
--  * Pick'em brackets close when the first quarterfinal starts, which can now be before the night.

-- ---- 1. What times are allowed ---------------------------------------------------------------
create or replace function public.match_time_problem(p_match_id uuid, p_at timestamp with time zone, p_min_lead interval DEFAULT '01:00:00'::interval)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_tz text;
  v_start timestamptz;
  v_clash record;
begin
  select * into m from public.matches where id = p_match_id;
  if not found then
    return 'Match not found.';
  end if;
  select coalesce(timezone, 'America/New_York') into v_tz from public.seasons where id = m.season_id;
  if m.play_by is null and m.stage = 'playoff' then
    return 'Only round 1 playoff matches can be scheduled by the teams. Later rounds are played straight after the one before (rule 6.8).';
  end if;
  if m.play_by is null then
    return 'This match has a fixed time. Ask the other team with a reschedule request instead.';
  end if;
  if m.status <> 'scheduled' then
    return 'This match has started or finished, so its time can''t change.';
  end if;
  if not m.time_tbd and m.scheduled_at < now() + interval '1 hour' then
    return 'The match starts within an hour, so its time can''t change now.';
  end if;
  if p_at < now() + p_min_lead then
    return case when p_min_lead >= interval '1 hour' then 'Pick a time at least 1 hour from now.'
                else 'That time has passed or is too close now. Propose a new one.' end;
  end if;
  -- Not before the league week of the deadline (Monday 12:00 AM). A time after the deadline is
  -- allowed: the deadline is a rule staff enforce by hand.
  v_start := (date_trunc('week', (m.play_by at time zone v_tz))::date)::timestamp at time zone v_tz;
  if p_at < v_start then
    return format('This match is played the week of %s. Pick a time from %s ET on.',
                  to_char(v_start at time zone v_tz, 'Mon FMDD'), to_char(v_start at time zone v_tz, 'Dy Mon FMDD'));
  end if;
  -- Playoffs, round 1: the rest of the bracket waits for it, so the start-by time is a hard limit.
  if m.stage = 'playoff' and p_at > m.play_by then
    return format('Round 1 of the playoffs has to start by %s ET. Pick an earlier time.',
                  to_char(m.play_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  -- Each team needs 1 hour between its own matches.
  select x.scheduled_at, h.tag as home_tag, a.tag as away_tag into v_clash
    from public.matches x
    join public.teams h on h.id = x.home_team_id
    join public.teams a on a.id = x.away_team_id
   where x.id <> m.id
     and x.status <> 'cancelled'
     and not x.time_tbd
     and (x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
     and x.scheduled_at > p_at - interval '1 hour'
     and x.scheduled_at < p_at + interval '1 hour'
   order by x.scheduled_at
   limit 1;
  if found then
    return format('That''s within 1 hour of %s vs %s at %s ET. Leave at least 1 hour between a team''s matches.',
                  v_clash.home_tag, v_clash.away_tag, to_char(v_clash.scheduled_at at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  return null;
end;
$function$;

-- ---- 2. Quarterfinals get the start-by time as their limit ------------------------------------
create or replace function public.playoff_advance(p_season_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  b public.playoff_brackets;
  s record;
  x public.matches;
  v_home uuid;
  v_away uuid;
  t uuid;
  v_start timestamptz;
  v_by timestamptz;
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
  v_by := public.try_timestamptz(b.deadlines ->> 'start_by');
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
        -- Round 1 at the night's start time, unless its two teams agree on another time up to the
        -- start-by time (play_by); later rounds are played straight after.
        v_at := case when s.round = 1 then v_start else greatest(v_start, now()) end;
        insert into public.matches (season_id, division_id, week, stage, playoff_round, bracket_slot, best_of,
                                    home_team_id, away_team_id, default_at, scheduled_at, time_tbd, play_by)
        values (p_season_id, b.division_id, v_week, 'playoff', s.round, s.slot, s.best_of,
                v_home, v_away, v_at, v_at, false, case when s.round = 1 then v_by end)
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
$function$;

create or replace function public.admin_set_playoff_night(p_season_id uuid, p_start timestamp with time zone, p_start_by timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- A time the two teams agreed on stays, unless it's now past the start-by time.
  update public.matches
     set scheduled_at = case when scheduled_at = default_at or scheduled_at > p_start_by then p_start else scheduled_at end,
         default_at = p_start, play_by = p_start_by
   where season_id = p_season_id and bracket_slot like 'QF%' and status in ('scheduled', 'checkin_open');
  perform set_config('hal.internal', '', true);
end;
$function$;

-- ---- 3. Reschedule requests stay off, and point at the right place ----------------------------
create or replace function public.reschedule_requests_block_playoffs()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.matches m where m.id = new.match_id and m.stage = 'playoff') then
    raise exception 'Playoff matches can''t be rescheduled with a request. In round 1, propose a time on the match page or with /schedule (rule 6.8)' using errcode = 'P0001';
  end if;
  return new;
end;
$function$;

-- ---- 4. Pick'em closes at the first quarterfinal ----------------------------------------------
create or replace function public.pickem_bracket_open(p_season_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.playoff_brackets b join public.seasons s on s.id = b.season_id
     where b.season_id = p_season_id and s.status in ('regular', 'playoffs')
       and now() < coalesce(
             (select min(q.scheduled_at) from public.matches q
               where q.season_id = b.season_id and q.bracket_slot like 'QF%' and q.status <> 'cancelled'),
             public.try_timestamptz(b.deadlines ->> 'start'))
       and not exists (
         select 1 from public.matches m
          where m.season_id = b.season_id and m.bracket_slot is not null
            and (m.status not in ('scheduled', 'checkin_open', 'cancelled')
                 or exists (select 1 from public.match_maps mm where mm.match_id = m.id)))
  );
$function$;

-- ---- 5. Brackets that already exist ------------------------------------------------------------
do $$
begin
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.matches m
     set play_by = public.try_timestamptz(b.deadlines ->> 'start_by')
    from public.playoff_brackets b
   where b.season_id = m.season_id
     and m.bracket_slot like 'QF%'
     and m.status = 'scheduled'
     and m.play_by is null;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);
end;
$$;
