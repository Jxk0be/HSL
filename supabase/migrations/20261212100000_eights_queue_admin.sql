-- Admin and Staff control the 8s queue from the site: see who's in it, take one player out, or clear it.
-- Only eights_queue is touched, so a match that has started (voting on) can't be changed here.
-- The bot redraws the queue post in #lf-8s on its next eights_tick (within about 15 seconds).

create or replace function public.admin_eights_queue()
returns table (user_id uuid, name text, joined_at timestamptz)
language plpgsql
stable security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  return query
    select q.user_id, coalesce(p.discord_username, p.activision_id, 'Player'), q.joined_at
      from public.eights_queue q
      join public.profiles p on p.id = q.user_id
     where q.joined_at > now() - interval '2 hours'
     order by q.joined_at, q.user_id;
end;
$$;

create or replace function public.admin_eights_remove_from_queue(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  -- Same lock as eights_join: the player is either still queued or already in a match, never both.
  perform pg_advisory_xact_lock(hashtext('eights_queue'));
  delete from public.eights_queue q where q.user_id = p_user_id;
  if not found then
    raise exception 'That player isn''t in the queue anymore.' using errcode = 'P0001';
  end if;
  select coalesce(p.activision_id, 'a player') into v_name from public.profiles p where p.id = p_user_id;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'delete', 'eights_queue', p_user_id::text,
          jsonb_build_object('name', v_name || ' from the 8s queue'));
end;
$$;

-- Returns how many players were taken out.
create or replace function public.admin_eights_clear_queue()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('eights_queue'));
  -- Spots past 2 hours are already off the queue everywhere, so they go but don't count.
  with d as (delete from public.eights_queue q where true returning q.joined_at)
  select count(*) filter (where d.joined_at > now() - interval '2 hours') into v_count from d;
  if v_count = 0 then
    raise exception 'The queue is already empty.' using errcode = 'P0001';
  end if;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'cleared', 'eights_queue', 'all',
          jsonb_build_object('name', format('the 8s queue (%s %s)', v_count, case when v_count = 1 then 'player' else 'players' end),
                             'players', v_count));
  return v_count;
end;
$$;

revoke all on function public.admin_eights_queue() from public, anon;
revoke all on function public.admin_eights_remove_from_queue(uuid) from public, anon;
revoke all on function public.admin_eights_clear_queue() from public, anon;
grant execute on function public.admin_eights_queue() to authenticated, service_role;
grant execute on function public.admin_eights_remove_from_queue(uuid) to authenticated, service_role;
grant execute on function public.admin_eights_clear_queue() to authenticated, service_role;
