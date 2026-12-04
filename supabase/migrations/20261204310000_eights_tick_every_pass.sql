-- 8s: the queue post in #lf-8s is kept the newest message in the channel. The bot is serverless
-- (no gateway), so it can't see chat as it happens: eights_tick (pg_cron, every 15 seconds) now
-- always calls discord-sync ('eights_tick'), which also redraws matches whose vote or draft pick
-- ran out (match_ids, may be empty) and reposts the queue post under any newer message.
create or replace function public.eights_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_url text;
  v_secret text;
begin
  v_ids := public.eights_advance_due();
  -- Nothing to keep at the bottom without an 8s channel.
  if not exists (
    select 1 from public.app_settings where key = 'discord_channels' and coalesce(value ->> 'eights', '') <> ''
  ) and cardinality(v_ids) = 0 then
    return;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'discord_sync_url' limit 1;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'discord_sync_secret' limit 1;
  if v_url is null or v_secret is null then
    return;
  end if;
  perform net.http_post(
    url := v_url,
    body := jsonb_build_object('action', 'eights_tick', 'match_ids', to_jsonb(v_ids)),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-hal-sync-secret', v_secret),
    timeout_milliseconds := 10000
  );
end;
$$;

revoke execute on function public.eights_tick() from public, anon, authenticated;
grant execute on function public.eights_tick() to service_role;
