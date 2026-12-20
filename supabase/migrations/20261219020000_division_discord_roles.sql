-- Discord division roles (Season 2 plan, step 7): in a running season with 2+ divisions, everyone on an
-- approved team gets a role named after the team's division. The discord-sync Edge Function makes, renames,
-- gives and removes the roles; this migration stores the role id and tells it when something changed.
-- Season 1 has one division, so nothing changes for it.

-- Written by discord-sync only.
alter table public.divisions add column discord_role_id text;

-- The bot storing its own Discord ids isn't a league change, so it stays out of the public audit log. That was
-- the rule from the start (migration discord_sync); match_reporting dropped it by accident. Otherwise unchanged.
create or replace function public.audit_staff_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_role text;
  v_old jsonb;
  v_new jsonb;
  v_row jsonb;
  v_keys text[];
begin
  if coalesce(current_setting('hal.no_audit', true), '') = 'on' then
    return null;
  end if;

  if v_uid is null then
    v_role := 'system';            -- service role: the bot, Edge Functions, the SQL editor
  else
    select r.role::text into v_role
      from public.staff_roles r
     where r.user_id = v_uid
     order by case r.role when 'owner' then 1 when 'admin' then 2 else 3 end
     limit 1;
    if v_role is null then
      return null;                 -- captains and players are not audit-logged
    end if;
  end if;

  if tg_op in ('UPDATE', 'DELETE') then
    v_old := public.audit_strip(to_jsonb(old));
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_new := public.audit_strip(to_jsonb(new));
  end if;

  if tg_op = 'UPDATE' then
    select array_agg(k order by k) into v_keys
      from jsonb_object_keys(v_new) k
     where k not in ('updated_at', 'discord_role_id', 'discord_channel_id', 'discord_voice_channel_id',
                     'discord_message_id', 'discord_synced_at')
       and (v_old -> k) is distinct from (v_new -> k);
    if v_keys is null then
      return null;                 -- nothing visible changed
    end if;
    select jsonb_object_agg(k, v_old -> k), jsonb_object_agg(k, v_new -> k)
      into v_old, v_new
      from unnest(v_keys) k;
  end if;

  v_row := coalesce(to_jsonb(new), to_jsonb(old));
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (
    v_uid,
    v_role,
    lower(tg_op),
    tg_table_name,
    coalesce(
      v_row ->> 'id',
      v_row ->> 'key',
      case when v_row ? 'role' and v_row ? 'user_id' then (v_row ->> 'user_id') || ':' || (v_row ->> 'role') end,
      case when v_row ? 'map_id' and v_row ? 'mode_id' then (v_row ->> 'map_id') || ':' || (v_row ->> 'mode_id') end
    ),
    v_old,
    v_new
  );
  return null;
end;
$$;

-- A division added, renamed or deleted in a running season. A deleted one sends its role along, since the row
-- that knew about it is gone.
create function public.discord_sync_divisions_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_season uuid := case when tg_op = 'DELETE' then old.season_id else new.season_id end;
  v_removed text := case when tg_op = 'DELETE' then old.discord_role_id end;
begin
  if v_removed is null
     and not exists (select 1 from public.seasons s where s.id = v_season and s.status in ('signups', 'regular', 'playoffs')) then
    return null;
  end if;
  perform public.discord_sync_enqueue('divisions_sync', jsonb_build_object('removed_role_id', v_removed));
  return null;
end;
$$;
revoke all on function public.discord_sync_divisions_trigger() from public, anon, authenticated;

create trigger discord_sync_added after insert or delete on public.divisions
  for each row execute function public.discord_sync_divisions_trigger();
create trigger discord_sync_renamed after update of name on public.divisions
  for each row when (new.name is distinct from old.name)
  execute function public.discord_sync_divisions_trigger();

-- Same as before (migration csv_import), plus: an approved team moved to another division is synced, so its
-- players swap division roles.
create or replace function public.discord_sync_teams_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    perform public.discord_sync_enqueue('team_removed', jsonb_build_object(
      'team_id', old.id, 'role_id', old.discord_role_id, 'channel_id', old.discord_channel_id,
      'voice_channel_id', old.discord_voice_channel_id));
    return old;
  end if;
  -- Ignore writes that only store Discord ids (the sync function's own updates).
  if tg_op = 'UPDATE'
     and new.status is not distinct from old.status
     and new.name is not distinct from old.name
     and new.tag is not distinct from old.tag
     and new.captain_id is not distinct from old.captain_id
     and new.co_captain_id is not distinct from old.co_captain_id
     and (new.division_id is not distinct from old.division_id or new.status <> 'approved') then
    return new;
  end if;
  perform public.discord_sync_enqueue('team_sync', jsonb_build_object('team_id', new.id));
  if tg_op = 'UPDATE' and old.captain_id is not null and new.captain_id is distinct from old.captain_id then
    perform public.discord_sync_enqueue('user_sync', jsonb_build_object('user_id', old.captain_id));
  end if;
  if tg_op = 'UPDATE' and old.co_captain_id is not null and new.co_captain_id is distinct from old.co_captain_id then
    perform public.discord_sync_enqueue('user_sync', jsonb_build_object('user_id', old.co_captain_id));
  end if;
  return new;
end;
$$;
