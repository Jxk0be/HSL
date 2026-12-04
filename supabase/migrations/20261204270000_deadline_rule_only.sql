-- The Sunday 7 PM ET deadline (rule 6) stays a written rule only (owner decision, Dec 4, 2026):
--  * enforce_match_deadlines() no longer forfeits anything. It only expires proposals that are
--    about to pass. Staff record forfeits by hand on the Scheduling desk.
--  * Teams may propose, and staff may set, a time after the deadline (still not before the
--    deadline's league week, still 1h+ away and 2h from the team's other matches).

create or replace function public.match_time_problem(p_match_id uuid, p_at timestamptz, p_min_lead interval default interval '1 hour')
returns text
language plpgsql
stable
security definer
set search_path = ''
as $function$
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
  -- Each team needs 2 hours between its own matches.
  select x.scheduled_at, h.tag as home_tag, a.tag as away_tag into v_clash
    from public.matches x
    join public.teams h on h.id = x.home_team_id
    join public.teams a on a.id = x.away_team_id
   where x.id <> m.id
     and x.status <> 'cancelled'
     and not x.time_tbd
     and (x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
     and x.scheduled_at > p_at - interval '2 hours'
     and x.scheduled_at < p_at + interval '2 hours'
   order by x.scheduled_at
   limit 1;
  if found then
    return format('That''s within 2 hours of %s vs %s at %s ET. Leave at least 2 hours between a team''s matches.',
                  v_clash.home_tag, v_clash.away_tag, to_char(v_clash.scheduled_at at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  return null;
end;
$function$;

create or replace function public.admin_set_match_time(p_match_id uuid, p_at timestamptz, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  m public.matches;
begin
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

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform public.desk_close_pending(p_match_id);
  -- Check-ins and reminders belonged to the old time.
  delete from public.checkins where match_id = p_match_id;
  delete from public.bot_events
   where match_id = p_match_id and kind in ('reminder_24h', 'reminder_1h', 'checkin', 'checkin_missing', 'checkin_missing_admin', 'unreported_admin');
  update public.matches
     set scheduled_at = p_at, time_tbd = false, status = 'scheduled',
         default_at = case when play_by is null then p_at else default_at end
   where id = p_match_id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('time_set', p_match_id,
    jsonb_build_object('scheduled_at', case when m.time_tbd then null else m.scheduled_at end),
    jsonb_build_object('scheduled_at', p_at, 'reason', btrim(p_reason)));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'time_set', 'at', p_at, 'moved', not m.time_tbd, 'reason', btrim(p_reason)));
end;
$function$;

-- Still run by pg_cron bil-match-deadlines every 5 minutes: only expires proposals that are about
-- to pass. Returns how many proposals expired.
create or replace function public.enforce_match_deadlines()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_ids uuid[];
  v_x uuid;
begin
  with u as (
    update public.match_time_proposals
       set status = 'expired', responded_at = now()
     where status = 'pending' and proposed_at < now() + interval '15 minutes'
    returning id
  )
  select array_agg(id) into v_ids from u;
  foreach v_x in array coalesce(v_ids, '{}') loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'quiet', true));
  end loop;
  return coalesce(array_length(v_ids, 1), 0);
end;
$function$;
