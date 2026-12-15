-- Teams and divisions (Season 2 plan, docs/season2-divisions-plan.md, step 3).
--
-- * teams.requested_division_id: the division the captain asked for when creating the team. It's also where the
--   team starts (division_id); Staff can move it when approving or any time later. No foreign key on purpose:
--   teams → divisions already has one (division_id), and a second one makes every `teams → divisions` embed
--   ambiguous (PGRST201, see CLAUDE.md "End of season"). teams_placement checks it belongs to the team's season.
-- * When a season has 2+ divisions, a captain must pick one, and can't pick a division whose top rank is below
--   their own (Staff placing teams are exempt).
-- * A team in a division with a top rank (max_rank) can't invite, or get, a player ranked above it. Staff adds
--   (Content → Teams → Roster), emergency subs and Season 1 import claims are exempt; staff writes are audited.
--
-- Season 1 has one division with no range, team creation is closed and Season 1 teams have no requested
-- division, so nothing changes for Season 1.

alter table public.teams add column requested_division_id uuid;
comment on column public.teams.requested_division_id is
  'Division the captain asked for at creation (no FK on purpose: teams already references divisions through division_id).';

-- Why a player can't be on this team because of their rank, or null. Internal.
create function public.division_rank_problem(p_team uuid, p_user uuid)
returns text
language sql
stable security definer
set search_path = ''
as $$
  select format('%s is %s, above %s (up to %s). Staff can place a player above a division by hand.',
                coalesce(p.activision_id, 'This player'),
                initcap(replace(p.cod_rank::text, '_', ' ')),
                d.name,
                initcap(replace(d.max_rank::text, '_', ' ')))
    from public.teams t
    join public.divisions d on d.id = t.division_id
    join public.profiles p on p.id = p_user
   where t.id = p_team
     and d.max_rank is not null
     and p.cod_rank is not null
     and p.cod_rank > d.max_rank
     and p.cod_rank not in ('top250');
$$;
revoke all on function public.division_rank_problem(uuid, uuid) from public, anon, authenticated;

-- Divisions on team creation and requested-division changes. Named to run after teams_guard (which clears
-- division_id on a player's insert); triggers of the same timing fire in name order.
create function public.teams_placement()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
  v_div public.divisions;
  v_rank public.cod_rank;
begin
  if public.is_internal() then
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if new.requested_division_id is distinct from old.requested_division_id then
      if (select auth.uid()) is not null and not public.can_staff_team(old.id) then
        raise exception 'Ask League Staff to move your team to another division.' using errcode = '42501';
      end if;
      if new.requested_division_id is not null and not exists (
        select 1 from public.divisions where id = new.requested_division_id and season_id = new.season_id
      ) then
        raise exception 'That division isn''t part of this season.' using errcode = 'P0001';
      end if;
    end if;
    return new;
  end if;

  -- INSERT
  select count(*) into v_count from public.divisions where season_id = new.season_id;
  if new.requested_division_id is not null then
    select * into v_div from public.divisions where id = new.requested_division_id and season_id = new.season_id;
    if v_div.id is null then
      raise exception 'That division isn''t part of this season.' using errcode = 'P0001';
    end if;
  elsif v_count >= 2 and (select auth.uid()) is not null and not public.is_admin() then
    raise exception 'Pick the division your team wants to play in.' using errcode = 'P0001';
  end if;

  if v_div.id is not null then
    if (select auth.uid()) is not null and not public.is_admin() and v_div.max_rank is not null then
      select cod_rank into v_rank from public.profiles where id = new.captain_id;
      if v_rank is not null and v_rank <> 'top250' and v_rank > v_div.max_rank then
        raise exception 'You''re %, above % (up to %). Pick a higher division.',
          initcap(replace(v_rank::text, '_', ' ')), v_div.name, initcap(replace(v_div.max_rank::text, '_', ' '))
          using errcode = 'P0001';
      end if;
    end if;
    -- The team starts in the division it asked for (Staff may have set another one themselves).
    new.division_id := coalesce(new.division_id, v_div.id);
  end if;
  return new;
end;
$$;
revoke all on function public.teams_placement() from public, anon, authenticated;

create trigger teams_placement
  before insert or update of requested_division_id on public.teams
  for each row execute function public.teams_placement();

-- Joining: a player above the division's top rank can't join, except through Staff.
create function public.team_members_division_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_problem text;
begin
  if new.is_emergency or new.left_at is not null
     or public.is_internal()
     or coalesce(current_setting('hal.import_claim', true), '') = 'on' then
    return new;
  end if;
  -- Admin/Staff adding someone else (Content → Teams → Roster): allowed, and the audit trigger logs it.
  if (select auth.uid()) is not null and new.user_id <> (select auth.uid()) and public.can_staff_team(new.team_id) then
    return new;
  end if;
  v_problem := public.division_rank_problem(new.team_id, new.user_id);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.team_members_division_rank() from public, anon, authenticated;

create trigger team_members_division_rank
  before insert on public.team_members
  for each row execute function public.team_members_division_rank();

-- Inviting: refused up front, so the captain hears it before the player accepts.
create function public.team_invites_division_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_problem text;
begin
  if public.is_internal() then
    return new;
  end if;
  v_problem := public.division_rank_problem(new.team_id, new.user_id);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.team_invites_division_rank() from public, anon, authenticated;

create trigger team_invites_division_rank
  before insert on public.team_invites
  for each row execute function public.team_invites_division_rank();
