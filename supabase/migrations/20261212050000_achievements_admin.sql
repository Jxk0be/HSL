-- Control center → Achievements (docs/achievements-levels-plan.md, step 5).

-- How many players meet a goal today, before it's saved. Counts exactly like the real thing: it saves the
-- achievement, asks achievement_values(), then undoes the save (the error rolls the inner block back), so
-- the table's own checks apply too. 'manual' is always 0.
create function public.admin_preview_achievement(p_metric text, p_target numeric, p_mode_id uuid default null, p_season_id uuid default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_count integer;
begin
  if not public.is_admin() then
    raise exception 'Admins and Staff only' using errcode = '42501';
  end if;
  begin
    insert into public.achievements (name, description, metric, target, mode_id, season_id)
    values ('preview ' || left(gen_random_uuid()::text, 30), 'preview', p_metric, p_target, p_mode_id, p_season_id)
    returning id into v_id;
    select count(*) into v_count from public.achievement_values() v where v.achievement_id = v_id and v.value >= p_target;
    raise exception 'undo' using errcode = 'HSL02';
  exception when sqlstate 'HSL02' then null;
  end;
  return v_count;
end;
$$;
revoke execute on function public.admin_preview_achievement(text, numeric, uuid, uuid) from public, anon, authenticated;
grant execute on function public.admin_preview_achievement(text, numeric, uuid, uuid) to authenticated, service_role;

-- Storage only deletes files the person can also see, so without this a replaced image would stay forever.
create policy "achievements: admin reads" on storage.objects for select to authenticated
  using (bucket_id = 'achievements' and (select public.is_admin()));
