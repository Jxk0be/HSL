-- HSL has no age or input-device requirement (owner decision, Dec 4, 2026): a complete profile is an
-- Activision ID, a platform and an eligible rank. The age_confirmed_at / controller_confirmed_at
-- columns stay (old rows keep their stamps; profiles_guard still makes them set-once) but nothing
-- requires them any more.

create or replace function public.is_profile_complete(p_user_id uuid)
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
     where p.id = p_user_id
       and p.is_player
       and p.activision_id is not null
       and p.platform is not null
       and (p.cod_rank between 'gold' and 'crimson'
            or (p.cod_rank = 'iridescent' and p.rank_exception_at is not null))
  );
$$;

create or replace function public.teams_require_complete_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.is_internal() or public.is_admin() then
    return new;
  end if;
  if not public.is_profile_complete(new.captain_id) then
    raise exception '%', coalesce(
      case when exists (select 1 from public.profiles p where p.id = new.captain_id
                          and p.activision_id is not null and p.platform is not null)
           then public.rank_block_reason(new.captain_id) end,
      'Finish your profile (Activision ID, platform and rank) before creating a team')
      using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.seasons s where s.id = new.season_id and s.status = 'signups') then
    raise exception 'Team registration is only open during signups' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.team_members_require_complete_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.is_internal() or public.can_staff_team(new.team_id)
     or coalesce(current_setting('hal.staff_approved', true), '') = 'on' then
    return new;
  end if;
  if not public.is_profile_complete(new.user_id) then
    raise exception '%', coalesce(
      case when exists (select 1 from public.profiles p where p.id = new.user_id
                          and p.activision_id is not null and p.platform is not null)
           then public.rank_block_reason(new.user_id) end,
      'Finish your profile (Activision ID, platform and rank) before joining a team')
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.respond_to_invite(p_invite_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_inv public.team_invites;
  v_team public.teams;
  v_spots record;
  v_role public.member_role;
begin
  select * into v_inv from public.team_invites where id = p_invite_id for update;
  if v_inv.id is null or v_inv.user_id is distinct from v_uid then
    raise exception 'Invite not found' using errcode = 'P0002';
  end if;
  if v_inv.status <> 'pending' then
    raise exception 'This invite is no longer open' using errcode = 'P0001';
  end if;
  if v_inv.expires_at <= now() then
    update public.team_invites set status = 'expired' where id = v_inv.id;
    return;
  end if;

  if not p_accept then
    update public.team_invites set status = 'declined', responded_at = now() where id = v_inv.id;
    return;
  end if;

  if not exists (select 1 from public.profiles where id = v_uid and activision_id is not null) then
    raise exception 'Finish your profile (Activision ID, platform and rank) before joining a team'
      using errcode = 'P0001';
  end if;

  select * into v_team from public.teams where id = v_inv.team_id;
  select * into v_spots from public.team_open_spots(v_inv.team_id);
  v_role := coalesce(
    v_inv.role,
    case when v_spots.starters_open > 0 then 'starter'::public.member_role else 'sub'::public.member_role end
  );

  -- team_members_guard enforces roster size, role caps, one team per season, lock and change limits.
  insert into public.team_members (team_id, season_id, user_id, role)
  values (v_inv.team_id, v_team.season_id, v_uid, v_role);

  update public.team_invites set status = 'accepted', responded_at = now() where id = v_inv.id;

  -- Other pending invites for this season are void now.
  update public.team_invites i
     set status = 'cancelled', responded_at = now()
    from public.teams t
   where t.id = i.team_id and t.season_id = v_team.season_id
     and i.user_id = v_uid and i.status = 'pending' and i.id <> v_inv.id;
end;
$$;
