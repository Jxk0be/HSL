-- Casters claim matches from Discord (#caster-claims), and both teams hear who casts their match.
-- One set of rules: the bot's claim_broadcast_as runs the site's claim_broadcast with the caster's
-- own claims, so permissions, recusal and the public audit log are the same on both sides.

CREATE OR REPLACE FUNCTION public.claim_broadcast(p_match_id uuid, p_claim boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
begin
  if not (public.is_caster() or public.is_admin()) then
    raise exception 'Only casters and admins can claim a broadcast' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if public.is_party_to_match(p_match_id) and not public.is_owner() then
    raise exception 'You cannot cast your own team''s match' using errcode = '42501';
  end if;
  if m.broadcast_live then
    raise exception 'This match is live; end the broadcast first' using errcode = 'P0001';
  end if;
  if p_claim then
    if m.broadcast_by is not null and m.broadcast_by <> (select auth.uid()) then
      raise exception 'Another caster already has this match' using errcode = 'P0001';
    end if;
    if m.status in ('confirmed', 'forfeit', 'cancelled') then
      raise exception 'This match is already over' using errcode = 'P0001';
    end if;
    update public.matches set broadcast_by = (select auth.uid()) where id = p_match_id;
  else
    if m.broadcast_by is distinct from (select auth.uid()) and not public.is_admin() then
      raise exception 'Only the caster who claimed it (or an admin) can release it' using errcode = '42501';
    end if;
    update public.matches set broadcast_by = null, broadcast_url = null where id = p_match_id;
  end if;
  -- Redraws the claim post and tells the matchup channel (the scheduler catches a missed one).
  perform public.discord_sync_enqueue('caster_changed', jsonb_build_object('match_id', p_match_id));
end;
$function$;

create function public.claim_broadcast_as(p_actor uuid, p_match_id uuid, p_claim boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prev text := current_setting('request.jwt.claims', true);
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_actor, 'role', 'authenticated')::text, true);
  perform public.claim_broadcast(p_match_id, p_claim);
  perform set_config('request.jwt.claims', coalesce(v_prev, ''), true);
end;
$$;
revoke execute on function public.claim_broadcast_as(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.claim_broadcast_as(uuid, uuid, boolean) to service_role;

-- Rule changes are posted in #rule-updates from now on (Admin → Discord can change it).
update public.app_settings
set value = value || '{"rule_updates": "1577393416231194624"}'::jsonb
where key = 'discord_channels' and coalesce(value ->> 'rule_updates', '') = '';

-- #caster-claims, made in the Staff category on Dec 22, 2026, so the bot doesn't make a second one.
update public.app_settings
set value = value || '{"caster_claims": "1585120956177973360"}'::jsonb
where key = 'discord_channels' and coalesce(value ->> 'caster_claims', '') = '';
