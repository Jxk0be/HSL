-- A broadcast stays live until its caster presses "End broadcast"; a forgotten one kept the site's
-- LIVE banner up for hours after the match. pg_cron ends any broadcast live for 4+ hours, or on a
-- forfeited/canceled match, like set_broadcast(match, false): the link stays as the replay link.
create function public.end_stale_broadcasts()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_n integer := 0;
begin
  for v_id in
    update public.matches
       set broadcast_live = false
     where broadcast_live
       and (coalesce(broadcast_started_at, scheduled_at) < now() - interval '4 hours'
            or status in ('forfeit', 'cancelled'))
    returning id
  loop
    perform public.enqueue_notification('broadcast_ended', jsonb_build_object('match_id', v_id, 'auto', true));
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;
revoke all on function public.end_stale_broadcasts() from public, anon, authenticated;

select cron.schedule('hal-end-stale-broadcasts', '*/15 * * * *', 'select public.end_stale_broadcasts()');
