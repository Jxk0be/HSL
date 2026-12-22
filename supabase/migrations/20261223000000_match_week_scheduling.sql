-- Season 2 match week, part 1: scheduling (docs/season2-match-week-plan.md, section 1).
--
-- 1. Regular-season and preseason series are best of 5 (Hardpoint, S&D, Hijack, Hardpoint, S&D) from
--    Season 2 on: seasons.regular_best_of, 3 for the seasons that already ended.
-- 2. matches.schedule_by: when the two teams have to agree on a time by (Wednesday 5 PM ET of the
--    match's week). create_matches sets it on regular-season matches the teams schedule. It is also
--    what turns the new rules on: without it (Season 1, playoffs, fixed times) everything works as before.
--      - a time is at least 5 hours away, in the match's week and by play_by (Sunday 7 PM)
--      - matches start at least 2 hours apart, whichever teams and division
--      - after schedule_by, and once Staff set the time (matches.time_set_by_staff), only Staff move it
--      - waiting proposals close at schedule_by, or once they're under 5 hours away
-- 3. Staff can set a time against those rules, but have to confirm it (admin_set_match_time
--    p_override), and the audit log says so. A team never gets two matches within 2 hours.

alter table public.seasons add column regular_best_of smallint not null default 5 check (regular_best_of in (3, 5));
update public.seasons set regular_best_of = 3 where status = 'complete';

alter table public.matches
  add column schedule_by timestamptz,
  add column time_set_by_staff boolean not null default false;
comment on column public.matches.schedule_by is 'The teams agree on a time by then; after it only Staff set or move it. Null = the older rules.';

alter table public.match_time_proposals
  drop constraint match_time_proposals_closed_reason_check,
  add constraint match_time_proposals_closed_reason_check check (closed_reason in ('time_conflict', 'deadline'));

/** Wednesday 5:00 PM (season time) of the week a match has to be played in. */
create function public.match_schedule_by(p_play_by timestamptz, p_tz text)
returns timestamptz
language sql
stable
set search_path = ''
as $$
  select (date_trunc('week', p_play_by at time zone p_tz) + interval '2 days 17 hours') at time zone p_tz;
$$;

/** Another match of the season that starts within 2 hours of a time (the closest one), or no row. */
create function public.match_overlap(p_match_id uuid, p_at timestamptz, p_same_team boolean default false)
returns table (match_id uuid, label text)
language sql
stable
security definer
set search_path = ''
as $$
  select x.id, h.tag || ' vs ' || a.tag || ' at ' || to_char(x.scheduled_at at time zone s.timezone, 'Dy Mon FMDD, FMHH12:MI AM') || ' ET'
    from public.matches m
    join public.seasons s on s.id = m.season_id
    join public.matches x on x.season_id = m.season_id and x.id <> m.id
    join public.teams h on h.id = x.home_team_id
    join public.teams a on a.id = x.away_team_id
   where m.id = p_match_id
     and x.status not in ('cancelled', 'forfeit')
     and not x.time_tbd
     and x.scheduled_at > p_at - interval '2 hours'
     and x.scheduled_at < p_at + interval '2 hours'
     and (not p_same_team or x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
   order by abs(extract(epoch from x.scheduled_at - p_at)), x.id
   limit 1;
$$;

-- ---- Best of 5 --------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.match_mode_slots(p_match_id uuid)
 RETURNS smallint[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when m.bracket_slot like 'QF%' then array[1, 3, 2]::smallint[]
    when m.bracket_slot like 'SF%' then array[1, 3, 2, 1, 3]::smallint[]
    when m.stage <> 'playoff' and m.best_of = 5 then array[1, 3, 2, 1, 3]::smallint[]
    when m.bracket_slot = 'F' then array[1, 3, 2, 1, 3, 2, 3]::smallint[]
    else (select array_agg(case when n <= 3 then n end::smallint order by n) from generate_series(1, m.best_of) n)
  end
  from public.matches m
  where m.id = p_match_id;
$function$;

CREATE OR REPLACE FUNCTION public.preseason_respond_as(p_actor uuid, p_proposal_id uuid, p_accept boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.preseason_proposals;
  pr public.preseason_pairings;
  v_other uuid;
  v_match public.matches;
  v_conflict text;
  v_id uuid;
begin
  select * into p from public.preseason_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'Proposal not found' using errcode = 'P0002';
  end if;
  select * into pr from public.preseason_pairings where id = p.pairing_id for update;
  v_other := case when p.team_id = pr.home_team_id then pr.away_team_id else pr.home_team_id end;
  if not public.is_captain_of_for(p_actor, v_other) then
    if public.is_captain_of_for(p_actor, p.team_id) then
      raise exception 'The other team''s captain has to answer. You can cancel your proposal instead.' using errcode = '42501';
    end if;
    raise exception 'Only the other team''s captain or co-captain can answer' using errcode = '42501';
  end if;
  if p.status <> 'pending' then
    raise exception 'This proposal was already answered or canceled.' using errcode = 'P0001';
  end if;

  if p_accept then
    -- One accept at a time, so two pairs can't both take overlapping slots.
    perform pg_advisory_xact_lock(hashtext('bil.preseason_schedule'));
    if pr.status = 'cancelled' then
      raise exception 'This preseason match was canceled.' using errcode = 'P0001';
    end if;
    if p.proposed_at < now() + interval '15 minutes' then
      raise exception 'That time has passed or is too close now. Decline it and propose a new one.' using errcode = 'P0001';
    end if;
    if pr.match_id is not null then
      select * into v_match from public.matches where id = pr.match_id;
      if v_match.status <> 'scheduled' then
        raise exception 'This match has started or finished, so its time can''t change.' using errcode = 'P0001';
      end if;
    end if;
    v_conflict := public.preseason_conflict(pr.season_id, p.proposed_at, pr.match_id);
    if v_conflict is not null then
      raise exception '% Decline this one and propose another.', v_conflict using errcode = 'P0001';
    end if;

    if pr.match_id is null then
      insert into public.matches (season_id, division_id, week, stage, home_team_id, away_team_id, default_at, scheduled_at, best_of)
      values (pr.season_id, public.preseason_division(pr.season_id, pr.home_team_id, pr.away_team_id), 0, 'preseason', pr.home_team_id, pr.away_team_id, p.proposed_at, p.proposed_at,
              (select regular_best_of from public.seasons where id = pr.season_id))
      returning id into v_id;
      update public.preseason_pairings set match_id = v_id, status = 'scheduled' where id = pr.id;
    else
      update public.matches set scheduled_at = p.proposed_at, default_at = p.proposed_at where id = pr.match_id;
    end if;
  end if;

  update public.preseason_proposals
     set status = case when p_accept then 'accepted' else 'declined' end::public.reschedule_status,
         responded_by = p_actor, responded_at = now()
   where id = p_proposal_id;
  perform public.enqueue_notification('preseason_proposal', jsonb_build_object('event', 'answered', 'proposal_id', p_proposal_id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_matches(p_season_id uuid, p_matches jsonb, p_replace boolean DEFAULT false)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_count int := 0;
  v_m jsonb;
  v_keys jsonb;
  v_blocked int;
  v_play_by timestamptz;
  v_stage public.match_stage;
  v_season public.seasons;
begin
  if not public.is_owner() then
    raise exception 'Admins only: only an Admin can build the schedule' using errcode = '42501';
  end if;
  select * into v_season from public.seasons where id = p_season_id;
  if not found then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_matches) <> 'array' or jsonb_array_length(p_matches) = 0 then
    raise exception 'No matches to save' using errcode = 'P0001';
  end if;

  -- The (division, stage, round) groups being written.
  select coalesce(jsonb_agg(distinct jsonb_build_object(
           'division_id', m ->> 'division_id',
           'stage', coalesce(m ->> 'stage', 'regular'),
           'playoff_round', m ->> 'playoff_round')), '[]'::jsonb)
    into v_keys
    from jsonb_array_elements(p_matches) m;

  -- Existing matches in those groups.
  select count(*) into v_blocked
    from public.matches x
    join jsonb_array_elements(v_keys) k
      on x.division_id is not distinct from (k ->> 'division_id')::uuid
     and x.stage::text = k ->> 'stage'
     and x.playoff_round is not distinct from (k ->> 'playoff_round')::smallint
   where x.season_id = p_season_id
     and (not p_replace or x.status not in ('scheduled', 'cancelled'));
  if v_blocked > 0 then
    if p_replace then
      raise exception 'Some of these matches have already started or finished, so the schedule can''t be replaced'
        using errcode = 'P0001';
    end if;
    raise exception 'A schedule already exists for this division. Use Replace to overwrite it.' using errcode = 'P0001';
  end if;

  if p_replace then
    delete from public.matches x
     using jsonb_array_elements(v_keys) k
     where x.season_id = p_season_id
       and x.division_id is not distinct from (k ->> 'division_id')::uuid
       and x.stage::text = k ->> 'stage'
       and x.playoff_round is not distinct from (k ->> 'playoff_round')::smallint;
  end if;

  for v_m in select * from jsonb_array_elements(p_matches) loop
    if not exists (
      select 1 from public.teams t
       where t.id in ((v_m ->> 'home_team_id')::uuid, (v_m ->> 'away_team_id')::uuid)
         and t.season_id = p_season_id and t.status = 'approved'
      having count(*) = 2
    ) then
      raise exception 'Every match needs two different approved teams from this season' using errcode = 'P0001';
    end if;
    -- Team-scheduled: no time yet; the deadline stands in for it until the teams agree.
    v_play_by := (v_m ->> 'play_by')::timestamptz;
    v_stage := coalesce(v_m ->> 'stage', 'regular')::public.match_stage;
    insert into public.matches (season_id, division_id, week, stage, playoff_round, home_team_id, away_team_id,
                                default_at, scheduled_at, time_tbd, play_by, schedule_by, best_of)
    values (
      p_season_id,
      (v_m ->> 'division_id')::uuid,
      (v_m ->> 'week')::smallint,
      v_stage,
      (v_m ->> 'playoff_round')::smallint,
      (v_m ->> 'home_team_id')::uuid,
      (v_m ->> 'away_team_id')::uuid,
      coalesce(v_play_by, (v_m ->> 'default_at')::timestamptz),
      coalesce(v_play_by, (v_m ->> 'default_at')::timestamptz),
      v_play_by is not null,
      v_play_by,
      case when v_stage = 'regular' then public.match_schedule_by(v_play_by, v_season.timezone) end,
      case when v_stage = 'playoff' then 3 else v_season.regular_best_of end
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- ---- The teams agree on a time ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.match_time_problem(p_match_id uuid, p_at timestamp with time zone, p_min_lead interval DEFAULT '01:00:00'::interval)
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
  v_label text;
begin
  select * into m from public.matches where id = p_match_id;
  if not found then
    return 'Match not found.';
  end if;
  select coalesce(timezone, 'America/New_York') into v_tz from public.seasons where id = m.season_id;
  if m.play_by is null and m.stage = 'playoff' then
    return 'The teams can''t pick a time for this playoff match: it''s played on the playoff night (rule 6.8).';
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
  if m.schedule_by is not null then
    if m.time_set_by_staff then
      return 'Staff set this match''s time, so only Staff can change it.';
    end if;
    if now() >= m.schedule_by then
      return format('The teams had until %s ET to agree on a time. Only Staff can set or move it now.',
                    to_char(m.schedule_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
    end if;
    if p_at < now() + interval '5 hours' then
      return 'A match time has to be at least 5 hours away.';
    end if;
    if p_at > m.play_by then
      return format('The match has to start by %s ET. Pick an earlier time.', to_char(m.play_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
    end if;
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
  -- Playoffs, rounds 1 and 2: play_by is the latest time two teams can agree on (6 PM on the playoff day).
  if m.stage = 'playoff' and p_at > m.play_by then
    return format('The latest start teams can agree on in the playoffs is %s ET. Pick an earlier time.',
                  to_char(m.play_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  if m.schedule_by is not null then
    select o.label into v_label from public.match_overlap(m.id, p_at) o;
    if found then
      return format('That''s too close to %s. League matches start at least 2 hours apart, in both divisions. Pick another time.', v_label);
    end if;
    return null;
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

CREATE OR REPLACE FUNCTION public.match_propose_time_as(p_actor uuid, p_match_id uuid, p_at timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_team uuid;
  v_problem text;
  v_old uuid[];
  v_x uuid;
  v_id uuid;
begin
  -- Times are handed out one at a time (the same lock as accepting one).
  perform pg_advisory_xact_lock(hashtext('bil.match_time'));
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  v_team := case
    when public.is_captain_of_for(p_actor, m.home_team_id) then m.home_team_id
    when public.is_captain_of_for(p_actor, m.away_team_id) then m.away_team_id
  end;
  if v_team is null then
    raise exception 'Only the captains and co-captains of these two teams can propose a time' using errcode = '42501';
  end if;
  p_at := date_trunc('minute', p_at);
  if not m.time_tbd and m.scheduled_at = p_at then
    raise exception 'That''s already the match time.' using errcode = 'P0001';
  end if;
  v_problem := public.match_time_problem(p_match_id, p_at);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;

  -- A new time replaces one still waiting: your own is withdrawn, the other team's counts as declined.
  with u as (
    update public.match_time_proposals
       set status = case when team_id = v_team then 'cancelled' else 'declined' end::public.reschedule_status,
           responded_by = p_actor, responded_at = now()
     where match_id = p_match_id and status = 'pending'
    returning id
  )
  select array_agg(id) into v_old from u;
  foreach v_x in array coalesce(v_old, '{}') loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'quiet', true));
  end loop;

  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at)
  values (p_match_id, v_team, p_actor, p_at)
  returning id into v_id;
  perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'proposed', 'proposal_id', v_id));
  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.match_respond_time_as(p_actor uuid, p_proposal_id uuid, p_accept boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.match_time_proposals;
  m public.matches;
  v_other uuid;
  v_problem text;
begin
  -- One accept at a time, so two matches can't take the same slot. Before any row lock: an accept
  -- also closes other matches' proposals, and two at once would wait on each other.
  perform pg_advisory_xact_lock(hashtext('bil.match_time'));
  select * into p from public.match_time_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'Proposal not found' using errcode = 'P0002';
  end if;
  select * into m from public.matches where id = p.match_id for update;
  v_other := case when p.team_id = m.home_team_id then m.away_team_id else m.home_team_id end;
  if not public.is_captain_of_for(p_actor, v_other) then
    if public.is_captain_of_for(p_actor, p.team_id) then
      raise exception 'The other team''s captain or co-captain has to answer. You can withdraw your proposal instead.' using errcode = '42501';
    end if;
    raise exception 'Only the other team''s captain or co-captain can answer' using errcode = '42501';
  end if;
  if p.status <> 'pending' then
    raise exception 'This proposal was already answered or withdrawn.' using errcode = 'P0001';
  end if;

  if p_accept then
    v_problem := public.match_time_problem(m.id, p.proposed_at, interval '15 minutes');
    if v_problem is not null then
      raise exception '% Decline this one and propose another.', v_problem using errcode = 'P0001';
    end if;
    perform set_config('hal.time_agreed', 'on', true);
    update public.matches set scheduled_at = p.proposed_at, time_tbd = false where id = m.id;
    perform set_config('hal.time_agreed', '', true);
  end if;

  update public.match_time_proposals
     set status = case when p_accept then 'accepted' else 'declined' end::public.reschedule_status,
         responded_by = p_actor, responded_at = now()
   where id = p_proposal_id;
  perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', p_proposal_id));
end;
$function$;

/** Any time that isn't the two teams' own agreement is a Staff time, and stays with Staff. */
CREATE OR REPLACE FUNCTION public.matches_time_set()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.time_tbd and new.time_tbd and new.scheduled_at is distinct from old.scheduled_at
     and coalesce(current_setting('hal.keep_tbd', true), '') <> 'on' then
    new.time_tbd := false;
  end if;
  if new.schedule_by is not null and not new.time_tbd and new.scheduled_at is distinct from old.scheduled_at then
    new.time_set_by_staff := coalesce(current_setting('hal.time_agreed', true), '') <> 'on';
  end if;
  return new;
end;
$function$;

create or replace function public.reschedule_team_scheduled_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
begin
  select * into m from public.matches where id = new.match_id;
  if m.schedule_by is not null and (m.time_set_by_staff or now() >= m.schedule_by) then
    raise exception 'Only Staff can change this match''s time now. Ask them if something outside your control got in the way.' using errcode = 'P0001';
  end if;
  if m.play_by is not null then
    raise exception 'The two teams set this match''s time. Propose a new time with /schedule or on the match page.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

CREATE OR REPLACE FUNCTION public.clear_clashing_proposals(p_match_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_ids uuid[];
  v_x uuid;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or m.time_tbd or m.status in ('cancelled', 'forfeit') then
    return 0;
  end if;
  with u as (
    update public.match_time_proposals p
       set status = 'expired', responded_at = now(), closed_reason = 'time_conflict', conflict_match_id = m.id
      from public.matches x
     where x.id = p.match_id
       and x.id <> m.id
       and p.status = 'pending'
       and case when x.schedule_by is not null then
             -- Every match of the season, 2 hours either side.
             x.season_id = m.season_id
             and p.proposed_at > m.scheduled_at - interval '2 hours'
             and p.proposed_at < m.scheduled_at + interval '2 hours'
           else
             (x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
             and p.proposed_at > m.scheduled_at - interval '1 hour'
             and p.proposed_at < m.scheduled_at + interval '1 hour'
           end
    returning p.id
  )
  select array_agg(id) into v_ids from u;
  foreach v_x in array coalesce(v_ids, '{}') loop
    perform public.enqueue_notification('match_time_proposal',
      jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'conflict', true));
  end loop;
  return coalesce(array_length(v_ids, 1), 0);
end;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_match_deadlines()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_ids uuid[];
  v_x uuid;
begin
  with u as (
    update public.match_time_proposals p
       set status = 'expired', responded_at = now(),
           closed_reason = case when m.schedule_by <= now() then 'deadline' end
      from public.matches m
     where m.id = p.match_id and p.status = 'pending'
       and (p.proposed_at < now() + case when m.schedule_by is null then interval '15 minutes' else interval '5 hours' end
            or m.schedule_by <= now())
    returning p.id
  )
  select array_agg(id) into v_ids from u;
  foreach v_x in array coalesce(v_ids, '{}') loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'quiet', true));
  end loop;
  return coalesce(array_length(v_ids, 1), 0);
end;
$function$;

drop function public.schedulable_matches_for(uuid);
CREATE FUNCTION public.schedulable_matches_for(p_actor uuid)
 RETURNS TABLE(match_id uuid, week smallint, stage match_stage, play_by timestamp with time zone, scheduled_at timestamp with time zone, time_tbd boolean, team_id uuid, opponent_tag text, opponent_name text, discord_match_channel_id text, schedule_by timestamp with time zone, time_set_by_staff boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select m.id, m.week, m.stage, m.play_by, m.scheduled_at, m.time_tbd, t.id,
         o.tag, o.name, m.discord_match_channel_id, m.schedule_by, m.time_set_by_staff
    from public.teams t
    join public.matches m on t.id in (m.home_team_id, m.away_team_id)
    join public.teams o on o.id = case when m.home_team_id = t.id then m.away_team_id else m.home_team_id end
   where public.is_captain_of_for(p_actor, t.id)
     and m.play_by is not null
     and m.status = 'scheduled'
     and m.play_by > now()
     and (m.time_tbd or m.scheduled_at > now() + interval '1 hour')
   order by m.play_by, m.id
   limit 25;
$function$;

revoke all on function public.schedulable_matches_for(uuid) from public, anon, authenticated;
grant execute on function public.schedulable_matches_for(uuid) to service_role;

-- ---- Availability poll: only times the teams can still agree on ---------------------------------
CREATE OR REPLACE FUNCTION public.availability_open(p_match_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
      from public.matches m
      join public.seasons s on s.id = m.season_id
     where m.id = p_match_id
       and s.availability_poll_enabled
       and m.stage = 'regular'
       and m.status = 'scheduled'
       and m.time_tbd
       and coalesce(m.schedule_by, m.play_by) >= now() + interval '1 hour'
       and (m.discord_match_channel_id is not null
            or now() >= date_trunc('week', m.play_by at time zone s.timezone) at time zone s.timezone)
  );
$function$;

CREATE OR REPLACE FUNCTION public.availability_slots(p_match_id uuid)
 RETURNS TABLE(day date, at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select d::date, (d + make_interval(hours => h)) at time zone s.timezone
    from public.matches m
    join public.seasons s on s.id = m.season_id
   cross join lateral generate_series(date_trunc('week', m.play_by at time zone s.timezone),
                                      date_trunc('day', m.play_by at time zone s.timezone), interval '1 day') d
   cross join generate_series(12, 23) h
   where m.id = p_match_id
     and (d + make_interval(hours => h)) at time zone s.timezone between now() + case when m.schedule_by is null then interval '1 hour' else interval '5 hours' end and m.play_by
   order by 2;
$function$;

-- ---- Staff --------------------------------------------------------------------------------------
/** What a Staff time would break, in words, for them to confirm. Empty for matches on the older rules. */
create function public.match_time_warnings(p_match_id uuid, p_at timestamptz)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_tz text;
  v_label text;
  v_out text[] := '{}';
begin
  select * into m from public.matches where id = p_match_id;
  if m.schedule_by is null then
    return v_out;
  end if;
  select timezone into v_tz from public.seasons where id = m.season_id;
  select o.label into v_label from public.match_overlap(m.id, p_at) o;
  if found then
    v_out := v_out || format('Less than 2 hours from %s.', v_label);
  end if;
  if p_at < now() + interval '5 hours' then
    v_out := v_out || 'Less than 5 hours from now.'::text;
  end if;
  if p_at > m.play_by then
    v_out := v_out || format('After the week''s last start time (%s ET).', to_char(m.play_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  elsif p_at < date_trunc('week', m.play_by at time zone v_tz) at time zone v_tz then
    v_out := v_out || 'Before the match''s week.'::text;
  end if;
  return v_out;
end;
$$;

drop function public.admin_set_match_time(uuid, timestamptz, text);
CREATE FUNCTION public.admin_set_match_time(p_match_id uuid, p_at timestamp with time zone, p_reason text, p_override boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_label text;
  v_warnings text[];
begin
  perform pg_advisory_xact_lock(hashtext('bil.match_time'));
  m := public.desk_match_for_update(p_match_id, p_reason);
  if m.status not in ('scheduled', 'checkin_open', 'awaiting_reports') then
    raise exception 'This match is already % and can''t be moved', replace(m.status::text, '_', ' ') using errcode = 'P0001';
  end if;
  if exists (select 1 from public.report_submissions where match_id = p_match_id) then
    raise exception 'A captain already reported this match. Clear or set the result instead.' using errcode = 'P0001';
  end if;
  if p_at is null or p_at <= now() then
    raise exception 'Pick a time in the future' using errcode = 'P0001';
  end if;

  if m.schedule_by is not null then
    -- Nobody can play two matches at once: this one can't be confirmed away.
    select o.label into v_label from public.match_overlap(p_match_id, p_at, true) o;
    if found then
      raise exception 'One of these teams already plays %. Leave at least 2 hours between a team''s matches.', v_label using errcode = 'P0001';
    end if;
    v_warnings := public.match_time_warnings(p_match_id, p_at);
    if cardinality(v_warnings) > 0 and not coalesce(p_override, false) then
      raise exception '% Confirm it to set this time anyway.', array_to_string(v_warnings, ' ') using errcode = 'P0001';
    end if;
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform public.desk_close_pending(p_match_id);
  -- Check-ins and reminders belonged to the old time.
  delete from public.checkins where match_id = p_match_id;
  delete from public.bot_events
   where match_id = p_match_id and kind in ('reminder_24h', 'reminder_1h', 'checkin', 'checkin_missing', 'checkin_missing_admin', 'unreported_admin');
  update public.matches
     set scheduled_at = p_at, time_tbd = false, status = 'scheduled',
         time_set_by_staff = schedule_by is not null,
         default_at = case when play_by is null then p_at else default_at end
   where id = p_match_id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('time_set', p_match_id,
    jsonb_build_object('scheduled_at', case when m.time_tbd then null else m.scheduled_at end),
    jsonb_strip_nulls(jsonb_build_object('scheduled_at', p_at, 'reason', btrim(p_reason),
                                         'override', nullif(array_to_string(v_warnings, ' '), ''))));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'time_set', 'at', p_at, 'moved', not m.time_tbd, 'reason', btrim(p_reason)));
end;
$function$;

revoke all on function public.admin_set_match_time(uuid, timestamptz, text, boolean) from public, anon;
grant execute on function public.admin_set_match_time(uuid, timestamptz, text, boolean) to authenticated, service_role;

/** With schedule_by, "the deadline" is when the teams have to agree by; Sunday's last start stays put. */
CREATE OR REPLACE FUNCTION public.admin_extend_deadline(p_match_id uuid, p_play_by timestamp with time zone, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_old timestamptz;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  if m.play_by is null then
    raise exception 'This match has a fixed time, not a deadline. Set its time instead.' using errcode = 'P0001';
  end if;
  if m.status <> 'scheduled' then
    raise exception 'This match is already % and its deadline can''t change', replace(m.status::text, '_', ' ') using errcode = 'P0001';
  end if;
  v_old := coalesce(m.schedule_by, m.play_by);
  if m.schedule_by is not null and not m.time_tbd then
    raise exception 'This match already has a time. Set a new time instead.' using errcode = 'P0001';
  end if;
  if m.schedule_by is not null and p_play_by > m.play_by - interval '5 hours' then
    raise exception 'The match has to start by % ET, and a time needs 5 hours'' notice. Pick an earlier deadline, or set the time yourself.',
      to_char(m.play_by at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM') using errcode = 'P0001';
  end if;
  if p_play_by is null or p_play_by <= v_old then
    raise exception 'The new deadline has to be later than the current one' using errcode = 'P0001';
  end if;
  if p_play_by < now() + interval '1 hour' then
    raise exception 'The new deadline has to be at least 1 hour away' using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform set_config('hal.keep_tbd', 'on', true);
  -- While no time is agreed, scheduled_at and default_at hold the deadline (placeholder).
  if m.schedule_by is not null then
    update public.matches set schedule_by = p_play_by where id = p_match_id;
  else
    update public.matches
       set play_by = p_play_by,
           scheduled_at = case when time_tbd then p_play_by else scheduled_at end,
           default_at = case when time_tbd then p_play_by else default_at end
     where id = p_match_id;
  end if;
  -- Deadline reminders count from the new deadline.
  delete from public.bot_events where match_id = p_match_id and (kind like 'sched_remind:%' or kind = 'needs_time_admin');
  perform set_config('hal.keep_tbd', '', true);
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('deadline_extended', p_match_id,
    jsonb_build_object('play_by', v_old),
    jsonb_build_object('play_by', p_play_by, 'reason', btrim(p_reason)));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'deadline_extended', 'play_by', p_play_by, 'agree', m.schedule_by is not null, 'reason', btrim(p_reason)));
end;
$function$;

CREATE OR REPLACE FUNCTION public.scheduling_desk(p_season_id uuid, p_week integer DEFAULT NULL::integer)
 RETURNS TABLE(match_id uuid, division_id uuid, division_name text, stage match_stage, playoff_round integer, week integer, status match_status, time_tbd boolean, scheduled_at timestamp with time zone, default_at timestamp with time zone, play_by timestamp with time zone, double_forfeit boolean, forfeit_team_id uuid, winner_team_id uuid, home_series integer, away_series integer, home_team_id uuid, home_name text, home_tag text, home_logo_url text, home_forfeits integer, away_team_id uuid, away_name text, away_tag text, away_logo_url text, away_forfeits integer, home_tried boolean, away_tried boolean, proposal_count integer, pending_proposal jsonb, predicted_outcome text, reschedule jsonb, discord_match_channel_id text, recused boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then
    raise exception 'Only Admin and Staff can open the scheduling desk' using errcode = '42501';
  end if;
  return query
  select m.id, m.division_id, d.name, m.stage, m.playoff_round::int, m.week::int,
         m.status, m.time_tbd, m.scheduled_at, m.default_at, m.play_by,
         m.double_forfeit, m.forfeit_team_id, m.winner_team_id, m.home_series::int, m.away_series::int,
         ht.id, ht.name, ht.tag, ht.logo_url, ht.forfeit_count::int,
         at.id, at.name, at.tag, at.logo_url, at.forfeit_count::int,
         coalesce(tf.home_tried, false), coalesce(tf.away_tried, false),
         (select count(*)::int from public.match_time_proposals p where p.match_id = m.id),
         (select jsonb_build_object('id', p.id, 'team_id', p.team_id, 'proposed_at', p.proposed_at, 'created_at', p.created_at,
                                    'by', coalesce(pr.discord_username, pr.activision_id))
            from public.match_time_proposals p
            left join public.profiles pr on pr.id = p.proposed_by
           where p.match_id = m.id and p.status = 'pending'
           order by p.created_at desc limit 1),
         case when m.time_tbd and m.play_by is not null and m.schedule_by is null and m.status = 'scheduled'
              then public.deadline_outcome(m.stage, coalesce(tf.home_tried, false), coalesce(tf.away_tried, false)) end,
         (select jsonb_build_object('id', r.id, 'team_id', r.requested_by_team_id, 'proposed_at', r.proposed_at,
                                    'status', r.status, 'created_at', r.created_at, 'responded_at', r.responded_at)
            from public.reschedule_requests r
           where r.match_id = m.id
           order by r.status = 'pending' desc, r.created_at desc limit 1),
         m.discord_match_channel_id,
         public.is_party_to_match(m.id) and not public.is_owner()
    from public.matches m
    join public.teams ht on ht.id = m.home_team_id
    join public.teams at on at.id = m.away_team_id
    left join public.divisions d on d.id = m.division_id
    left join lateral public.match_tried_flags(m.id) tf on true
   where m.season_id = p_season_id
     and m.stage in ('regular', 'playoff')
     and (p_week is null or m.week = p_week)
   order by m.week, coalesce(m.play_by, m.scheduled_at), m.scheduled_at, ht.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_week_start timestamptz := (date_trunc('week', now() at time zone 'America/New_York')) at time zone 'America/New_York';
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'open_mismatch_matches', (
      select count(distinct mm.match_id) from public.stat_mismatches s
        join public.match_maps mm on mm.id = s.match_map_id where s.resolved_at is null),
    'open_mismatch_fields', (select count(*) from public.stat_mismatches where resolved_at is null),
    'open_disputes', (select count(*) from public.disputes where status = 'open'),
    'pending_roster_requests', (
      select count(*) from public.roster_requests
       where status = 'pending' and (type <> 'emergency_sub' or player_confirmed_at is not null)),
    'pending_teams', (
      select count(*) from public.teams t join public.seasons s on s.id = t.season_id
       where t.status = 'pending' and s.status in ('signups', 'regular', 'playoffs')),
    'unreported_past_24h', (
      select count(*) from public.matches
       where status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')
         and not time_tbd
         and scheduled_at < now() - interval '24 hours'),
    'matches_this_week', (
      select count(*) from public.matches
       where scheduled_at >= v_week_start and scheduled_at < v_week_start + interval '7 days'),
    'needs_time', (
      select count(*) from public.matches
       where time_tbd and status = 'scheduled' and stage in ('regular', 'playoff')
         and play_by < v_week_start + interval '7 days'),
    'past_deadline', (
      select count(*) from public.matches
       where time_tbd and status = 'scheduled' and stage in ('regular', 'playoff') and coalesce(schedule_by, play_by) <= now()),
    'pending_imported_claims', (select count(*) from public.imported_player_claims where status = 'pending'),
    'week_start', v_week_start
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when p_action in ('integrity_cleared', 'integrity_restricted', 'integrity_lifted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'integrity_cleared' then 'reviewed ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player') || ': no action'
           when 'integrity_restricted' then 'restricted ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || ' from ' || coalesce((select s.name from public.seasons s where s.id::text = p_new ->> 'season_id'), 'the season')
             || coalesce(' and took them off ' || (select t.name from public.teams t where t.id::text = p_new ->> 'team_id'), '')
             || ' pending an Admin review of their placement'
           else 'lifted the integrity restriction on ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || coalesce(' and placed them in the ' || (p_new ->> 'division') || ' division', '')
         end
    when p_action = 'season_ended' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' ended ' || coalesce(p_new ->> 'name', (select s.name from public.seasons s where s.id::text = p_row_id), 'a season')
      || coalesce('. Champion: ' || (p_new ->> 'champion'), '')
      || case when coalesce((p_new ->> 'cancelled_matches')::int, 0) > 0
              then format(' (%s unplayed %s canceled)', p_new ->> 'cancelled_matches',
                          case when p_new ->> 'cancelled_matches' = '1' then 'match' else 'matches' end)
              else '' end
    when p_action = 'result_overridden' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' overrode the result of ' || public.audit_row_label('matches', p_row_id, null) || ': '
      || case when p_old ->> 'status' = 'forfeit' then 'forfeit'
              when p_old ->> 'home_series' is null or p_old ->> 'status' not in ('confirmed', 'disputed') then 'no result'
              else (p_old ->> 'home_series') || '–' || (p_old ->> 'away_series') end
      || ' → ' || (p_new ->> 'home_series') || '–' || (p_new ->> 'away_series')
      || coalesce(' (maps ' || nullif(p_new ->> 'maps', '') || ')', '')
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('leaderboard_hidden', 'leaderboard_unhidden') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'leaderboard_hidden' then ' hid ' else ' put back ' end
      || coalesce(p_new ->> 'name', p_old ->> 'name', 'a player')
      || case p_action when 'leaderboard_hidden' then ' from the leaderboards' else ' on the leaderboards' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('achievement_given', 'achievement_taken_back') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'achievement_given' then ' gave the achievement "' else ' took back the achievement "' end
      || coalesce(p_new ->> 'name', '?') || case p_action when 'achievement_given' then '" to ' else '" from ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
    when p_action in ('division_placed', 'division_unplaced') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'division_placed' then ' placed ' else ' took back the division placement of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = coalesce(p_new ->> 'user_id', p_old ->> 'user_id')), 'a player')
      || case p_action when 'division_placed' then ' in ' || coalesce(p_new ->> 'division', 'a division')
                       else coalesce(' (' || (p_old ->> 'division') || ')', '') end
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('rank_change_cleared', 'rank_change_reverted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'rank_change_cleared' then ' checked the rank change of ' else ' put back the old rank of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || case p_action when 'rank_change_cleared' then ' (' || public.rank_label(p_new ->> 'from_rank') || ' → '
                         || public.rank_label(p_new ->> 'to_rank') || '): no action'
                       else ': ' || public.rank_label(p_new ->> 'from_rank') || ' (they had changed it to '
                         || public.rank_label(p_new ->> 'to_rank') || ')' end
    when p_action in ('comment_removed', 'comment_restored') then
      public.role_label(coalesce(p_actor_role, 'admin')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'comment_removed' then ' removed a comment by ' else ' restored a comment by ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'author_id'), 'a player')
      || ' on ' || public.audit_row_label('matches', p_new ->> 'match_id', null)
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'team_banned' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' banned ' || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || ' from the league: ' || coalesce(p_new ->> 'players', '0') || ' players banned, '
      || coalesce(p_new ->> 'forfeits', '0') || ' unplayed matches forfeited. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action = 'team_overhauled' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' cleared the roster of ' || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || ' for an overhaul: ' || coalesce(p_new ->> 'released', '0')
      || case when p_new ->> 'released' = '1' then ' player' else ' players' end
      || ' released. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action in ('awards_prepared', 'awards_opened', 'award_nominee_added', 'award_nominee_removed', 'award_tie_decided') then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown') || case p_action
        when 'awards_prepared' then ' drew up the award nominees for ' || coalesce(p_new ->> 'season', 'a season')
        when 'awards_opened' then ' opened award voting for ' || coalesce(p_new ->> 'season', 'a season')
        else case p_action when 'award_nominee_added' then ' nominated ' when 'award_nominee_removed' then ' removed the nomination of '
             else ' broke a tie in favor of ' end || coalesce(p_new ->> 'player', 'a player')
             || ' for ' || coalesce(p_new ->> 'award', 'an award') || ' (' || coalesce(p_new ->> 'season', 'a season')
             || '). Reason: ' || coalesce(p_new ->> 'reason', '') end
    when p_action = 'veto_order_saved' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' changed the map veto for '
      || case p_row_id when 'bo3_regular' then 'best-of-3 matches' when 'bo3_quarterfinal' then 'the quarterfinals'
           when 'bo5' then 'best-of-5 matches' else 'best-of-7 matches' end
      || case when p_old ->> 'seconds' <> p_new ->> 'seconds' then ' (time per turn: ' || (p_old ->> 'seconds') || ' → ' || (p_new ->> 'seconds') || ' seconds)' else '' end
    when p_action in ('veto_start', 'veto_pause', 'veto_resume', 'veto_reset', 'veto_override', 'veto_complete') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'veto_start' then ' started' when 'veto_pause' then ' paused' when 'veto_resume' then ' resumed'
           when 'veto_reset' then ' restarted' when 'veto_complete' then ' finished' else ' changed' end
      || ' the map veto of ' || public.audit_row_label('matches', p_row_id, null)
      || case when p_action <> 'veto_override' then ''
           when p_new ->> 'step' = 'side' then ': side on map ' || coalesce(p_new ->> 'map_number', '?') || ', Team ' || coalesce(p_old ->> 'value', '?') || ' → Team ' || coalesce(p_new ->> 'value', '?')
           else ': ' || coalesce('map ' || (p_new ->> 'map_number'), 'a ban in ' || (p_new ->> 'mode'), 'a map') || ', ' || coalesce(p_old ->> 'value', '?') || ' → ' || coalesce(p_new ->> 'value', '?') end
      || '. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action in ('application_returned', 'approved_without_application') then
      public.role_label(coalesce(p_actor_role, 'admin')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'application_returned' then ' asked for more on the application of ' else ' approved ' end
      || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || case p_action when 'approved_without_application' then ' without an application. Reason: ' || coalesce(p_new ->> 'reason', '') else '' end
    when p_action = 'csv_import' then
      format('HSL bot imported %s from the old site: %s teams, %s players, %s matches, %s stat lines',
             coalesce((select s.name from public.seasons s where s.id::text = p_row_id), 'a season'),
             coalesce(p_new ->> 'teams', '0'), coalesce(p_new ->> 'players', '0'),
             coalesce(p_new ->> 'matches', '0'), coalesce(p_new ->> 'stats', '0'))
    when p_action = 'imported_player_linked' then
      case when p_actor_role = 'system' then 'HSL bot' else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end
      || ' linked imported player '
      || coalesce((select ip.name from public.imported_players ip where ip.id::text = p_row_id), 'a player')
      || ' to ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'an account')
      || case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)'
                when p_new ->> 'how' = 'claim' then ' (approved their claim' || coalesce(': ' || (p_new ->> 'reason'), '') || ')'
                else '' end
    when p_action = 'imported_claim_denied' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' denied the claim of ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || ' to imported player ' || coalesce(p_new ->> 'name', 'a player')
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'imported_players_merged' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' merged imported player ' || coalesce(p_old ->> 'name', '?') || ' into ' || coalesce(p_new ->> 'name', '?')
    when p_action = 'imported_player_removed' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' removed imported player ' || coalesce(p_old ->> 'name', '?')
      || ' from the roster of ' || coalesce(p_old ->> 'team', 'a team')
    when p_action = 'captain_set' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' made ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'captain_id'), 'a player')
      || ' captain of ' || coalesce((select t.name from public.teams t where t.id::text = p_row_id), 'a team')
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('stats_saved', 'stats_cleared') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'stats_saved' then 'entered player stats for' else 'cleared the player stats of' end,
        public.audit_row_label('matches', p_row_id, null))
      || case when p_action = 'stats_saved'
              then format(' (%s %s, %s player lines)', p_new ->> 'maps', case when p_new ->> 'maps' = '1' then 'map' else 'maps' end, p_new ->> 'lines')
              else '' end
    when p_action in ('match_uncounted', 'match_counted') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'match_uncounted' then ' stopped counting ' else ' counted ' end
      || public.audit_row_label('matches', p_row_id, null)
      || case p_action when 'match_uncounted' then ' in standings and stats' else ' in standings and stats again' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('time_set', 'deadline_extended', 'forfeit_set') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'time_set' then
             'set the time of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'scheduled_at')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
             || coalesce(', confirming a warning: ' || rtrim(p_new ->> 'override', '.'), '')
           when 'deadline_extended' then
             'extended the deadline of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'play_by')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           else
             case p_new ->> 'side'
               when 'both' then 'recorded a double forfeit in '
               else 'recorded a forfeit by ' || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'forfeit_team_id'), 'a team') || ' in '
             end || public.audit_row_label('matches', p_row_id, null)
         end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'HSL bot'
                else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
           case p_action when 'insert' then 'added' when 'update' then 'changed' when 'delete' then 'removed'
                else p_action end,
           public.audit_row_label(p_table, p_row_id, coalesce(p_new, p_old)))
         || case when p_action = 'update' then
              ': ' || (
                select string_agg(
                         format('%s %s → %s', replace(k, '_', ' '),
                                coalesce(p_old ->> k, '—'), coalesce(p_new ->> k, '—')),
                         ', ' order by k)
                  from jsonb_object_keys(coalesce(p_new, '{}'::jsonb)) k
              )
            else '' end
  end;
$function$;

revoke all on function public.match_schedule_by(timestamptz, text) from public, anon, authenticated;
revoke all on function public.match_overlap(uuid, timestamptz, boolean) from public, anon, authenticated;
revoke all on function public.match_time_warnings(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.match_schedule_by(timestamptz, text) to service_role;
grant execute on function public.match_overlap(uuid, timestamptz, boolean) to service_role;
grant execute on function public.match_time_warnings(uuid, timestamptz) to service_role;
