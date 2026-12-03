-- Admin → Content → Players: remove a site account, and kick someone from the Discord server.
-- Both are admin-only, written to the public audit log, and refused for yourself, other staff
-- and players on a team you're on (recusal, like every other staff action).

-- Why the caller can't act on this account, or null when they can.
create function public.account_action_block(p_user uuid)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_team text;
begin
  if not public.is_admin() then
    return 'Only admins can do this.';
  end if;
  if p_user = (select auth.uid()) then
    return 'You can''t do this to your own account.';
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    return 'That account doesn''t exist.';
  end if;
  if exists (select 1 from public.staff_roles where user_id = p_user) then
    return 'They have a staff role. The owner has to remove it on Admin → Roles first.';
  end if;
  select t.name into v_team
    from public.team_members tm
    join public.teams t on t.id = tm.team_id
   where tm.user_id = p_user and tm.left_at is null and not public.can_staff_team(tm.team_id)
   limit 1;
  if v_team is not null then
    return format('Recused: they play on %s, your team. Another admin has to do this.', v_team);
  end if;
  return null;
end;
$$;
revoke execute on function public.account_action_block(uuid) from public, anon;
grant execute on function public.account_action_block(uuid) to authenticated;

-- What league history the account has (deleting it would erase or break these), or null.
create function public.account_history(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(concat_ws(', ',
    case when exists (select 1 from public.player_map_stats where user_id = p_user) then 'match stats' end,
    case when exists (select 1 from public.report_submissions where submitted_by = p_user) then 'match reports' end,
    case when exists (select 1 from public.checkins where captain_id = p_user) then 'check-ins' end,
    case when exists (select 1 from public.disputes where opened_by = p_user)
           or exists (select 1 from public.dispute_evidence where added_by = p_user)
           or exists (select 1 from public.dispute_comments where author_id = p_user) then 'disputes' end,
    case when exists (select 1 from public.reschedule_requests where requested_by = p_user) then 'reschedule requests' end,
    case when exists (select 1 from public.roster_requests where requested_by = p_user) then 'emergency sub requests' end,
    case when exists (select 1 from public.penalties where issued_by = p_user) then 'penalties they issued' end,
    case when exists (select 1 from public.teams where captain_id = p_user) then 'a team they captain' end,
    case when exists (select 1 from public.eights_players where user_id = p_user) then '8s matches' end
  ), '');
$$;
revoke execute on function public.account_history(uuid) from public, anon, authenticated;

create function public.admin_remove_account(p_user uuid, p_kick boolean default false, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_block text := public.account_action_block(p_user);
  v_history text;
  v_profile public.profiles;
  v_team text;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if v_block is not null then
    raise exception '%', v_block using errcode = case when v_block like 'Only admins%' or v_block like 'Recused%' then '42501' else 'P0001' end;
  end if;
  select t.name into v_team from public.teams t where t.captain_id = p_user and t.status <> 'removed' limit 1;
  if v_team is not null then
    raise exception 'They captain %. Transfer the captaincy or delete the team first.', v_team using errcode = 'P0001';
  end if;
  v_history := public.account_history(p_user);
  if v_history is not null then
    raise exception 'They have league history (%), which deleting the account would erase. Ban them instead.', v_history
      using errcode = 'P0001';
  end if;

  select * into v_profile from public.profiles where id = p_user;

  -- Invites they sent as a past captain point at them without a cascade.
  delete from public.team_invites where invited_by = p_user;
  -- Deleting the login removes the profile and everything that cascades from it (roster spot,
  -- free agent post, invites to them, queue spots). They can sign up again with Discord later.
  perform set_config('hal.internal', 'on', true);
  delete from auth.users where id = p_user;
  perform set_config('hal.internal', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values ((select auth.uid()), case when public.is_owner() then 'owner' else 'admin' end, 'account_removed', 'profiles', p_user::text,
          jsonb_build_object('activision_id', v_profile.activision_id),
          jsonb_build_object('reason', v_reason, 'kicked_from_discord', p_kick and v_profile.discord_id is not null));

  if v_profile.discord_id is not null then
    if p_kick then
      perform public.discord_sync_enqueue('kick_member', jsonb_build_object('discord_id', v_profile.discord_id, 'reason', v_reason));
    else
      perform public.discord_sync_enqueue('user_removed', jsonb_build_object('discord_id', v_profile.discord_id));
    end if;
  end if;
  return jsonb_build_object('removed', true, 'kicked', p_kick and v_profile.discord_id is not null);
end;
$$;
revoke execute on function public.admin_remove_account(uuid, boolean, text) from public, anon;
grant execute on function public.admin_remove_account(uuid, boolean, text) to authenticated;

create function public.admin_kick_from_discord(p_user uuid, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_block text := public.account_action_block(p_user);
  v_profile public.profiles;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if v_block is not null then
    raise exception '%', v_block using errcode = case when v_block like 'Only admins%' or v_block like 'Recused%' then '42501' else 'P0001' end;
  end if;
  select * into v_profile from public.profiles where id = p_user;
  if v_profile.discord_id is null then
    raise exception 'This account has no linked Discord user.' using errcode = 'P0001';
  end if;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values ((select auth.uid()), case when public.is_owner() then 'owner' else 'admin' end, 'discord_kicked', 'profiles', p_user::text,
          jsonb_build_object('activision_id', v_profile.activision_id), jsonb_build_object('reason', v_reason));
  perform public.discord_sync_enqueue('kick_member', jsonb_build_object('discord_id', v_profile.discord_id, 'user_id', p_user, 'reason', v_reason));
end;
$$;
revoke execute on function public.admin_kick_from_discord(uuid, text) from public, anon;
grant execute on function public.admin_kick_from_discord(uuid, text) to authenticated;

-- Readable audit lines for the two new actions ("Admin jake removed the site account of X#123
-- (reason)"); everything else is summarized as before.
create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $function$
  select case
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        initcap(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'Blackhat bot'
                else initcap(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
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
