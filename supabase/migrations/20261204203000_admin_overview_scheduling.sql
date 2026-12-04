-- Admin → Scheduling: the Overview tile "Needs a time / past deadline" and the sidebar count.
-- needs_time = team-scheduled matches still without an agreed time whose deadline falls in the
-- current league week or earlier (their matchup channels are open); past_deadline = those whose
-- deadline has already passed (enforce_match_deadlines settles them within 5 minutes).
create or replace function public.admin_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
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
       where time_tbd and status = 'scheduled' and stage in ('regular', 'playoff') and play_by <= now()),
    'week_start', v_week_start
  );
end;
$$;
