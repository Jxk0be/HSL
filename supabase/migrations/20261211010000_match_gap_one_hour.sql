-- Team-scheduled match times (owner decision, Dec 11, 2026):
--  * A team's own matches now need 1 hour between them (was 2). A Bo3 rarely runs 2 hours, and the
--    2-hour gap was blocking times like 7 PM and 8 PM on the same night.
--  * Race fix: a proposal can wait for an answer while another match of one of its teams gets a
--    time that clashes with it (NH v JKRZ proposed Fri 8 PM on Tue; NH v EVAP was agreed for 7 PM
--    on Thu, so the 8 PM one could no longer be accepted and just sat there). Now, whenever a
--    match gets an agreed (or moved) time, pending proposals on the teams' other matches that are
--    within 1 hour of it are closed (status 'expired', closed_reason 'time_conflict',
--    conflict_match_id = the match that took the slot) and the bot tells both teams in the matchup
--    channel to propose a new time.

alter table public.match_time_proposals
  add column closed_reason text check (closed_reason in ('time_conflict')),
  add column conflict_match_id uuid references public.matches (id) on delete set null;
create index match_time_proposals_conflict_match_idx on public.match_time_proposals (conflict_match_id);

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

-- Closes pending proposals that the given match's agreed time makes impossible. Internal.
create or replace function public.clear_clashing_proposals(p_match_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  m public.matches;
  v_ids uuid[];
  v_x uuid;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or m.time_tbd or m.status = 'cancelled' then
    return 0;
  end if;
  with u as (
    update public.match_time_proposals p
       set status = 'expired', responded_at = now(), closed_reason = 'time_conflict', conflict_match_id = m.id
      from public.matches x
     where x.id = p.match_id
       and x.id <> m.id
       and p.status = 'pending'
       and (x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
       and p.proposed_at > m.scheduled_at - interval '1 hour'
       and p.proposed_at < m.scheduled_at + interval '1 hour'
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

create or replace function public.matches_clear_clashing_proposals()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.time_tbd or new.status = 'cancelled' then
    return null;
  end if;
  if tg_op = 'UPDATE' and not old.time_tbd and old.scheduled_at = new.scheduled_at and old.status <> 'cancelled' then
    return null;
  end if;
  perform public.clear_clashing_proposals(new.id);
  return null;
end;
$function$;

create trigger matches_time_conflicts
  after insert or update of scheduled_at, time_tbd, status on public.matches
  for each row execute function public.matches_clear_clashing_proposals();

revoke all on function public.clear_clashing_proposals(uuid) from public, anon, authenticated;
revoke all on function public.matches_clear_clashing_proposals() from public, anon, authenticated;
grant execute on function public.clear_clashing_proposals(uuid) to service_role;
