-- Team managers (owner decisions, Dec 16, 2026; docs/after-season1-playoffs.md section 7).
--
-- A manager is a team_members row with role 'manager': on the team for the season (team role and
-- channels, one team a season, no free agent listing) with a co-captain's powers, but not a player.
-- They don't count toward the 4 starters / 3 subs / 7, are never checked in, and play only as their
-- own team's emergency sub (rule 4.3, approved by Staff). One per team.
-- The spot comes from: a captain's invite (captain only), the captain switching a rostered player
-- (themself included, e.g. right after creating the team), or Admin/Staff (admin_add_player /
-- Roster). Roster lock still applies to players; the manager spot itself can change after it, but
-- nobody switches between player and manager once rosters lock (that would change who plays).
-- With no manager on a team every function below behaves exactly as before.

-- Is this user the active manager of this team?
create or replace function public.is_team_manager_for(p_user_id uuid, p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.team_members tm
     where tm.team_id = p_team_id and tm.user_id = p_user_id
       and tm.role = 'manager' and tm.left_at is null and not tm.is_emergency
  );
$$;
revoke all on function public.is_team_manager_for(uuid, uuid) from public, anon, authenticated;

-- Captain powers: captain, co-captain or manager.
create or replace function public.is_captain_of(p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.teams t
     where t.id = p_team_id
       and (select auth.uid()) in (t.captain_id, t.co_captain_id)
  ) or public.is_team_manager_for((select auth.uid()), p_team_id);
$$;

create or replace function public.is_captain_of_for(p_user_id uuid, p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.teams t
     where t.id = p_team_id and p_user_id in (t.captain_id, t.co_captain_id)
  ) or public.is_team_manager_for(p_user_id, p_team_id);
$$;

-- Open spots count players only.
create or replace function public.team_open_spots(p_team_id uuid)
returns table(open integer, starters_open integer, subs_open integer)
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(s.max_roster - count(tm.id) - public.imported_spots(t.id), 0)::int,
         greatest(s.max_starters - count(tm.id) filter (where tm.role = 'starter') - public.imported_spots(t.id, 'starter'), 0)::int,
         greatest(s.max_subs - count(tm.id) filter (where tm.role = 'sub') - public.imported_spots(t.id, 'sub'), 0)::int
    from public.teams t
    join public.seasons s on s.id = t.season_id
    left join public.team_members tm
      on tm.team_id = t.id and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager'
   where t.id = p_team_id
   group by t.id, s.max_roster, s.max_starters, s.max_subs;
$$;

create or replace function public.available_players(p_match_id uuid, p_team_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int
    from public.team_members tm
   where tm.team_id = p_team_id and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager'
     and not exists (select 1 from public.match_absences a where a.match_id = p_match_id and a.user_id = tm.user_id);
$$;

-- A manager is offered for check-in only through an approved emergency sub row for that match.
create or replace function public.eligible_checkin_players(p_match_id uuid, p_team_id uuid)
returns table(user_id uuid, name text, is_emergency boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m public.matches;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or p_team_id not in (m.home_team_id, m.away_team_id) then
    return;
  end if;
  if (select auth.uid()) is not null and not (public.is_party_to_match(p_match_id) or public.is_admin()) then
    raise exception 'Only the teams in this match and staff can see this' using errcode = '42501';
  end if;
  return query
    select tm.user_id, coalesce(p.discord_username, p.activision_id, 'Player'), tm.is_emergency
      from public.team_members tm
      join public.profiles p on p.id = tm.user_id
     where tm.team_id = p_team_id
       and tm.left_at is null
       and (p.banned_until is null or p.banned_until <= now())
       and ((not tm.is_emergency and tm.role <> 'manager') or tm.emergency_match_id = p_match_id)
       and not exists (select 1 from public.match_absences a where a.match_id = p_match_id and a.user_id = tm.user_id)
     order by tm.is_emergency, tm.role, coalesce(p.discord_username, p.activision_id);
end;
$$;

create or replace function public.checkins_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_match public.matches;
  v_ok int;
  v_staff boolean;
begin
  select * into v_match from public.matches where id = new.match_id;
  v_staff := public.is_internal() or public.can_staff_match(new.match_id);

  if (select count(distinct p) from unnest(new.player_ids) p) <> 4 then
    raise exception 'Check in exactly 4 different players' using errcode = 'P0001';
  end if;

  select count(distinct tm.user_id) into v_ok
    from public.team_members tm
   where tm.team_id = new.team_id
     and tm.user_id = any (new.player_ids)
     and tm.left_at is null
     and ((not tm.is_emergency and tm.role <> 'manager') or tm.emergency_match_id = new.match_id)
     and not exists (select 1 from public.match_absences a where a.match_id = new.match_id and a.user_id = tm.user_id);
  if v_ok <> 4 then
    raise exception 'All 4 players must be on the roster (or approved emergency subs) and not marked out. A manager plays only as an approved emergency sub'
      using errcode = 'P0001';
  end if;

  if not v_staff then
    new.captain_id := (select auth.uid());
    if v_match.status not in ('scheduled', 'checkin_open') then
      raise exception 'Check-in is closed for this match' using errcode = 'P0001';
    end if;
    if now() < v_match.scheduled_at - interval '15 minutes' then
      raise exception 'Check-in opens 15 minutes before the match' using errcode = 'P0001';
    end if;
    if now() > v_match.scheduled_at + interval '30 minutes' then
      raise exception 'Check-in has closed (30 minutes late is a series forfeit)' using errcode = 'P0001';
    end if;
    new.checked_in_at := now();
  end if;
  return new;
end;
$$;

create or replace function public.match_absences_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_match public.matches;
  v_row public.match_absences := coalesce(new, old);
begin
  if public.is_internal() then
    return coalesce(new, old);
  end if;
  select * into v_match from public.matches where id = v_row.match_id;
  if v_match.id is null or v_row.team_id not in (v_match.home_team_id, v_match.away_team_id) then
    raise exception 'That team isn''t in this match' using errcode = 'P0001';
  end if;
  if not (public.is_captain_of(v_row.team_id) or public.can_staff_match(v_row.match_id)) then
    raise exception 'Only the captain or co-captain can mark players out' using errcode = '42501';
  end if;
  if v_match.status not in ('scheduled', 'checkin_open', 'live') then
    raise exception 'This match is over' using errcode = 'P0001';
  end if;
  if tg_op = 'INSERT' then
    if not exists (
      select 1 from public.team_members tm
       where tm.team_id = new.team_id and tm.user_id = new.user_id and tm.left_at is null
         and not tm.is_emergency and tm.role <> 'manager'
    ) then
      raise exception 'Only players on the roster can be marked out' using errcode = 'P0001';
    end if;
    new.created_by := (select auth.uid());
    return new;
  end if;
  if tg_op = 'DELETE' and exists (
    select 1 from public.roster_requests r
     where r.type = 'emergency_sub' and r.match_id = old.match_id and r.team_id = old.team_id and r.status = 'approved'
  ) then
    raise exception 'An emergency sub is already approved for this match, so players marked out stay out' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$$;

-- Rule 3.5: four players, not counting a manager.
create or replace function public.teams_approval_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' and not public.is_internal()
     and (select count(*) from public.team_members tm
           where tm.team_id = new.id and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager') < 4 then
    raise exception 'A team needs at least 4 players before it can be approved (rule 3.5). A manager doesn''t count'
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.team_members_ready_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.is_emergency or new.left_at is not null or new.role = 'manager' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.left_at is null then
    return new; -- not a new active member (e.g. a role switch)
  end if;
  if exists (select 1 from public.teams t where t.id = new.team_id and t.status = 'pending')
     and (select count(*) from public.team_members tm
           where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager') = 4 then
    perform public.enqueue_notification('team_pending', jsonb_build_object('team_id', new.team_id));
  end if;
  return new;
end;
$$;

create or replace function public.team_members_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team public.teams;
  v_season public.seasons;
  v_active int;
  v_role_count int;
  v_role_cap int;
  v_is_join boolean;
  v_is_drop boolean;
  v_manager_switch boolean;
  v_locked boolean;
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
  v_manager_switch := tg_op = 'UPDATE' and new.left_at is null and not new.is_emergency
                      and new.role is distinct from old.role and 'manager' in (new.role, old.role);
  v_locked := v_season.roster_lock_at is not null and now() >= v_season.roster_lock_at;

  if new.is_emergency and new.role = 'manager' then
    raise exception 'An emergency sub plays as a sub' using errcode = 'P0001';
  end if;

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
    -- Making someone the manager, or a manager a player: the captain or Staff, and not once rosters lock.
    if v_manager_switch and not public.is_internal() and not public.can_staff_team(new.team_id) then
      if (select auth.uid()) is distinct from v_team.captain_id then
        raise exception 'Only the captain can choose the team''s manager' using errcode = '42501';
      end if;
      if v_locked then
        raise exception 'Rosters are locked, so nobody can switch between player and manager' using errcode = 'P0001';
      end if;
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
      -- Free agents, or this team's own manager.
      if exists (
        select 1 from public.team_members tm
         where tm.season_id = new.season_id and tm.user_id = new.user_id
           and tm.left_at is null and not tm.is_emergency
           and not (tm.team_id = new.team_id and tm.role = 'manager')
      ) then
        raise exception 'Emergency subs must be free agents (or the team''s own manager)' using errcode = 'P0001';
      end if;
    else
      if new.role = 'manager' then
        if exists (
          select 1 from public.team_members tm
           where tm.team_id = new.team_id and tm.role = 'manager' and tm.left_at is null and not tm.is_emergency
        ) then
          raise exception 'This team already has a manager' using errcode = 'P0001';
        end if;
      else
        -- Unclaimed imported players hold their spots (the one being claimed is already marked).
        select count(*) into v_active
          from public.team_members tm
         where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager';
        if v_active + public.imported_spots(new.team_id) >= v_season.max_roster then
          raise exception 'Roster is full (max % players)', v_season.max_roster using errcode = 'P0001';
        end if;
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

  -- One manager a team, when someone is switched to manager.
  if v_manager_switch and new.role = 'manager' and exists (
    select 1 from public.team_members tm
     where tm.team_id = new.team_id and tm.role = 'manager' and tm.left_at is null
       and not tm.is_emergency and tm.id <> new.id
  ) then
    raise exception 'This team already has a manager' using errcode = 'P0001';
  end if;

  -- A manager becoming a player takes a roster spot.
  if v_manager_switch and old.role = 'manager' then
    select count(*) into v_active
      from public.team_members tm
     where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency
       and tm.role <> 'manager' and tm.id <> new.id;
    if v_active + public.imported_spots(new.team_id) >= v_season.max_roster then
      raise exception 'Roster is full (max % players)', v_season.max_roster using errcode = 'P0001';
    end if;
  end if;

  -- Starter / sub caps, on joining or switching role.
  if not new.is_emergency and new.left_at is null and new.role <> 'manager'
     and (v_is_join or (tg_op = 'UPDATE' and new.role is distinct from old.role)) then
    v_role_cap := case new.role when 'starter' then v_season.max_starters else v_season.max_subs end;
    select count(*) into v_role_count
      from public.team_members tm
     where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency
       and tm.role = new.role and tm.id <> new.id;
    -- Spots held for unclaimed imported players count only when someone joins; a captain switching
    -- a rostered player between starter and sub isn't blocked by them (Dec 5, 2026).
    if v_role_count + (case when v_is_join then public.imported_spots(new.team_id, new.role) else 0 end) >= v_role_cap then
      raise exception '% spots are full (max %)',
        case new.role when 'starter' then 'Starter' else 'Sub' end, v_role_cap
        using errcode = 'P0001';
    end if;
  end if;

  -- Roster lock (not for emergency spots, team deletions, an imported player taking the spot they
  -- already had, or the manager spot, which changes nothing about who plays).
  if (v_is_join or v_is_drop) and not new.is_emergency and not v_team_delete
     and not (v_is_join and v_import_claim) and new.role <> 'manager' then
    if v_locked
       and not public.is_internal() and not public.can_staff_team(new.team_id)
       and coalesce(current_setting('hal.staff_approved', true), '') <> 'on' then
      raise exception 'Rosters are locked for this season' using errcode = 'P0001';
    end if;

    -- No roster-change limit (owner decision, Dec 5, 2026): adds and drops are unlimited.
  end if;

  return new;
end;
$$;

-- Invites: a manager invite comes only from the captain (or Staff), needs no open player spot and
-- may be sent after the roster lock.
create or replace function public.invite_player_as(p_actor uuid, p_team_id uuid, p_user_id uuid, p_role public.member_role default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team public.teams;
  v_season public.seasons;
  v_spots record;
  v_id uuid;
  v_manager boolean := p_role is not distinct from 'manager';
begin
  select * into v_team from public.teams where id = p_team_id;
  if v_team.id is null then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  if not public.is_captain_of_for(p_actor, p_team_id) then
    raise exception 'Only the captain or co-captain can invite players' using errcode = '42501';
  end if;
  if v_manager and p_actor is distinct from v_team.captain_id then
    raise exception 'Only the captain can invite a manager' using errcode = '42501';
  end if;
  if v_team.status = 'removed' then
    raise exception 'This team has been removed from the league' using errcode = 'P0001';
  end if;
  select * into v_season from public.seasons where id = v_team.season_id;
  if v_season.status = 'complete' then
    raise exception 'This season is over' using errcode = 'P0001';
  end if;
  if not v_manager and v_season.roster_lock_at is not null and now() >= v_season.roster_lock_at then
    raise exception 'Rosters are locked for this season' using errcode = 'P0001';
  end if;
  if p_user_id = p_actor then
    raise exception 'You cannot invite yourself' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Player not found' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.profiles where id = p_user_id and banned_until > now()) then
    raise exception 'This player is banned' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.team_members tm
     where tm.season_id = v_team.season_id and tm.user_id = p_user_id
       and tm.left_at is null and not tm.is_emergency
  ) then
    raise exception 'This player is already on a team this season' using errcode = 'P0001';
  end if;

  if v_manager then
    if exists (
      select 1 from public.team_members tm
       where tm.team_id = p_team_id and tm.role = 'manager' and tm.left_at is null and not tm.is_emergency
    ) then
      raise exception 'Your team already has a manager' using errcode = 'P0001';
    end if;
  else
    select * into v_spots from public.team_open_spots(p_team_id);
    if v_spots.open <= 0 then
      raise exception 'Your roster is full (max % players)', v_season.max_roster using errcode = 'P0001';
    end if;
    if p_role = 'starter' and v_spots.starters_open <= 0 then
      raise exception 'Starter spots are full (max %)', v_season.max_starters using errcode = 'P0001';
    end if;
    if p_role = 'sub' and v_spots.subs_open <= 0 then
      raise exception 'Sub spots are full (max %)', v_season.max_subs using errcode = 'P0001';
    end if;
  end if;

  if exists (
    select 1 from public.team_invites
     where team_id = p_team_id and user_id = p_user_id and status = 'pending' and expires_at > now()
  ) then
    raise exception 'This player already has a pending invite from your team' using errcode = 'P0001';
  end if;
  update public.team_invites set status = 'expired'
   where team_id = p_team_id and user_id = p_user_id and status = 'pending';

  insert into public.team_invites (team_id, user_id, invited_by, role)
  values (p_team_id, p_user_id, p_actor, p_role)
  returning id into v_id;
  return v_id;
end;
$$;

-- Emergency subs: a free agent, or the team's own manager.
create or replace function public.roster_requests_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team public.teams;
  v_available int;
  v_match public.matches;
  v_player_step boolean := coalesce(current_setting('hal.esub_player', true), '') = 'on';
begin
  select * into v_team from public.teams where id = new.team_id;

  if tg_op = 'INSERT' then
    if new.type = 'add' then
      raise exception 'Invite the player to your team instead' using errcode = 'P0001';
    elsif new.type = 'drop' then
      raise exception 'Use Remove player (captains) or Leave team (players) instead' using errcode = 'P0001';
    end if;
    if not public.is_internal() then
      new.requested_by := (select auth.uid());
      new.status := 'pending';
      new.reviewed_by := null;
      new.reviewed_at := null;
    end if;
    new.player_confirmed_at := null;
    new.player_declined_at := null;

    select * into v_match from public.matches where id = new.match_id;
    if v_match.id is null or new.team_id not in (v_match.home_team_id, v_match.away_team_id) then
      raise exception 'An emergency sub request must name one of this team''s matches' using errcode = 'P0001';
    end if;
    if v_match.status not in ('scheduled', 'checkin_open', 'live') then
      raise exception 'This match is over' using errcode = 'P0001';
    end if;
    v_available := public.available_players(new.match_id, new.team_id);
    if v_available >= 4 then
      raise exception 'You have 4 players available. Mark who can''t play first: emergency subs are only for teams with fewer than 4 available'
        using errcode = 'P0001';
    end if;
    if (select count(*) from public.roster_requests r
         where r.type = 'emergency_sub' and r.match_id = new.match_id and r.team_id = new.team_id
           and r.player_declined_at is null and r.status in ('pending', 'approved')) >= 2 then
      raise exception 'A team can have at most 2 emergency subs per match (withdraw a request to ask someone else)'
        using errcode = 'P0001';
    end if;
    if exists (
      select 1 from public.team_members tm
       where tm.season_id = v_team.season_id and tm.user_id = new.user_id
         and tm.left_at is null and not tm.is_emergency
         and not (tm.team_id = new.team_id and tm.role = 'manager')
    ) then
      raise exception 'Emergency subs must be free agents (or the team''s own manager)' using errcode = 'P0001';
    end if;
    if not public.is_profile_complete(new.user_id) then
      raise exception 'That player''s profile isn''t finished or their rank can''t play in the league (rules 2.5 and 2.8)' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.profiles p where p.id = new.user_id and p.banned_until > now()) then
      raise exception 'That player is banned' using errcode = 'P0001';
    end if;
    if exists (
      select 1 from public.roster_requests r
       where r.type = 'emergency_sub' and r.match_id = new.match_id and r.user_id = new.user_id
         and r.status in ('pending', 'approved')
    ) then
      raise exception 'That player already has a request for this match' using errcode = 'P0001';
    end if;
    return new;
  end if;

  -- UPDATE (player answer or staff review)
  if old.status <> 'pending' and new.status is distinct from old.status then
    raise exception 'This request has already been reviewed' using errcode = 'P0001';
  end if;
  if new.team_id <> old.team_id or new.user_id <> old.user_id or new.type <> old.type
     or new.match_id is distinct from old.match_id or new.requested_by <> old.requested_by then
    raise exception 'Only the status and note of a request can change' using errcode = 'P0001';
  end if;
  if not v_player_step
     and (new.player_confirmed_at is distinct from old.player_confirmed_at
          or new.player_declined_at is distinct from old.player_declined_at) then
    raise exception 'Only the player can accept or decline' using errcode = '42501';
  end if;
  if new.type = 'emergency_sub' and new.status = 'approved' and old.status = 'pending' then
    if new.player_confirmed_at is null then
      raise exception 'The player hasn''t accepted yet' using errcode = 'P0001';
    end if;
    if (select count(*) from public.roster_requests r
         where r.type = 'emergency_sub' and r.match_id = new.match_id and r.team_id = new.team_id
           and r.status = 'approved')
       >= least(2, 4 - public.available_players(new.match_id, new.team_id)) then
      raise exception 'This team already has as many emergency subs approved as it needs' using errcode = 'P0001';
    end if;
  end if;
  if new.status <> old.status and not public.is_internal() then
    new.reviewed_by := (select auth.uid());
    new.reviewed_at := now();
  end if;
  return new;
end;
$$;

create or replace function public.respond_emergency_sub_as(p_actor uuid, p_request_id uuid, p_accept boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.roster_requests;
  v_match public.matches;
begin
  select * into r from public.roster_requests where id = p_request_id for update;
  if not found or r.type <> 'emergency_sub' then
    raise exception 'Request not found' using errcode = 'P0002';
  end if;
  if r.user_id is distinct from p_actor then
    raise exception 'This request is for another player' using errcode = '42501';
  end if;
  if r.status <> 'pending' or r.player_declined_at is not null then
    raise exception 'This request is closed' using errcode = 'P0001';
  end if;
  if r.player_confirmed_at is not null then
    if p_accept then
      return jsonb_build_object('status', 'accepted', 'already', true);
    end if;
  end if;
  select * into v_match from public.matches where id = r.match_id;
  if v_match.status not in ('scheduled', 'checkin_open', 'live') then
    raise exception 'This match is over' using errcode = 'P0001';
  end if;

  perform set_config('hal.esub_player', 'on', true);
  if p_accept then
    if exists (
      select 1 from public.team_members tm
       where tm.season_id = v_match.season_id and tm.user_id = p_actor
         and tm.left_at is null and not tm.is_emergency
         and not (tm.team_id = r.team_id and tm.role = 'manager')
    ) then
      perform set_config('hal.esub_player', '', true);
      raise exception 'You joined a team, so you can''t be an emergency sub' using errcode = 'P0001';
    end if;
    update public.roster_requests set player_confirmed_at = now() where id = r.id;
  else
    -- Declining closes the request (no reviewer: hal.internal keeps reviewed_by empty).
    perform set_config('hal.internal', 'on', true);
    update public.roster_requests
       set player_declined_at = now(), player_confirmed_at = null, status = 'denied'
     where id = r.id;
    perform set_config('hal.internal', '', true);
  end if;
  perform set_config('hal.esub_player', '', true);
  return jsonb_build_object('status', case when p_accept then 'accepted' else 'declined' end);
end;
$$;
