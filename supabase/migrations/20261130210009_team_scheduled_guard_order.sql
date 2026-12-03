-- Same-timing triggers fire in name order: these "no time agreed yet" guards must run before the
-- older *_guard triggers, so a team-scheduled match without a time gets the right message.
alter trigger checkins_time_agreed on public.checkins rename to checkins_agreed_time;
alter trigger report_submissions_time_agreed on public.report_submissions rename to report_submissions_agreed_time;
alter trigger reschedule_requests_team_scheduled on public.reschedule_requests rename to reschedule_requests_block_team_scheduled;
