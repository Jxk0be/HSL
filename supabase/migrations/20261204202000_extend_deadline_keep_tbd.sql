-- Step 10 fix: extending a deadline moves the placeholder time of a match with no agreed time,
-- which matches_time_set used to read as "staff set the time". The transaction flag
-- hal.keep_tbd (set only by admin_extend_deadline) keeps it TBD.
create or replace function public.matches_time_set()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.time_tbd and new.time_tbd and new.scheduled_at is distinct from old.scheduled_at
     and coalesce(current_setting('hal.keep_tbd', true), '') <> 'on' then
    new.time_tbd := false;
  end if;
  return new;
end;
$$;

create or replace function public.admin_extend_deadline(p_match_id uuid, p_play_by timestamptz, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  if m.play_by is null then
    raise exception 'This match has a fixed time, not a deadline. Set its time instead.' using errcode = 'P0001';
  end if;
  if m.status <> 'scheduled' then
    raise exception 'This match is already % and its deadline can''t change', replace(m.status::text, '_', ' ') using errcode = 'P0001';
  end if;
  if p_play_by is null or p_play_by <= m.play_by then
    raise exception 'The new deadline has to be later than the current one' using errcode = 'P0001';
  end if;
  if p_play_by < now() + interval '1 hour' then
    raise exception 'The new deadline has to be at least 1 hour away' using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform set_config('hal.keep_tbd', 'on', true);
  -- While no time is agreed, scheduled_at and default_at hold the deadline (placeholder).
  update public.matches
     set play_by = p_play_by,
         scheduled_at = case when time_tbd then p_play_by else scheduled_at end,
         default_at = case when time_tbd then p_play_by else default_at end
   where id = p_match_id;
  -- Deadline reminders count from the new deadline.
  delete from public.bot_events where match_id = p_match_id and kind like 'sched_remind:%';
  perform set_config('hal.keep_tbd', '', true);
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  perform public.desk_audit('deadline_extended', p_match_id,
    jsonb_build_object('play_by', m.play_by),
    jsonb_build_object('play_by', p_play_by, 'reason', btrim(p_reason)));
  perform public.enqueue_notification('match_staff_action',
    jsonb_build_object('match_id', p_match_id, 'action', 'deadline_extended', 'play_by', p_play_by, 'reason', btrim(p_reason)));
end;
$$;
