-- Bring your team back (owner, Dec 19, 2026). Teams belong to one season, so returning teams used to start
-- from scratch. While signups are open, last season's captain can bring the team back: same name, tag and
-- description on a new pending team, with invites to whoever they pick from last season's roster. The site
-- copies the logo and banner files. Records and stats stay with the old season's team.
--  * The captain can do it from the start of signups, the co-captain after 7 days if the captain hasn't.
--  * For those 7 days nobody else can take the old name or tag.
-- Nothing here does anything unless a season is in signups and an earlier season has ended.

-- When signups really opened (signups_open_at is only the announced date).
alter table public.seasons add column signups_started_at timestamptz;

create function public.seasons_stamp_signups()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'signups' and new.signups_started_at is null then
    new.signups_started_at := now();
  end if;
  return new;
end;
$$;
revoke all on function public.seasons_stamp_signups() from public, anon, authenticated;
create trigger seasons_stamp_signups before insert or update of status on public.seasons
  for each row execute function public.seasons_stamp_signups();

-- The team this one continues. No foreign key on purpose (see season_champion_no_fk).
alter table public.teams add column previous_team_id uuid;
create unique index teams_previous_team_once_idx on public.teams (season_id, previous_team_id)
  where previous_team_id is not null and status <> 'removed';

-- Last season's teams that may come back in a season that is open for signups.
create function public.returning_teams(p_season_id uuid)
returns setof public.teams
language sql
stable
security definer
set search_path = ''
as $$
  select t.*
    from public.teams t
   where t.status = 'approved'
     and t.banned_at is null
     and t.season_id = (select s.id from public.seasons s
                         where s.status = 'complete' and s.id <> p_season_id
                         order by coalesce(s.ended_at, s.created_at) desc limit 1)
     and exists (select 1 from public.seasons n where n.id = p_season_id and n.status = 'signups')
     and not exists (select 1 from public.teams b
                      where b.season_id = p_season_id and b.previous_team_id = t.id and b.status <> 'removed');
$$;
revoke all on function public.returning_teams(uuid) from public, anon, authenticated;

-- Until when last season's names are held and only the captain may bring a team back.
create function public.returning_hold_until(p_season_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(signups_started_at, signups_open_at, created_at) + interval '7 days'
    from public.seasons where id = p_season_id;
$$;
revoke all on function public.returning_hold_until(uuid) from public, anon, authenticated;

-- Only bring_back_team() links a team to its earlier season, and held names are refused.
create function public.teams_returning_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_flag boolean := coalesce(current_setting('hal.bring_back', true), '') = 'on';
  v_until timestamptz;
  v_old public.teams;
begin
  if public.is_internal() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.previous_team_id is not null and not v_flag then
      raise exception 'Use Bring your team back on My Team' using errcode = '42501';
    end if;
  else
    if new.previous_team_id is distinct from old.previous_team_id then
      raise exception 'Use Bring your team back on My Team' using errcode = '42501';
    end if;
    if lower(btrim(new.name)) = lower(btrim(old.name)) and upper(new.tag) = upper(old.tag) then
      return new;
    end if;
  end if;
  if public.is_admin() then
    return new;
  end if;

  v_until := public.returning_hold_until(new.season_id);
  if v_until is null or now() >= v_until then
    return new;
  end if;
  select r.* into v_old from public.returning_teams(new.season_id) r
   where (lower(btrim(r.name)) = lower(btrim(new.name)) or upper(r.tag) = upper(new.tag))
     and r.captain_id is distinct from new.captain_id
     and r.id is distinct from new.previous_team_id
   limit 1;
  if found then
    raise exception '% [%] played last season. Its name and tag are held for its captain until %.',
      v_old.name, v_old.tag, to_char(v_until at time zone 'America/New_York', 'Mon FMDD, FMHH12:MI AM') || ' ET'
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.teams_returning_guard() from public, anon, authenticated;
create trigger teams_returning_guard before insert or update on public.teams
  for each row execute function public.teams_returning_guard();

-- What My Team offers: the caller's team from last season and its final roster, or null.
create function public.my_returning_team()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_season public.seasons;
  t public.teams;
  v_until timestamptz;
begin
  if v_uid is null then
    return null;
  end if;
  select * into v_season from public.seasons where status = 'signups' limit 1;
  if not found or exists (
    select 1 from public.team_members tm
     where tm.season_id = v_season.id and tm.user_id = v_uid and tm.left_at is null and not tm.is_emergency
  ) then
    return null;
  end if;
  select r.* into t from public.returning_teams(v_season.id) r
   where v_uid in (r.captain_id, r.co_captain_id)
   limit 1;
  if not found then
    return null;
  end if;
  v_until := public.returning_hold_until(v_season.id);

  return jsonb_build_object(
    'id', t.id, 'name', t.name, 'tag', t.tag, 'description', t.description,
    'logo_url', t.logo_url, 'banner_url', t.banner_url,
    'from_season', (select s.name from public.seasons s where s.id = t.season_id),
    'captain', (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = t.captain_id),
    -- Set only while the co-captain still has to wait for the captain.
    'wait_until', case when t.captain_id is distinct from v_uid and t.captain_id is not null and now() < v_until then v_until end,
    'was_manager', exists (select 1 from public.team_members tm where tm.team_id = t.id and tm.user_id = v_uid
                             and tm.left_at is null and tm.role = 'manager'),
    'players', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id,
               'name', coalesce(p.discord_username, p.activision_id, 'Player'),
               'avatar_url', p.avatar_url,
               'role', tm.role,
               'is_captain', p.id = t.captain_id,
               'is_co_captain', coalesce(p.id = t.co_captain_id, false),
               -- Why they can't be invited, or null.
               'problem', case
                 when not p.is_player then 'Doesn''t play any more'
                 when p.banned_until > now() then 'Banned from the league'
                 when public.integrity_restricted(p.id) then 'Can''t join a team right now'
                 when nt.name is not null then 'Already on ' || nt.name
               end,
               'needs_profile', not public.is_profile_complete(p.id))
             order by (p.id = t.captain_id) desc nulls last, (p.id = t.co_captain_id) desc nulls last,
                      case tm.role when 'starter' then 0 when 'sub' then 1 else 2 end, p.activision_id)
        from public.team_members tm
        join public.profiles p on p.id = tm.user_id
        left join lateral (
          select x.name from public.team_members m join public.teams x on x.id = m.team_id
           where m.season_id = v_season.id and m.user_id = p.id and m.left_at is null and not m.is_emergency limit 1
        ) nt on true
       where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency and tm.user_id <> v_uid), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.my_returning_team() from public, anon;
grant execute on function public.my_returning_team() to authenticated;

-- Create this season's team from last season's and invite the picked players. Every rule for a new team and
-- for invites still applies (the same triggers run as the caller). A refused invite doesn't undo the team.
create function public.bring_back_team(
  p_team_id uuid,
  p_name text default null,
  p_tag text default null,
  p_division_id uuid default null,
  p_as_manager boolean default false,
  p_invites uuid[] default '{}'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_season uuid;
  t public.teams;
  v_until timestamptz;
  v_new uuid;
  v_constraint text;
  v_invited int := 0;
  v_failed jsonb := '[]'::jsonb;
  m record;
begin
  if v_uid is null then
    raise exception 'Log in first' using errcode = '42501';
  end if;
  select id into v_season from public.seasons where status = 'signups' limit 1;
  if v_season is null then
    raise exception 'Team registration is only open during signups' using errcode = 'P0001';
  end if;
  select * into t from public.teams where id = p_team_id;
  if t.id is null or not (v_uid is not distinct from t.captain_id or v_uid is not distinct from t.co_captain_id) then
    raise exception 'Only last season''s captain or co-captain can bring a team back' using errcode = '42501';
  end if;
  if exists (select 1 from public.teams b where b.season_id = v_season and b.previous_team_id = t.id and b.status <> 'removed') then
    raise exception '% is already back this season', t.name using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.returning_teams(v_season) r where r.id = t.id) then
    raise exception 'This team can''t be brought back' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.team_members tm where tm.season_id = v_season and tm.user_id = v_uid
               and tm.left_at is null and not tm.is_emergency) then
    raise exception 'You''re already on a team this season' using errcode = 'P0001';
  end if;
  v_until := public.returning_hold_until(v_season);
  if v_uid is distinct from t.captain_id and t.captain_id is not null and now() < v_until then
    raise exception 'Your captain has until % to bring the team back. After that, you can.',
      to_char(v_until at time zone 'America/New_York', 'Mon FMDD, FMHH12:MI AM') || ' ET' using errcode = 'P0001';
  end if;

  perform set_config('hal.bring_back', 'on', true);
  begin
    insert into public.teams (season_id, name, tag, description, captain_id, requested_division_id, previous_team_id)
    values (v_season, btrim(coalesce(nullif(btrim(p_name), ''), t.name)), btrim(coalesce(nullif(btrim(p_tag), ''), t.tag)),
            t.description, v_uid, p_division_id, t.id)
    returning id into v_new;
  exception when unique_violation then
    get stacked diagnostics v_constraint = constraint_name;
    raise exception '%', case v_constraint
      when 'teams_previous_team_once_idx' then t.name || ' is already back this season'
      else 'That team name or tag is already taken this season. Change it and try again.' end
      using errcode = 'P0001';
  end;
  perform set_config('hal.bring_back', '', true);

  if p_as_manager then
    update public.team_members set role = 'manager'
     where team_id = v_new and user_id = v_uid and left_at is null and not is_emergency;
  end if;

  for m in
    select tm.user_id, tm.role, coalesce(p.discord_username, p.activision_id, 'Player') as name
      from public.team_members tm join public.profiles p on p.id = tm.user_id
     where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency
       and tm.user_id <> v_uid and tm.user_id = any (coalesce(p_invites, '{}'))
     order by tm.role, p.activision_id
  loop
    begin
      -- Starters are invited without a fixed role, so one too many becomes a sub instead of being refused.
      perform public.invite_player_as(v_uid, v_new, m.user_id,
        case when m.role = 'sub' or (m.role = 'manager' and not p_as_manager) then m.role end);
      v_invited := v_invited + 1;
    exception when others then
      v_failed := v_failed || jsonb_build_object('name', m.name,
        'message', case when sqlstate in ('P0001', '42501', 'P0002') then sqlerrm else 'Could not send the invite' end);
    end;
  end loop;

  return jsonb_build_object('team_id', v_new, 'invited', v_invited, 'failed', v_failed);
end;
$$;
revoke all on function public.bring_back_team(uuid, text, text, uuid, boolean, uuid[]) from public, anon;
grant execute on function public.bring_back_team(uuid, text, text, uuid, boolean, uuid[]) to authenticated;
