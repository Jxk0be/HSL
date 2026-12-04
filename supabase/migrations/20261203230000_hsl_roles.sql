-- HSL roles (build step 4): Admin / Staff / Caster labels over the stored staff_roles values.
-- staff_roles keeps owner / admin / caster. Labels: owner = Admin, admin = Staff, caster = Caster.
-- Admin (owner) does everything; Staff (admin) does everything except seasons, season settings,
-- divisions, user roles and Discord/app settings. The permission audit (see CLAUDE.md, Roles) found
-- one gap, fixed here: Staff could toggle the automatic announcements (announcement_settings).
--
-- 1. role_label(role): the label used by the audit feed (mirrors apps/web/src/lib/roles.ts).
-- 2. audit_summary / audit_row_label: "Staff jake changed …", "Admin role for …". actor_role values stay.
-- 3. announcement_settings: only Admins toggle automatic posts (Staff can still read and post now).
-- 4. staff_roles_guard: same rule (at least one owner row), message uses the label.

create or replace function public.role_label(p_role text)
 returns text
 language sql
 immutable
 set search_path to ''
as $function$
  select case p_role
           when 'owner' then 'Admin'
           when 'admin' then 'Staff'
           when 'caster' then 'Caster'
           when 'system' then 'HSL bot'
           else initcap(coalesce(p_role, 'staff'))
         end;
$function$;

comment on function public.role_label(text) is
  'Display label for a staff_roles value: owner = Admin, admin = Staff, caster = Caster. Mirrors apps/web/src/lib/roles.ts.';

create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 returns text
 language sql
 stable security definer
 set search_path to ''
as $function$
  select case
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'HSL bot'
                else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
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

-- audit_row_label: only the staff_roles branch changes (role label).
create or replace function public.audit_row_label(p_table text, p_row_id text, p_data jsonb)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid := public.try_uuid(p_row_id);
  v_label text;
  v_user uuid;
begin
  case p_table
    when 'matches' then
      select format('match %s vs %s (week %s)', ht.tag, at.tag, m.week) into v_label
        from public.matches m
        join public.teams ht on ht.id = m.home_team_id
        join public.teams at on at.id = m.away_team_id
       where m.id = v_id;
    when 'match_maps' then
      select format('map %s of %s vs %s (week %s)', mm.map_number, ht.tag, at.tag, m.week) into v_label
        from public.match_maps mm
        join public.matches m on m.id = mm.match_id
        join public.teams ht on ht.id = m.home_team_id
        join public.teams at on at.id = m.away_team_id
       where mm.id = v_id;
    when 'teams' then
      select format('team %s [%s]', t.name, t.tag) into v_label from public.teams t where t.id = v_id;
      v_label := coalesce(v_label, 'team ' || (p_data ->> 'name'));
    when 'team_members' then
      select format('%s on %s', coalesce(p.discord_username, 'a player'), t.name) into v_label
        from public.team_members tm
        join public.teams t on t.id = tm.team_id
        left join public.profiles p on p.id = tm.user_id
       where tm.id = v_id;
      v_label := coalesce(v_label, 'a roster spot');
    when 'team_invites' then
      select format('invite for %s to %s', coalesce(p.discord_username, 'a player'), t.name) into v_label
        from public.team_invites i
        join public.teams t on t.id = i.team_id
        left join public.profiles p on p.id = i.user_id
       where i.id = v_id;
    when 'staff_roles' then
      v_user := public.try_uuid(split_part(p_row_id, ':', 1));
      select format('%s role for %s', public.role_label(split_part(p_row_id, ':', 2)), coalesce(p.discord_username, 'a user'))
        into v_label from public.profiles p where p.id = v_user;
      v_label := coalesce(v_label, public.role_label(split_part(p_row_id, ':', 2)) || ' role');
    when 'seasons' then
      select 'season ' || s.name into v_label from public.seasons s where s.id = v_id;
    when 'divisions' then
      select 'division ' || d.name into v_label from public.divisions d where d.id = v_id;
    when 'game_modes' then
      select 'mode ' || g.name into v_label from public.game_modes g where g.id = v_id;
    when 'maps' then
      select 'map ' || mp.name into v_label from public.maps mp where mp.id = v_id;
    when 'map_modes' then
      select format('map pool entry %s / %s', mp.name, g.name) into v_label
        from public.maps mp, public.game_modes g
       where mp.id = public.try_uuid(split_part(p_row_id, ':', 1))
         and g.id = public.try_uuid(split_part(p_row_id, ':', 2));
    when 'penalties' then
      v_label := 'penalty' || coalesce(' (' || (p_data ->> 'type') || ')', '');
    when 'app_settings' then
      v_label := 'setting ' || p_row_id;
    else
      null;
  end case;

  return coalesce(
    v_label,
    coalesce(p_data ->> 'name', replace(regexp_replace(p_table, 's$', ''), '_', ' ') || ' ' || left(coalesce(p_row_id, ''), 8))
  );
end;
$function$;

drop policy "admins toggle announcements" on public.announcement_settings;
create policy "owner toggles announcements" on public.announcement_settings
  for update to authenticated using ((select public.is_owner())) with check ((select public.is_owner()));

create or replace function public.staff_roles_guard()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
begin
  if old.role = 'owner' and (select count(*) from public.staff_roles where role = 'owner') <= 1 then
    raise exception 'The league needs at least one Admin' using errcode = 'P0001';
  end if;
  return old;
end;
$function$;
