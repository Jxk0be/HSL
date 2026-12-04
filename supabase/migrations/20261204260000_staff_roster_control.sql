-- Staff roster control (owner request, Dec 4, 2026).
-- 1. Approved teams can't be disbanded by their captain: the team and its record stay, so someone
--    can take it over later. (Admins can still delete a team from the Control center.)
-- 2. Admin/Staff (not on the team) can add any player, remove any player including the captain, and
--    pick the captain, at any time: their adds and drops don't use the team's roster changes, skip
--    the 24-hour wait and the roster lock. Roster size, role caps, bans and one team per season
--    still apply.
-- 3. A team can be left without a captain (Staff removed the captain and there was no co-captain);
--    Staff pick a new one on Control center -> Content -> Teams -> Roster.

alter table public.teams drop constraint if exists teams_captain_required;

create or replace function public.team_members_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_team public.teams;
  v_season public.seasons;
  v_active int;
  v_role_count int;
  v_role_cap int;
  v_counts_as_change boolean;
  v_is_join boolean;
  v_is_drop boolean;
  v_roster_rpc boolean := coalesce(current_setting('hal.roster_rpc', true), '') = 'on';
  v_team_delete boolean := coalesce(current_setting('hal.team_delete', true), '') = 'on';
  v_import_claim boolean := coalesce(current_setting('hal.import_claim', true), '') = 'on';
  -- Admin/Staff changing someone else's roster spot on a team they're not on: no roster-change
  -- count, no 24-hour wait, and they may remove the captain.
  v_staff boolean;
begin
  select * into v_team from public.teams where id = new.team_id;
  select * into v_season from public.seasons where id = v_team.season_id;
  new.season_id := v_team.season_id;

  v_is_join := tg_op = 'INSERT' and new.left_at is null;
  v_is_drop := tg_op = 'UPDATE' and old.left_at is null and new.left_at is not null;
  v_staff := (select auth.uid()) is not null and new.user_id <> (select auth.uid())
             and public.can_staff_team(new.team_id);

  if tg_op = 'UPDATE' then
    if new.team_id <> old.team_id or new.user_id <> old.user_id then
      raise exception 'Move players by dropping and re-adding them' using errcode = 'P0001';
    end if;
    if old.left_at is not null and new.left_at is null then
      raise exception 'Re-add a dropped player with a new invite' using errcode = 'P0001';
    end if;
    -- Direct updates by captains (non-staff) may only switch starter/sub; drops use the RPCs.
    if not public.is_internal() and not v_roster_rpc and not public.can_staff_team(new.team_id)
       and (new.left_at is distinct from old.left_at
            or new.is_emergency is distinct from old.is_emergency
            or new.emergency_match_id is distinct from old.emergency_match_id
            or new.joined_at is distinct from old.joined_at) then
      raise exception 'Use Remove player or Leave team to change the roster' using errcode = '42501';
    end if;
  end if;

  if v_is_drop then
    if new.user_id = v_team.captain_id and not v_team_delete then
      if not v_staff then
        raise exception 'Transfer the captaincy before the captain leaves' using errcode = 'P0001';
      end if;
      -- Staff removed the captain: the co-captain takes over, otherwise the team waits for
      -- Staff to pick a captain (Control center).
      perform set_config('hal.internal', 'on', true);
      update public.teams
         set captain_id = case when co_captain_id is not null and co_captain_id <> new.user_id then co_captain_id end,
             co_captain_id = null
       where id = v_team.id;
      perform set_config('hal.internal', '', true);
    elsif new.user_id = v_team.co_captain_id then
      perform set_config('hal.internal', 'on', true);
      update public.teams set co_captain_id = null where id = v_team.id;
      perform set_config('hal.internal', '', true);
    end if;
  end if;

  if v_is_join then
    if v_team.status = 'removed' then
      raise exception 'This team has been removed from the league' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.profiles p where p.id = new.user_id and p.banned_until > now()) then
      raise exception 'This player is banned' using errcode = 'P0001';
    end if;

    if new.is_emergency then
      if not exists (
        select 1 from public.matches m
         where m.id = new.emergency_match_id and new.team_id in (m.home_team_id, m.away_team_id)
      ) then
        raise exception 'An emergency sub must be tied to one of this team''s matches' using errcode = 'P0001';
      end if;
      if exists (
        select 1 from public.team_members tm
         where tm.season_id = new.season_id and tm.user_id = new.user_id
           and tm.left_at is null and not tm.is_emergency
      ) then
        raise exception 'Emergency subs must be free agents' using errcode = 'P0001';
      end if;
    else
      -- Unclaimed imported players hold their spots (the one being claimed is already marked).
      select count(*) into v_active
        from public.team_members tm
       where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency;
      if v_active + public.imported_spots(new.team_id) >= v_season.max_roster then
        raise exception 'Roster is full (max % players)', v_season.max_roster using errcode = 'P0001';
      end if;

      if exists (
        select 1 from public.team_members tm
         where tm.season_id = new.season_id and tm.user_id = new.user_id
           and tm.left_at is null and not tm.is_emergency
      ) then
        raise exception 'This player is already on a team this season' using errcode = 'P0001';
      end if;

      -- Rule 3.11: 1 day before joining (or creating) another team in the same division.
      if v_team.division_id is not null and not v_staff and exists (
        select 1
          from public.team_members tm
          join public.teams t on t.id = tm.team_id
         where tm.user_id = new.user_id
           and t.division_id = v_team.division_id
           and t.id <> v_team.id
           and t.status <> 'removed'
           and tm.left_at > now() - interval '1 day'
           and tm.left_at > timestamptz '2026-11-30 16:10:00+00'
      ) then
        raise exception 'A player who leaves or is dropped can''t join another team in the same division for 24 hours'
          using errcode = 'P0001';
      end if;
    end if;
  end if;

  -- Starter / sub caps, on joining or switching role.
  if not new.is_emergency and new.left_at is null
     and (v_is_join or (tg_op = 'UPDATE' and new.role is distinct from old.role)) then
    v_role_cap := case new.role when 'starter' then v_season.max_starters else v_season.max_subs end;
    select count(*) into v_role_count
      from public.team_members tm
     where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency
       and tm.role = new.role and tm.id <> new.id;
    if v_role_count + public.imported_spots(new.team_id, new.role) >= v_role_cap then
      raise exception '% spots are full (max %)',
        case new.role when 'starter' then 'Starter' else 'Sub' end, v_role_cap
        using errcode = 'P0001';
    end if;
  end if;

  -- Roster lock and roster-change limits (not for emergency spots, team deletions or an
  -- imported player taking the spot they already had).
  if (v_is_join or v_is_drop) and not new.is_emergency and not v_team_delete
     and not (v_is_join and v_import_claim) then
    if v_season.roster_lock_at is not null and now() >= v_season.roster_lock_at
       and not public.is_internal() and not public.can_staff_team(new.team_id)
       and coalesce(current_setting('hal.staff_approved', true), '') <> 'on' then
      raise exception 'Rosters are locked for this season' using errcode = 'P0001';
    end if;

    -- Building the roster before the season starts is free; adds/drops in season count.
    v_counts_as_change := v_season.status in ('regular', 'playoffs')
                          and not v_staff
                          and not (v_is_join and new.user_id = v_team.captain_id);
    if v_counts_as_change then
      if v_team.roster_changes_used >= v_season.max_roster_changes then
        raise exception 'No roster changes left (% per season)', v_season.max_roster_changes
          using errcode = 'P0001';
      end if;
      perform set_config('hal.internal', 'on', true);
      update public.teams set roster_changes_used = roster_changes_used + 1 where id = v_team.id;
      perform set_config('hal.internal', '', true);
    end if;
  end if;

  return new;
end;
$function$;

create or replace function public.disband_team(p_team_id uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_team public.teams;
  v_result jsonb;
begin
  select * into v_team from public.teams where id = p_team_id;
  if not found then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  if v_team.captain_id is distinct from (select auth.uid()) then
    raise exception 'Only the team captain can disband the team' using errcode = '42501';
  end if;
  if v_team.status = 'removed' then
    raise exception 'This team has already been removed from the league' using errcode = 'P0001';
  end if;
  if v_team.status = 'approved' then
    raise exception 'Approved teams can''t be disbanded. The team and its record stay in the league; ask an Admin or Staff member if you need to step away.'
      using errcode = 'P0001';
  end if;

  v_result := public.delete_team_core(p_team_id);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values ((select auth.uid()), 'captain', 'disbanded', 'teams', p_team_id::text,
          jsonb_build_object('name', v_team.name, 'tag', v_team.tag), v_result);
  return v_result;
end;
$function$;

-- Staff add a player straight to a roster (no invite). Returns the role they got.
create or replace function public.admin_add_player(p_team_id uuid, p_user_id uuid, p_role public.member_role default null)
 returns public.member_role
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_team public.teams;
  v_spots record;
  v_role public.member_role;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.can_staff_team(p_team_id) then
    raise exception 'Recused: you''re on this team' using errcode = '42501';
  end if;
  if p_user_id = (select auth.uid()) then
    raise exception 'You can''t add yourself to a team this way' using errcode = '42501';
  end if;
  select * into v_team from public.teams where id = p_team_id for update;
  if not found then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Player not found' using errcode = 'P0002';
  end if;
  select * into v_spots from public.team_open_spots(p_team_id);
  v_role := coalesce(p_role, case when v_spots.starters_open > 0 then 'starter'::public.member_role else 'sub'::public.member_role end);

  -- team_members_guard checks roster size, role caps, bans and one team per season.
  insert into public.team_members (team_id, season_id, user_id, role)
  values (p_team_id, v_team.season_id, p_user_id, v_role);

  -- Their pending invites for this season are void now, as when they accept one.
  update public.team_invites i
     set status = 'cancelled', responded_at = now()
    from public.teams t
   where t.id = i.team_id and t.season_id = v_team.season_id
     and i.user_id = p_user_id and i.status = 'pending';

  -- A team with no captain gets the first player Staff add.
  if v_team.captain_id is null then
    perform set_config('hal.internal', 'on', true);
    update public.teams set captain_id = p_user_id where id = p_team_id;
    perform set_config('hal.internal', '', true);
  end if;
  return v_role;
end;
$function$;

revoke all on function public.admin_add_player(uuid, uuid, public.member_role) from public, anon;
grant execute on function public.admin_add_player(uuid, uuid, public.member_role) to authenticated;
