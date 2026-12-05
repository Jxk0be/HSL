-- Owner, Dec 5 2026 (HSL): drop the "on the roster 24 hours before the match" rule.
-- Any active (non-emergency) rostered player can now be checked in, plus approved
-- emergency subs for that match.

create or replace function public.available_players(p_match_id uuid, p_team_id uuid)
 returns integer
 language sql
 stable security definer
 set search_path to ''
as $function$
  select count(*)::int
    from public.team_members tm
   where tm.team_id = p_team_id and tm.left_at is null and not tm.is_emergency
     and not exists (select 1 from public.match_absences a where a.match_id = p_match_id and a.user_id = tm.user_id);
$function$;

create or replace function public.eligible_checkin_players(p_match_id uuid, p_team_id uuid)
 returns table(user_id uuid, name text, is_emergency boolean)
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare
  m public.matches;
begin
  select * into m from public.matches where id = p_match_id;
  if not found or p_team_id not in (m.home_team_id, m.away_team_id) then
    return;
  end if;
  -- Signed-in callers must be on one of the teams or staff; the bot (service role) has no uid.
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
       and (not tm.is_emergency or tm.emergency_match_id = p_match_id)
       and not exists (select 1 from public.match_absences a where a.match_id = p_match_id and a.user_id = tm.user_id)
     order by tm.is_emergency, tm.role, coalesce(p.discord_username, p.activision_id);
end;
$function$;

create or replace function public.checkins_guard()
 returns trigger
 language plpgsql
 security definer
 set search_path to ''
as $function$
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

  -- Every player: active on this team (non-emergency) or an approved emergency sub
  -- for this match, and not marked out for this match.
  select count(distinct tm.user_id) into v_ok
    from public.team_members tm
   where tm.team_id = new.team_id
     and tm.user_id = any (new.player_ids)
     and tm.left_at is null
     and (not tm.is_emergency or tm.emergency_match_id = new.match_id)
     and not exists (select 1 from public.match_absences a where a.match_id = new.match_id and a.user_id = tm.user_id);
  if v_ok <> 4 then
    raise exception 'All 4 players must be on the roster (or approved emergency subs) and not marked out'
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
$function$;
