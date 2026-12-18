-- Team bans (owner, Dec 17, 2026): an Admin bans a whole team from the league in one step.
--  * the team keeps its record and roster (frozen) and is marked banned (teams.banned_at / banned_reason / banned_by),
--  * every unplayed match (playoffs included) becomes a forfeit loss through admin_forfeit_match, so opponents advance,
--  * every current roster member (players, subs, manager) gets a permanent site ban and a public penalty row,
--  * Discord (discord-sync `team_banned`): every member is banned from the server, the team role, text and voice
--    channels and every match channel that isn't archived yet are deleted.
-- The ban reason is public (shown on the team page and in the audit log), like forfeit reasons.

alter table public.teams
  add column if not exists banned_at timestamptz,
  add column if not exists banned_reason text,
  -- No foreign key on purpose: teams → profiles already has several, and another one would make
  -- `profiles!…` embeds ambiguous (see season_champion_no_fk).
  add column if not exists banned_by uuid;

alter table public.teams drop constraint if exists teams_banned_reason_check;
alter table public.teams add constraint teams_banned_reason_check
  check (banned_reason is null or char_length(banned_reason) between 3 and 500);

-- ---------------------------------------------------------------------------------------------
-- Guards: only admin_ban_team sets the ban columns; a banned team and its roster are frozen.
create or replace function public.teams_ban_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.is_internal() then
    return coalesce(new, old);
  end if;
  if tg_op = 'UPDATE' and (new.banned_at is distinct from old.banned_at
      or new.banned_reason is distinct from old.banned_reason
      or new.banned_by is distinct from old.banned_by) then
    raise exception 'Use Ban team in the Control center' using errcode = '42501';
  end if;
  if tg_op = 'UPDATE' and old.banned_at is not null and not public.is_owner() then
    raise exception 'This team is banned from the league' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function public.teams_ban_guard() from public, anon, authenticated;
drop trigger if exists teams_ban_guard on public.teams;
create trigger teams_ban_guard before update on public.teams
  for each row execute function public.teams_ban_guard();

create or replace function public.team_members_banned_team()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.is_internal() or coalesce(current_setting('hal.team_delete', true), '') = 'on' then
    return coalesce(new, old);
  end if;
  if exists (select 1 from public.teams t where t.id = coalesce(new.team_id, old.team_id) and t.banned_at is not null) then
    raise exception 'This team is banned from the league: its roster is frozen' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function public.team_members_banned_team() from public, anon, authenticated;
drop trigger if exists team_members_banned_team on public.team_members;
create trigger team_members_banned_team before insert or update or delete on public.team_members
  for each row execute function public.team_members_banned_team();

create or replace function public.team_invites_banned_team()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_internal()
     and exists (select 1 from public.teams t where t.id = new.team_id and t.banned_at is not null) then
    raise exception 'This team is banned from the league' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.team_invites_banned_team() from public, anon, authenticated;
drop trigger if exists team_invites_banned_team on public.team_invites;
create trigger team_invites_banned_team before insert on public.team_invites
  for each row execute function public.team_invites_banned_team();

-- ---------------------------------------------------------------------------------------------
-- Matches a ban forfeits: not settled, not canceled, not disputed (a disputed match was played;
-- Staff settle it on the dispute as usual).
create or replace function public.team_ban_open_matches(p_team_id uuid)
returns setof public.matches
language sql
stable
security definer
set search_path = ''
as $$
  select m.* from public.matches m
   where p_team_id in (m.home_team_id, m.away_team_id)
     and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')
   order by m.scheduled_at, m.id;
$$;
revoke all on function public.team_ban_open_matches(uuid) from public, anon, authenticated;

-- What a ban would do (Control center drawer). Admins only.
create or replace function public.admin_team_ban_preview(p_team_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  t public.teams;
  v_season_status text;
begin
  if not public.is_owner() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into t from public.teams where id = p_team_id;
  if not found then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  select s.status::text into v_season_status from public.seasons s where s.id = t.season_id;

  return jsonb_build_object(
    'team', jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'status', t.status,
                               'season_status', v_season_status, 'banned_at', t.banned_at),
    'players', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id,
               'name', coalesce(p.activision_id, p.discord_username, 'Player'),
               'role', tm.role,
               'in_discord', p.discord_id is not null,
               'staff_role', (select sr.role::text from public.staff_roles sr where sr.user_id = p.id
                               order by sr.role limit 1),
               'is_me', p.id = (select auth.uid()))
             order by (p.id = t.captain_id) desc, tm.role, p.activision_id)
        from public.team_members tm
        join public.profiles p on p.id = tm.user_id
       where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency), '[]'::jsonb),
    'forfeits', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id,
               'label', public.audit_row_label('matches', m.id::text, null),
               'stage', m.stage, 'bracket_slot', m.bracket_slot, 'status', m.status)
             order by m.scheduled_at, m.id)
        from public.team_ban_open_matches(t.id) m), '[]'::jsonb),
    'disputed', (select count(*) from public.matches m
                  where t.id in (m.home_team_id, m.away_team_id) and m.status = 'disputed'),
    'channels', (case when t.discord_channel_id is not null then 1 else 0 end)
              + (case when t.discord_voice_channel_id is not null then 1 else 0 end)
              + (select count(*) from public.matches m
                  where t.id in (m.home_team_id, m.away_team_id)
                    and m.discord_match_channel_id is not null and m.discord_match_channel_closed_at is null)
  );
end;
$$;
revoke all on function public.admin_team_ban_preview(uuid) from public, anon;
grant execute on function public.admin_team_ban_preview(uuid) to authenticated;

-- The ban itself. Admins only; p_confirm must be the team's tag (case ignored).
create or replace function public.admin_ban_team(p_team_id uuid, p_reason text, p_confirm text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  t public.teams;
  m public.matches;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_players uuid[];
  v_staff text;
  v_forfeits int := 0;
  v_matches uuid[] := '{}';
begin
  if not public.is_owner() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into t from public.teams where id = p_team_id for update;
  if not found then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  if t.banned_at is not null then
    raise exception '% is already banned', t.name using errcode = 'P0001';
  end if;
  if lower(btrim(coalesce(p_confirm, ''))) <> lower(t.tag) then
    raise exception 'Type the team tag (%) to confirm', t.tag using errcode = 'P0001';
  end if;
  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
    raise exception 'Give a reason (3 to 500 characters). It is shown on the team page and in the audit log.'
      using errcode = 'P0001';
  end if;
  if exists (select 1 from public.seasons s where s.id = t.season_id and s.status = 'complete') then
    raise exception 'That season has ended' using errcode = 'P0001';
  end if;

  select array_agg(tm.user_id order by tm.joined_at) into v_players
    from public.team_members tm
   where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency;
  v_players := coalesce(v_players, '{}');
  if (select auth.uid()) = any (v_players) then
    raise exception 'You are on this team: another Admin has to ban it' using errcode = '42501';
  end if;
  select coalesce(p.activision_id, p.discord_username, 'A player') into v_staff
    from public.staff_roles sr join public.profiles p on p.id = sr.user_id
   where sr.user_id = any (v_players) limit 1;
  if v_staff is not null then
    raise exception '% has a staff role. Take it off on User roles first.', v_staff using errcode = 'P0001';
  end if;

  -- 1. Unplayed matches become forfeit losses (one audit row and Discord notice each, opponents advance).
  for m in select * from public.team_ban_open_matches(t.id) loop
    perform public.admin_forfeit_match(m.id, case when m.home_team_id = t.id then 'home' else 'away' end,
                                       'Team banned from the league: ' || v_reason);
    v_forfeits := v_forfeits + 1;
    v_matches := v_matches || m.id;
  end loop;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);

  -- 2. The team: marked banned, recruiting closed, pending invites canceled.
  update public.teams set banned_at = now(), banned_reason = v_reason, banned_by = (select auth.uid())
   where id = t.id;
  perform public.recruit_close(t.id, 'team_removed');
  update public.team_invites set status = 'cancelled', responded_at = now()
   where status = 'pending' and (team_id = t.id or user_id = any (v_players));

  -- 3. Players: permanent site ban, a public penalty row, free agent posts taken down.
  update public.profiles set banned_until = '9999-12-31 00:00:00+00' where id = any (v_players);
  insert into public.penalties (user_id, team_id, type, note, issued_by)
  select u, t.id, 'ban'::public.penalty_type,
         format('Banned permanently with %s [%s]: %s', t.name, t.tag, v_reason), (select auth.uid())
    from unnest(v_players) u;
  insert into public.penalties (user_id, team_id, type, note, issued_by)
  values (null, t.id, 'team_removal'::public.penalty_type,
          format('%s [%s] banned from the league: %s', t.name, t.tag, v_reason), (select auth.uid()));
  update public.free_agent_posts set active = false where user_id = any (v_players) and active;

  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values ((select auth.uid()), 'owner', 'team_banned', 'teams', t.id::text, null,
          jsonb_build_object('team', t.name, 'tag', t.tag, 'reason', v_reason,
                             'players', cardinality(v_players), 'forfeits', v_forfeits,
                             'match_ids', to_jsonb(v_matches)));

  -- 4. Discord: ban the members, delete the team's role and channels and its unarchived match channels.
  perform public.discord_sync_enqueue('team_banned', jsonb_build_object('team_id', t.id));

  return jsonb_build_object('players', cardinality(v_players), 'forfeits', v_forfeits);
end;
$$;
revoke all on function public.admin_ban_team(uuid, text, text) from public, anon;
grant execute on function public.admin_ban_team(uuid, text, text) to authenticated;

-- What discord-sync needs (service role): the banned members' Discord ids and the open match channels.
create or replace function public.team_ban_discord(p_team_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'banned', (select t.banned_at is not null from public.teams t where t.id = p_team_id),
    'reason', (select t.banned_reason from public.teams t where t.id = p_team_id),
    'members', coalesce((
      select jsonb_agg(jsonb_build_object('user_id', p.id, 'discord_id', p.discord_id))
        from public.team_members tm join public.profiles p on p.id = tm.user_id
       where tm.team_id = p_team_id and tm.left_at is null and not tm.is_emergency and p.discord_id is not null), '[]'::jsonb),
    'match_channels', coalesce((
      select jsonb_agg(jsonb_build_object('match_id', m.id, 'channel_id', m.discord_match_channel_id))
        from public.matches m
       where p_team_id in (m.home_team_id, m.away_team_id)
         and m.discord_match_channel_id is not null and m.discord_match_channel_closed_at is null), '[]'::jsonb));
$$;
revoke all on function public.team_ban_discord(uuid) from public, anon, authenticated;
grant execute on function public.team_ban_discord(uuid) to service_role;

-- Public: every banned team with its frozen roster, for the "Banned" marks across the site.
create or replace function public.banned_teams()
returns table (team_id uuid, season_id uuid, name text, tag text, banned_at timestamptz, reason text, user_ids uuid[])
language sql
stable
security definer
set search_path = ''
as $$
  select t.id, t.season_id, t.name, t.tag, t.banned_at, t.banned_reason,
         coalesce((select array_agg(tm.user_id) from public.team_members tm
                    where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency), '{}')
    from public.teams t
   where t.banned_at is not null
   order by t.banned_at desc;
$$;
revoke all on function public.banned_teams() from public;
grant execute on function public.banned_teams() to anon, authenticated;

-- Banned players never come back to the server: stop sweeping them every 2 minutes.
create or replace function public.discord_presence_sweep(p_limit integer default 10)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid;
  v_count integer := 0;
begin
  for v_user in
    select p.id
    from public.profiles p
    left join public.discord_presence dp on dp.user_id = p.id
    where p.discord_id is not null
      and (p.banned_until is null or p.banned_until < '9000-01-01')
      and (dp.user_id is null or (not dp.in_server and dp.checked_at < now() - interval '2 minutes'))
    order by
      exists (
        select 1
        from public.team_members tm
        join public.teams t on t.id = tm.team_id
        join public.seasons s on s.id = t.season_id
        where tm.user_id = p.id
          and tm.left_at is null
          and t.status <> 'removed'
          and t.banned_at is null
          and s.status in ('signups', 'regular', 'playoffs')
      ) desc,
      dp.checked_at asc nulls first
    limit greatest(1, least(p_limit, 50))
  loop
    perform public.discord_sync_enqueue('user_sync', jsonb_build_object('user_id', v_user));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- A banned team is never seeded when the bracket builds itself (its regular-season record stays).
create or replace function public.playoff_auto_generate(p_season_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_seeds uuid[];
  v_division uuid;
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  perform pg_advisory_xact_lock(hashtextextended('playoff_auto:' || p_season_id::text, 0));
  if not exists (select 1 from public.seasons where id = p_season_id and status in ('regular', 'playoffs'))
     or exists (select 1 from public.playoff_brackets where season_id = p_season_id)
     or not exists (select 1 from public.matches where season_id = p_season_id and stage = 'regular' and status <> 'cancelled')
     or public.regular_matches_left(p_season_id) > 0
     or exists (select 1 from public.matches where season_id = p_season_id and stage = 'playoff' and bracket_slot is null and status <> 'cancelled') then
    return false;
  end if;
  select array_agg(team_id order by rank) into v_seeds
    from (select ds.team_id, ds.rank from public.division_standings(p_season_id) ds
           where not exists (select 1 from public.teams bt where bt.id = ds.team_id and bt.banned_at is not null)
           order by ds.rank limit 8) x;
  if coalesce(cardinality(v_seeds), 0) < 8 then
    return false;
  end if;
  select division_id into v_division from public.teams where id = v_seeds[1];

  perform set_config('hal.no_audit', 'on', true);
  insert into public.playoff_brackets (season_id, division_id, format, seeds, deadlines, created_by)
  values (p_season_id, v_division, 'single_elim_8', v_seeds, public.playoff_night(p_season_id), null);
  perform set_config('hal.no_audit', v_prev_audit, true);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (null, 'system', 'insert', 'playoff_brackets', p_season_id::text, null,
          jsonb_build_object('seeds', to_jsonb(v_seeds), 'deadlines', public.playoff_night(p_season_id),
                             'reason', 'Every regular-season match is settled: the top 8 in the standings are seeded'));
  perform public.playoff_advance(p_season_id);
  return true;
end;
$$;

-- Readable audit line (the reason is public).
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action = ''team_banned'' then\n'
    '      public.role_label(coalesce(p_actor_role, ''owner'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || '' banned '' || coalesce(p_new ->> ''team'', ''a team'') || '' ['' || coalesce(p_new ->> ''tag'', ''?'') || '']''\n'
    '      || '' from the league: '' || coalesce(p_new ->> ''players'', ''0'') || '' players banned, ''\n'
    '      || coalesce(p_new ->> ''forfeits'', ''0'') || '' unplayed matches forfeited. Reason: '' || coalesce(p_new ->> ''reason'', '''')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
