-- The bot is serverless (no gateway), so it never hears that someone joined the Discord server.
-- Every 2 minutes, re-run the role sync for linked users who weren't in the server at their last
-- check (or were never checked). discord-sync records the result in discord_presence and, once
-- they are in, gives them every role they should have (team, captain, free agent, staff), which
-- also opens their team channels. Rostered players in the running season go first.
create function public.discord_presence_sweep(p_limit integer default 10)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_count integer := 0;
begin
  for v_user in
    select p.id
    from public.profiles p
    left join public.discord_presence dp on dp.user_id = p.id
    where p.discord_id is not null
      and (dp.user_id is null or (not dp.in_server and dp.checked_at < now() - interval '2 minutes'))
    order by
      exists (
        select 1
        from public.team_members tm
        join public.teams t on t.id = tm.team_id
        join public.seasons s on s.id = t.season_id
        where tm.user_id = p.id
          and tm.left_at is null
          and t.status <> 'removed'
          and s.status in ('signups', 'regular', 'playoffs')
      ) desc,
      dp.checked_at asc nulls first
    limit greatest(1, least(p_limit, 50))
  loop
    perform public.discord_sync_enqueue('user_sync', jsonb_build_object('user_id', v_user));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
revoke execute on function public.discord_presence_sweep(integer) from public, anon, authenticated;
grant execute on function public.discord_presence_sweep(integer) to service_role;

select cron.schedule('bil-discord-presence-sweep', '*/2 * * * *', 'select public.discord_presence_sweep()');
