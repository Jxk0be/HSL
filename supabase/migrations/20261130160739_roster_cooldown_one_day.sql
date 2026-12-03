-- Rule 3.11 change (owner, Nov 30 2026): the same-division wait after leaving or being dropped
-- is 1 day, not 7. Leaves before 2026-11-30 16:10 UTC no longer count at all (a one-time reset so
-- everyone can join or create a team right away); after that the plain 1-day rule applies.
-- Only that check changes; the rest of team_members_guard is as before.
create or replace function public.team_members_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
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
begin
  select * into v_team from public.teams where id = new.team_id;
  select * into v_season from public.seasons where id = v_team.season_id;
  new.season_id := v_team.season_id;

  v_is_join := tg_op = 'INSERT' and new.left_at is null;
  v_is_drop := tg_op = 'UPDATE' and old.left_at is null and new.left_at is not null;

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
      raise exception 'Transfer the captaincy before the captain leaves' using errcode = 'P0001';
    end if;
    if new.user_id = v_team.co_captain_id then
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
      select count(*) into v_active
        from public.team_members tm
       where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency;
      if v_active >= v_season.max_roster then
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
      if v_team.division_id is not null and exists (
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
    if v_role_count >= v_role_cap then
      raise exception '% spots are full (max %)',
        case new.role when 'starter' then 'Starter' else 'Sub' end, v_role_cap
        using errcode = 'P0001';
    end if;
  end if;

  -- Roster lock and roster-change limits (not for emergency spots or team deletions).
  if (v_is_join or v_is_drop) and not new.is_emergency and not v_team_delete then
    if v_season.roster_lock_at is not null and now() >= v_season.roster_lock_at
       and not public.is_internal() and not public.can_staff_team(new.team_id)
       and coalesce(current_setting('hal.staff_approved', true), '') <> 'on' then
      raise exception 'Rosters are locked for this season' using errcode = 'P0001';
    end if;

    -- Building the roster before the season starts is free; adds/drops in season count.
    v_counts_as_change := v_season.status in ('regular', 'playoffs')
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
