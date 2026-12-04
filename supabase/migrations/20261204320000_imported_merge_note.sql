-- Merging imported players drops the "Maybe the same person as <name> …" warning about the player
-- merged away, so a handled pair no longer reads as still to review (Control center → Imported
-- players). The two notes already merged (cowboy27, JKRZ X HOZAY) are cleaned the same way.

-- A note is ' · '-separated parts; this removes the duplicate warning about p_name.
create function public.imported_note_without_flag(p_note text, p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select nullif(string_agg(part, ' · ' order by n), '')
    from unnest(string_to_array(coalesce(p_note, ''), ' · ')) with ordinality as t(part, n)
   where part <> ''
     and left(part, length('Maybe the same person as ' || p_name || ' ')) <> 'Maybe the same person as ' || p_name || ' ';
$$;
revoke all on function public.imported_note_without_flag(text, text) from public, anon, authenticated;

create or replace function public.admin_merge_imported_players(p_keep uuid, p_drop uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  k public.imported_players;
  d public.imported_players;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if p_keep = p_drop then
    raise exception 'Pick two different players' using errcode = 'P0001';
  end if;
  select * into k from public.imported_players where id = p_keep for update;
  select * into d from public.imported_players where id = p_drop for update;
  if k.id is null or d.id is null then
    raise exception 'Imported player not found' using errcode = 'P0001';
  end if;
  if (k.team_id is not null and not public.can_staff_team(k.team_id))
     or (d.team_id is not null and not public.can_staff_team(d.team_id)) then
    raise exception 'Recused: one of these players is on your team' using errcode = '42501';
  end if;
  if d.user_id is not null and d.user_id is distinct from k.user_id then
    raise exception 'The player you''re merging away is linked to an account: merge the other way round' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.imported_map_stats a join public.imported_map_stats b
               on a.match_id = b.match_id and a.map_number = b.map_number
              where a.imported_player_id = p_keep and b.imported_player_id = p_drop) then
    raise exception 'Both played the same map, so they can''t be the same person' using errcode = 'P0001';
  end if;

  perform set_config('hal.no_audit', 'on', true);
  update public.imported_map_stats set imported_player_id = p_keep where imported_player_id = p_drop;
  update public.import_keys set row_id = p_keep where row_id = p_drop and kind = 'player';
  update public.imported_players
     set activision_id = coalesce(k.activision_id, d.activision_id),
         discord_id = coalesce(k.discord_id, d.discord_id),
         team_id = coalesce(k.team_id, d.team_id),
         role = case when k.team_id is not null then k.role else d.role end,
         is_captain = k.is_captain or (k.team_id is null and d.is_captain),
         note = left(concat_ws(' · ', public.imported_note_without_flag(k.note, d.name), 'Merged with ' || d.name), 500)
   where id = p_keep;
  delete from public.imported_players where id = p_drop;
  perform set_config('hal.no_audit', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'imported_players_merged', 'imported_players', p_keep::text,
          jsonb_build_object('name', d.name), jsonb_build_object('name', k.name));
end;
$$;
revoke all on function public.admin_merge_imported_players(uuid, uuid) from public, anon;
grant execute on function public.admin_merge_imported_players(uuid, uuid) to authenticated;

-- Clean the notes of pairs merged before this change.
do $clean$
declare
  r record;
  v_note text;
  v_name text;
begin
  perform set_config('hal.no_audit', 'on', true);
  for r in select id, note from public.imported_players where note like '%Merged with %' loop
    v_note := r.note;
    for v_name in select trim(m[1]) from regexp_matches(r.note, 'Merged with ([^·]+)', 'g') as m loop
      v_note := public.imported_note_without_flag(v_note, v_name);
    end loop;
    if v_note is distinct from r.note then
      update public.imported_players set note = v_note where id = r.id;
    end if;
  end loop;
  perform set_config('hal.no_audit', '', true);
end
$clean$;
