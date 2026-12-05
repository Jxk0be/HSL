-- Starter/sub switches ignore spots held for unclaimed imported players (owner decision, Dec 5,
-- 2026): those spots only count when someone joins. An imported starter who signs in after the
-- captain filled the starter spots joins as a sub instead (if a sub spot is open; otherwise the
-- claim notes why, as before).

CREATE OR REPLACE FUNCTION public.team_members_guard()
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
    -- Spots held for unclaimed imported players count only when someone joins; a captain switching
    -- a rostered player between starter and sub isn't blocked by them (Dec 5, 2026).
    if v_role_count + (case when v_is_join then public.imported_spots(new.team_id, new.role) else 0 end) >= v_role_cap then
      raise exception '% spots are full (max %)',
        case new.role when 'starter' then 'Starter' else 'Sub' end, v_role_cap
        using errcode = 'P0001';
    end if;
  end if;

  -- Roster lock (not for emergency spots, team deletions or an
  -- imported player taking the spot they already had).
  if (v_is_join or v_is_drop) and not new.is_emergency and not v_team_delete
     and not (v_is_join and v_import_claim) then
    if v_season.roster_lock_at is not null and now() >= v_season.roster_lock_at
       and not public.is_internal() and not public.can_staff_team(new.team_id)
       and coalesce(current_setting('hal.staff_approved', true), '') <> 'on' then
      raise exception 'Rosters are locked for this season' using errcode = 'P0001';
    end if;

    -- No roster-change limit (owner decision, Dec 5, 2026): adds and drops are unlimited.
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.import_claim_player(p_imported_id uuid, p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ip public.imported_players;
  v_team public.teams;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
  v_result text := 'claimed';
begin
  select * into ip from public.imported_players where id = p_imported_id for update;
  if not found then
    raise exception 'Imported player not found' using errcode = 'P0001';
  end if;
  if ip.user_id is not null then
    return 'already_claimed';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.imported_players set user_id = p_user_id, claimed_at = now() where id = ip.id;

  select * into v_team from public.teams where id = ip.team_id;
  if found and v_team.status = 'approved' then
    begin
      if not exists (select 1 from public.team_members tm
                      where tm.team_id = v_team.id and tm.user_id = p_user_id and tm.left_at is null) then
        perform set_config('hal.import_claim', 'on', true);
        begin
          insert into public.team_members (team_id, season_id, user_id, role, joined_at)
          values (v_team.id, v_team.season_id, p_user_id, ip.role, ip.imported_at);
        exception when raise_exception then
          -- The captain filled the starter spots meanwhile: join as a sub instead.
          if ip.role <> 'starter' or sqlerrm not like 'Starter spots are full%' then raise; end if;
          insert into public.team_members (team_id, season_id, user_id, role, joined_at)
          values (v_team.id, v_team.season_id, p_user_id, 'sub', ip.imported_at);
        end;
        perform set_config('hal.import_claim', '', true);
      end if;
      if ip.is_captain and v_team.captain_id is null then
        update public.teams set captain_id = p_user_id,
               co_captain_id = case when co_captain_id = p_user_id then null else co_captain_id end
         where id = v_team.id;
      end if;
    exception when others then
      perform set_config('hal.import_claim', '', true);
      update public.imported_players
         set note = left(concat_ws(' · ', note, 'Not added to ' || v_team.name || ': ' || sqlerrm), 500)
       where id = ip.id;
      v_result := 'claimed_no_roster';
    end;
  elsif ip.team_id is not null then
    v_result := 'claimed_no_roster';
  end if;

  perform set_config('hal.no_audit', v_prev_audit, true);
  perform set_config('hal.internal', v_prev_internal, true);
  return v_result;
end;
$function$;
