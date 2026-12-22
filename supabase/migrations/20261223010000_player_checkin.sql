-- Player check-in (Season 2 match week, step 2; docs/season2-match-week-plan.md section 2): in matches with
-- `schedule_by`, every player checks in for themselves, from the moment the match has a time until it starts.
-- Each team needs 4. After the start only Staff add someone, with a public reason. An approved emergency sub
-- counts as checked in. A new match time clears every check-in. Matches without `schedule_by` (Season 1,
-- preseason, playoffs) keep the captain's check-in 15 minutes before the match (public.checkins).

create table public.player_checkins (
  match_id uuid not null references public.matches (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,
  checked_in_at timestamptz not null default now(),
  source public.submission_source not null default 'site',
  -- Set when Staff checked them in.
  added_by uuid references public.profiles (id) on delete set null,
  -- Taken back. Kept as a row: realtime can't filter deletes by match.
  withdrawn_at timestamptz,
  primary key (match_id, user_id)
);
create index player_checkins_user_idx on public.player_checkins (user_id);
create index player_checkins_team_idx on public.player_checkins (team_id);
create index player_checkins_added_by_idx on public.player_checkins (added_by) where added_by is not null;
comment on table public.player_checkins is
  'Players who checked in for a match themselves (matches with schedule_by). Written only by player_check_in(_as) and admin_set_checkin. Not on the audit trigger: Staff changes write their own row.';

alter table public.player_checkins enable row level security;
revoke all on public.player_checkins from anon, authenticated;
grant select (match_id, user_id, team_id, checked_in_at, source, withdrawn_at) on public.player_checkins to authenticated;
create policy "player_checkins: teams, casters and staff read" on public.player_checkins
  for select to authenticated using ((select public.is_stats_staff()) or public.is_party_to_match(match_id));

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.player_checkins;
  end if;
end $$;

-- Who may play in the match: checked in, or an approved emergency sub. Also right after the match, when
-- someone has left the team since.
create function public.match_checked_in(p_match_id uuid)
returns table (user_id uuid, team_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select c.user_id, c.team_id
    from public.player_checkins c
    join public.matches m on m.id = c.match_id and c.team_id in (m.home_team_id, m.away_team_id)
   where c.match_id = p_match_id and c.withdrawn_at is null
  union
  select r.user_id, r.team_id
    from public.roster_requests r
   where r.match_id = p_match_id and r.type = 'emergency_sub' and r.status = 'approved';
$$;

-- Everyone who can check in now (rosters without managers, banned players and players marked out) and the
-- approved emergency subs, with their check-in.
create function public.checkin_people(p_match_id uuid)
returns table (user_id uuid, team_id uuid, is_emergency boolean, checked_in boolean, checked_in_at timestamptz, by_staff boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select tm.user_id, tm.team_id, tm.is_emergency,
         tm.is_emergency or c.user_id is not null, c.checked_in_at, coalesce(c.added_by is not null, false)
    from public.matches m
    join public.team_members tm on tm.team_id in (m.home_team_id, m.away_team_id)
    join public.profiles p on p.id = tm.user_id
    left join public.player_checkins c
      on c.match_id = m.id and c.user_id = tm.user_id and c.team_id = tm.team_id and c.withdrawn_at is null
   where m.id = p_match_id
     and tm.left_at is null
     and (p.banned_until is null or p.banned_until <= now())
     and ((not tm.is_emergency and tm.role <> 'manager') or tm.emergency_match_id = m.id)
     and not exists (select 1 from public.match_absences a where a.match_id = m.id and a.user_id = tm.user_id);
$$;

-- The team is ready: its captain checked it in (older matches), or 4 players are in.
create function public.team_checked_in(p_match_id uuid, p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.checkins c where c.match_id = p_match_id and c.team_id = p_team_id)
      or (select count(distinct x.user_id) >= 4 from public.checkin_people(p_match_id) x where x.team_id = p_team_id and x.checked_in);
$$;

-- Everything the post, the card and the stat sheet show. Null = the match has the captain's check-in, or no time yet.
create function public.checkin_state(p_match_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
           'key', extract(epoch from m.scheduled_at)::bigint,
           'open', m.status in ('scheduled', 'checkin_open') and now() < m.scheduled_at,
           'status', m.status,
           'people', coalesce((
             select jsonb_agg(jsonb_build_object('id', x.user_id, 'team_id', x.team_id, 'discord_username', p.discord_username,
                                                 'activision_id', p.activision_id, 'emergency', x.is_emergency, 'checked_in', x.checked_in,
                                                 'at', x.checked_in_at, 'by_staff', x.by_staff)
                              order by x.checked_in desc, x.checked_in_at, lower(coalesce(p.discord_username, p.activision_id)))
               from public.checkin_people(p_match_id) x join public.profiles p on p.id = x.user_id), '[]'),
           'may_play', coalesce((
             select jsonb_agg(jsonb_build_object('id', y.user_id, 'team_id', y.team_id)) from public.match_checked_in(p_match_id) y), '[]'))
    from public.matches m
   where m.id = p_match_id and m.schedule_by is not null and not m.time_tbd;
$$;

-- The site's read: the two teams, casters and staff.
create function public.match_checkin_state(p_match_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (public.is_stats_staff() or public.is_party_to_match(p_match_id)) then
    raise exception 'Only the two teams, casters and League Staff can see check-ins' using errcode = '42501';
  end if;
  return public.checkin_state(p_match_id);
end;
$$;

create function public.checkin_changed(p_match_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  select public.discord_sync_enqueue('checkin_changed', jsonb_build_object('match_id', p_match_id));
$$;

-- A player checks in, or takes it back. Returns {checked_in, team_id, count}.
create function public.player_check_in_as(p_actor uuid, p_match_id uuid, p_in boolean, p_source public.submission_source default 'site')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_team uuid;
  v_role public.member_role;
  v_emergency boolean;
begin
  -- Shared: teammates check in side by side, but a new match time waits (and then clears them all).
  select * into m from public.matches where id = p_match_id for share;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if m.schedule_by is null then
    raise exception 'In this match your captain checks in the team' using errcode = 'P0001';
  end if;
  select tm.team_id, tm.role, tm.is_emergency into v_team, v_role, v_emergency
    from public.team_members tm
   where tm.user_id = p_actor and tm.left_at is null and tm.team_id in (m.home_team_id, m.away_team_id)
     and (not tm.is_emergency or tm.emergency_match_id = m.id)
   order by tm.is_emergency desc
   limit 1;
  if v_team is null then
    raise exception 'Only players on the two teams can check in' using errcode = '42501';
  end if;
  if m.time_tbd then
    raise exception 'Check-in opens once the match has a time' using errcode = 'P0001';
  end if;
  if v_emergency then
    raise exception 'You''re already in: an approved emergency sub counts as checked in' using errcode = 'P0001';
  end if;
  if m.status not in ('scheduled', 'checkin_open') then
    raise exception 'Check-in is closed for this match' using errcode = 'P0001';
  end if;
  if now() >= m.scheduled_at then
    raise exception 'Check-in closed when the match started. Only Staff can change it now.' using errcode = 'P0001';
  end if;

  if p_in then
    if v_role = 'manager' then
      raise exception 'You''re the team''s manager. A manager plays only as an approved emergency sub.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.profiles where id = p_actor and banned_until > now()) then
      raise exception 'You''re banned from league matches' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.match_absences where match_id = p_match_id and user_id = p_actor) then
      raise exception 'Your captain marked you out for this match. Ask them to undo that first.' using errcode = 'P0001';
    end if;
    insert into public.player_checkins as c (match_id, user_id, team_id, source)
    values (p_match_id, p_actor, v_team, p_source)
    on conflict (match_id, user_id) do update
      set team_id = excluded.team_id, checked_in_at = now(), source = excluded.source, added_by = null, withdrawn_at = null
      where c.withdrawn_at is not null or c.team_id <> excluded.team_id;
  else
    update public.player_checkins set withdrawn_at = now()
     where match_id = p_match_id and user_id = p_actor and withdrawn_at is null;
  end if;
  if found then
    perform public.checkin_changed(p_match_id);
  end if;
  return jsonb_build_object('checked_in', p_in, 'team_id', v_team,
    'count', (select count(*) from public.checkin_people(p_match_id) x where x.team_id = v_team and x.checked_in));
end;
$$;

create function public.player_check_in(p_match_id uuid, p_in boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in to check in' using errcode = '42501';
  end if;
  return public.player_check_in_as((select auth.uid()), p_match_id, p_in, 'site');
end;
$$;

-- Staff add a player (also after the start) or take one off, with a public reason. Recusal applies.
create function public.admin_set_checkin(p_match_id uuid, p_user_id uuid, p_in boolean, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_team uuid;
begin
  m := public.desk_match_for_update(p_match_id, p_reason);
  if m.schedule_by is null or m.time_tbd then
    raise exception 'Players don''t check in for themselves in this match' using errcode = 'P0001';
  end if;
  if m.status in ('forfeit', 'cancelled') then
    raise exception 'This match was %', case m.status when 'forfeit' then 'forfeited' else 'canceled' end using errcode = 'P0001';
  end if;

  if p_in then
    select x.team_id into v_team from public.checkin_people(p_match_id) x where x.user_id = p_user_id and not x.is_emergency;
    if not found then
      raise exception 'Only players on one of the two rosters can be added, and not the manager, a banned player or someone marked out' using errcode = 'P0001';
    end if;
    insert into public.player_checkins as c (match_id, user_id, team_id, added_by)
    values (p_match_id, p_user_id, v_team, (select auth.uid()))
    on conflict (match_id, user_id) do update
      set team_id = excluded.team_id, checked_in_at = now(), source = 'site', added_by = excluded.added_by, withdrawn_at = null
      where c.withdrawn_at is not null or c.team_id <> excluded.team_id;
    if not found then
      raise exception 'They''re already checked in' using errcode = 'P0001';
    end if;
  else
    update public.player_checkins set withdrawn_at = now()
     where match_id = p_match_id and user_id = p_user_id and withdrawn_at is null
     returning team_id into v_team;
    if not found then
      raise exception 'They aren''t checked in' using errcode = 'P0001';
    end if;
  end if;

  perform public.desk_audit(case when p_in then 'checkin_added' else 'checkin_removed' end, p_match_id, null,
    jsonb_build_object('user_id', p_user_id, 'team_id', v_team, 'reason', btrim(p_reason)));
  perform public.checkin_changed(p_match_id);
  -- The alert about players who weren't checked in may be settled now.
  if exists (select 1 from public.caster_stat_sheets where match_id = p_match_id) then
    perform public.enqueue_notification('sheet_unchecked', jsonb_build_object('match_id', p_match_id));
  end if;
end;
$$;

-- Players on the caster's sheet who weren't checked in for the team they played for.
create function public.sheet_unchecked_players(p_match_id uuid)
returns table (name text, team_id uuid, maps integer[])
language sql
stable
security definer
set search_path = ''
as $$
  with lines as (
    select 'd:' || c.discord_id as who, c.user_id, c.team_id, c.map_number,
           coalesce(p.activision_id, s.display_name, p.discord_username, 'Player') as name
      from public.caster_map_stats c
      left join public.profiles p on p.id = c.user_id
      left join public.server_members s on s.discord_id = c.discord_id
     where c.match_id = p_match_id
    union all
    select 'i:' || i.imported_player_id, ip.user_id, i.team_id, i.map_number, coalesce(p.activision_id, ip.name)
      from public.imported_map_stats i
      join public.imported_players ip on ip.id = i.imported_player_id
      left join public.profiles p on p.id = ip.user_id
     where i.match_id = p_match_id and i.from_sheet
  )
  select min(l.name), l.team_id, array_agg(distinct l.map_number::integer order by l.map_number::integer)
    from lines l
    join public.matches m on m.id = p_match_id and m.schedule_by is not null
   where not exists (select 1 from public.match_checked_in(p_match_id) x where x.user_id = l.user_id and x.team_id = l.team_id)
   group by l.who, l.team_id
   order by 2, 1;
$$;

-- A new time (or other teams): everyone checks in again, and the reminders start over.
create function public.matches_clear_player_checkins()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.scheduled_at <> old.scheduled_at or new.time_tbd <> old.time_tbd
     or new.home_team_id <> old.home_team_id or new.away_team_id <> old.away_team_id then
    delete from public.player_checkins where match_id = new.id;
    delete from public.bot_events
     where match_id = new.id and kind in ('reminder_24h', 'reminder_1h', 'checkin_missing', 'checkin_missing_admin');
  end if;
  perform public.checkin_changed(new.id);
  return null;
end;
$$;
create trigger zz_matches_clear_player_checkins
  after update of scheduled_at, time_tbd, home_team_id, away_team_id, status on public.matches
  for each row
  when (new.schedule_by is not null and (new.scheduled_at <> old.scheduled_at or new.time_tbd <> old.time_tbd
        or new.home_team_id <> old.home_team_id or new.away_team_id <> old.away_team_id or new.status <> old.status))
  execute function public.matches_clear_player_checkins();

-- Someone marked out can't be checked in, so the post changes too.
create function public.match_absences_checkin_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.matches where id = coalesce(new.match_id, old.match_id) and schedule_by is not null and not time_tbd) then
    perform public.checkin_changed(coalesce(new.match_id, old.match_id));
  end if;
  return null;
end;
$$;
create trigger zz_match_absences_checkin_changed after insert or delete on public.match_absences
  for each row execute function public.match_absences_checkin_changed();

-- ---- Existing functions ------------------------------------------------------------------------------------

-- No captain check-in where the players do it themselves.
CREATE OR REPLACE FUNCTION public.checkins_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_match public.matches;
  v_ok int;
  v_staff boolean;
begin
  select * into v_match from public.matches where id = new.match_id;
  if v_match.schedule_by is not null then
    raise exception 'Every player checks in for themselves in this match' using errcode = 'P0001';
  end if;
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
$function$;

-- A team counts as absent until it is checked in either way.
CREATE OR REPLACE FUNCTION public.veto_play_absent(p_match_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v public.map_vetoes;
begin
  for i in 0 .. 50 loop
    select * into v from public.map_vetoes where match_id = p_match_id;
    exit when not found or v.status <> 'running' or v.paused_at is not null or v.manual_start
      or public.team_checked_in(p_match_id, public.veto_turn_team(v));
    perform public.veto_apply(p_match_id, null, null, false);
  end loop;
end;
$function$;

-- With player check-in the veto starts 15 minutes before the match once both teams have 4 (or at the start), not at the last check-in, which can be days earlier.
CREATE OR REPLACE FUNCTION public.veto_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  v_n integer := 0;
begin
  for v_id in
    select m.id from public.matches m
      join public.seasons s on s.id = m.season_id and s.map_veto_enabled
     where (m.scheduled_at <= now()
            or (m.schedule_by is not null and m.scheduled_at <= now() + interval '15 minutes'
                and public.team_checked_in(m.id, m.home_team_id) and public.team_checked_in(m.id, m.away_team_id)))
       and m.scheduled_at > now() - interval '30 minutes'
       and m.status in ('scheduled', 'checkin_open') and not m.time_tbd
       and not (m.stage = 'playoff' and m.playoff_round > 1 and m.scheduled_at = m.default_at)
       and not exists (select 1 from public.map_vetoes v where v.match_id = m.id)
  loop
    begin
      if public.veto_start(v_id) then v_n := v_n + 1; end if;
    exception when others then
      raise warning 'veto_tick: could not start %: %', v_id, sqlerrm;
    end;
  end loop;
  for v_id in select match_id from public.map_vetoes where status = 'running' and step_ends_at <= now() loop
    begin
      if public.veto_expire(v_id) then v_n := v_n + 1; end if;
    exception when others then
      raise warning 'veto_tick: could not play %: %', v_id, sqlerrm;
    end;
  end loop;
  return v_n;
end;
$function$;

-- A match with player check-in stays "scheduled" while it is played.
CREATE OR REPLACE FUNCTION public.admin_overhaul_team(p_team_id uuid, p_reason text, p_confirm text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  t public.teams;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_players uuid[];
  v_names jsonb;
  v_imported int;
  v_proposal uuid;
begin
  if not public.is_owner() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into t from public.teams where id = p_team_id for update;
  if not found then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  if t.banned_at is not null then
    raise exception '% is banned from the league: its roster is frozen', t.name using errcode = 'P0001';
  end if;
  if t.status = 'removed' then
    raise exception 'This team has been removed from the league' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.seasons s where s.id = t.season_id and s.status = 'complete') then
    raise exception 'That season has ended' using errcode = 'P0001';
  end if;
  if lower(btrim(coalesce(p_confirm, ''))) <> lower(t.tag) then
    raise exception 'Type the team tag (%) to confirm', t.tag using errcode = 'P0001';
  end if;
  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
    raise exception 'Give a reason (3 to 500 characters). It is shown in the public audit log.' using errcode = 'P0001';
  end if;

  select coalesce(array_agg(tm.user_id), '{}'),
         coalesce(jsonb_agg(coalesce(p.activision_id, 'Player') order by (tm.user_id = t.captain_id) desc, tm.role, p.activision_id), '[]'::jsonb)
    into v_players, v_names
    from public.team_members tm join public.profiles p on p.id = tm.user_id
   where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency;
  if (select auth.uid()) = any (v_players) then
    raise exception 'You are on this team: another Admin has to overhaul it' using errcode = '42501';
  end if;
  if cardinality(v_players) = 0 and public.imported_spots(t.id) = 0 then
    raise exception 'This roster is already empty' using errcode = 'P0001';
  end if;
  -- The old roster is checked in or playing (or owes a report): swapping it now would mix two teams in one match.
  if exists (select 1 from public.matches m
              where t.id in (m.home_team_id, m.away_team_id) 
                and (m.status in ('checkin_open', 'live', 'awaiting_reports')
                     or (m.schedule_by is not null and m.status = 'scheduled' and not m.time_tbd and m.scheduled_at <= now()))) then
    raise exception 'This team has a match under way. Settle it first, then overhaul the team.' using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);

  -- 1. What the old captains left open.
  perform public.recruit_close(t.id, 'admin');
  update public.team_invites set status = 'cancelled', responded_at = now()
   where status = 'pending' and team_id = t.id;
  for v_proposal in
    update public.match_time_proposals
       set status = 'cancelled', responded_by = (select auth.uid()), responded_at = now()
     where team_id = t.id and status = 'pending'
    returning id
  loop
    perform public.enqueue_notification('match_time_proposal',
      jsonb_build_object('event', 'answered', 'proposal_id', v_proposal, 'quiet', true));
  end loop;
  update public.reschedule_requests set status = 'cancelled', responded_at = now()
   where requested_by_team_id = t.id and status = 'pending';
  update public.roster_requests set status = 'denied', reviewed_by = (select auth.uid()), reviewed_at = now()
   where team_id = t.id and type = 'emergency_sub' and status = 'pending';

  -- 2. Captaincy first, so nobody is promoted on the way out.
  update public.teams set captain_id = null, co_captain_id = null where id = t.id;
  perform set_config('hal.internal', '', true);

  -- 3. Everyone off the roster (manager and emergency subs for unplayed matches included). The usual
  --    triggers make them free agents, take their Discord roles off and write the Transactions feed.
  update public.team_members tm set left_at = now()
   where tm.team_id = t.id and tm.left_at is null
     and (not tm.is_emergency
          or exists (select 1 from public.matches m where m.id = tm.emergency_match_id and m.status = 'scheduled'));

  -- 4. Spots held by imported players who never signed in (their stats stay).
  update public.imported_players
     set team_id = null, role = null, is_captain = false,
         note = left(concat_ws(' · ', note, 'Removed from the roster of ' || t.name || ' (overhaul)'), 500)
   where team_id = t.id and user_id is null;
  get diagnostics v_imported = row_count;
  perform set_config('hal.no_audit', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values ((select auth.uid()), 'owner', 'team_overhauled', 'teams', t.id::text,
          jsonb_build_object('players', v_names),
          jsonb_build_object('team', t.name, 'tag', t.tag, 'reason', v_reason,
                             'released', cardinality(v_players) + v_imported));

  return jsonb_build_object('released', cardinality(v_players), 'imported', v_imported);
end;
$function$;

-- Player check-ins are league history too.
CREATE OR REPLACE FUNCTION public.account_history(p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select nullif(concat_ws(', ',
    case when exists (select 1 from public.player_map_stats where user_id = p_user)
           or exists (select 1 from public.caster_map_stats where user_id = p_user)
           or exists (select 1 from public.imported_players where user_id = p_user) then 'match stats' end,
    case when exists (select 1 from public.caster_stat_sheets where entered_by = p_user) then 'stat sheets they entered' end,
    case when exists (select 1 from public.report_submissions where submitted_by = p_user) then 'match reports' end,
    case when exists (select 1 from public.checkins where captain_id = p_user)
           or exists (select 1 from public.player_checkins where p_user in (user_id, added_by)) then 'check-ins' end,
    case when exists (select 1 from public.disputes where opened_by = p_user)
           or exists (select 1 from public.dispute_evidence where added_by = p_user)
           or exists (select 1 from public.dispute_comments where author_id = p_user) then 'disputes' end,
    case when exists (select 1 from public.reschedule_requests where requested_by = p_user) then 'reschedule requests' end,
    case when exists (select 1 from public.roster_requests where requested_by = p_user) then 'emergency sub requests' end,
    case when exists (select 1 from public.penalties where issued_by = p_user) then 'penalties they issued' end,
    case when exists (select 1 from public.teams where captain_id = p_user) then 'a team they captain' end,
    case when exists (select 1 from public.eights_players where user_id = p_user) then '8s matches' end
  ), '');
$function$;

-- The "match time set" notice asks for the check-in.
CREATE OR REPLACE FUNCTION public.notice_match_time_set(p_match uuid, p_body text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_rows integer;
begin
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
  select u.uid, 'match_time_set',
         format('mtime:%s:%s', m.id, extract(epoch from m.scheduled_at)::bigint),
         'Match time set: ' || h.tag || ' vs ' || a.tag, p_body || case when m.schedule_by is not null then ' Check in if you can play.' else '' end,
         '/matches/' || m.id || case when m.schedule_by is not null then '#check-in' else '' end,
         case when u.team = m.home_team_id then h.logo_url else a.logo_url end, m.scheduled_at
    from public.matches m
    join public.teams h on h.id = m.home_team_id
    join public.teams a on a.id = m.away_team_id
    cross join lateral (
      select x.uid, m.home_team_id as team from public.notice_team_members(m.home_team_id) as x(uid)
      union
      select x.uid, m.away_team_id from public.notice_team_members(m.away_team_id) as x(uid)
      union
      select rr.user_id, rr.team_id from public.roster_requests rr
       where rr.match_id = m.id and rr.type = 'emergency_sub' and rr.status = 'approved') u
   where m.id = p_match and not m.time_tbd and m.status in ('scheduled', 'checkin_open')
  on conflict (user_id, ref_key) do nothing;
  get diagnostics v_rows = row_count;
  return v_rows;
end;
$function$;

-- Flags players who were not checked in.
CREATE OR REPLACE FUNCTION public.caster_save_stats(p_match_id uuid, p_sheet jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  m public.matches;
  v_maps jsonb := coalesce(p_sheet -> 'maps', '[]'::jsonb);
  v_map jsonb;
  v_p jsonb;
  v_n int;
  v_side text;
  v_key text;
  v_seen_maps int[] := '{}';
  v_seen_keys text[];
  v_name text;
  v_new jsonb := '{}'::jsonb; -- lower(name) -> the key of the player added for it
  v_id uuid;
  v_team uuid;
  v_home int;
  v_away int;
  v_shots jsonb := '{}'::jsonb;
  v_path text;
  v_warnings text[] := '{}';
  v_lines int := 0;
  v_notes text := nullif(btrim(coalesce(p_sheet ->> 'notes', '')), '');
  v_role text;
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not (public.is_caster() or public.is_admin()) then
    raise exception 'Only casters, Admin and Staff can enter stats' using errcode = '42501';
  end if;
  if public.is_party_to_match(p_match_id) and not public.is_owner() then
    raise exception 'Recused: you can''t enter stats for your own team''s match' using errcode = '42501';
  end if;
  if not public.can_enter_stats(p_match_id) then
    raise exception 'Another caster has this match. Ask them, or Admin/Staff, to enter the stats' using errcode = '42501';
  end if;
  if m.status in ('cancelled', 'forfeit') then
    raise exception 'This match has no stats: it was %', case m.status when 'forfeit' then 'forfeited' else 'canceled' end using errcode = 'P0001';
  end if;
  if (m.time_tbd or m.scheduled_at > now())
     and not exists (select 1 from public.match_maps mm where mm.match_id = m.id) then
    raise exception 'Stats can be entered once the match has started' using errcode = 'P0001';
  end if;
  if jsonb_typeof(v_maps) <> 'array' then
    raise exception 'Malformed sheet' using errcode = 'P0001';
  end if;
  if v_notes is not null and length(v_notes) > 1000 then
    raise exception 'Notes are limited to 1000 characters' using errcode = 'P0001';
  end if;

  -- Validate everything before writing anything.
  for v_map in select * from jsonb_array_elements(v_maps) loop
    v_n := (v_map ->> 'number')::int;
    if v_n is null or v_n < 1 or v_n > m.best_of then
      raise exception 'Map numbers go from 1 to %', m.best_of using errcode = 'P0001';
    end if;
    if v_n = any (v_seen_maps) then
      raise exception 'Map % is in the sheet twice', v_n using errcode = 'P0001';
    end if;
    v_seen_maps := v_seen_maps || v_n;
    v_seen_keys := '{}';
    v_home := 0;
    v_away := 0;
    for v_p in select * from jsonb_array_elements(coalesce(v_map -> 'players', '[]'::jsonb)) loop
      v_key := v_p ->> 'key';
      v_side := v_p ->> 'side';
      if coalesce(v_key, '') = '' then
        raise exception 'Map %: choose a player for every row', v_n using errcode = 'P0001';
      end if;
      if v_key like 'new:%' then
        v_name := btrim(regexp_replace(coalesce(v_p ->> 'name', ''), '\s+', ' ', 'g'));
        if length(v_name) not between 2 and 40 then
          raise exception 'Map %: a player added by name needs a name of 2 to 40 characters', v_n using errcode = 'P0001';
        end if;
        v_key := 'new:' || lower(v_name);
      else
        v_key := public.stat_sheet_key(v_key);
        if v_key is null then
          raise exception 'Map %: unknown player. Pick them from the list', v_n using errcode = 'P0001';
        end if;
      end if;
      if v_side not in ('home', 'away') then
        raise exception 'Map %: every player needs a side', v_n using errcode = 'P0001';
      end if;
      if v_key = any (v_seen_keys) then
        raise exception 'Map %: a player is listed twice', v_n using errcode = 'P0001';
      end if;
      v_seen_keys := v_seen_keys || v_key;
      if coalesce(jsonb_typeof(v_p -> 'kills'), '') <> 'number' or coalesce(jsonb_typeof(v_p -> 'deaths'), '') <> 'number' then
        raise exception 'Map %: kills and deaths are whole numbers from 0 to 300', v_n using errcode = 'P0001';
      end if;
      if (v_p ->> 'kills')::numeric <> trunc((v_p ->> 'kills')::numeric)
         or (v_p ->> 'deaths')::numeric <> trunc((v_p ->> 'deaths')::numeric)
         or (v_p ->> 'kills')::numeric not between 0 and 300
         or (v_p ->> 'deaths')::numeric not between 0 and 300 then
        raise exception 'Map %: kills and deaths are whole numbers from 0 to 300', v_n using errcode = 'P0001';
      end if;
      if v_side = 'home' then v_home := v_home + 1; else v_away := v_away + 1; end if;
    end loop;
    if v_home < 1 or v_away < 1 then
      raise exception 'Map %: enter at least one player for each team', v_n using errcode = 'P0001';
    end if;
    if v_home > 4 or v_away > 4 then
      raise exception 'Map %: at most 4 players per team', v_n using errcode = 'P0001';
    end if;
    if v_home < 4 or v_away < 4 then
      v_warnings := v_warnings || format('Map %s has %s and %s players (4 each expected).', v_n, v_home, v_away);
    end if;

    if jsonb_typeof(coalesce(v_map -> 'screenshots', '[]'::jsonb)) <> 'array'
       or jsonb_array_length(coalesce(v_map -> 'screenshots', '[]'::jsonb)) > 6 then
      raise exception 'Map %: at most 6 screenshots', v_n using errcode = 'P0001';
    end if;
    for v_path in select jsonb_array_elements_text(coalesce(v_map -> 'screenshots', '[]'::jsonb)) loop
      if v_path not like format('casters/%s/map%s-%%', p_match_id, v_n)
         or not exists (select 1 from storage.objects o where o.bucket_id = 'screenshots' and o.name = v_path) then
        raise exception 'Map %: upload screenshots through the stats page', v_n using errcode = 'P0001';
      end if;
    end loop;
    if jsonb_array_length(coalesce(v_map -> 'screenshots', '[]'::jsonb)) > 0 then
      v_shots := v_shots || jsonb_build_object(v_n::text, v_map -> 'screenshots');
    end if;
  end loop;

  -- A caster who enters stats for an unclaimed match takes it (like set_vod).
  if m.broadcast_by is null and not public.is_admin() then
    update public.matches set broadcast_by = v_uid where id = p_match_id;
  end if;

  -- Players added by name: one imported_players row per name on this sheet (its own public audit row).
  for v_p in select pl from jsonb_array_elements(v_maps) mp
             cross join lateral jsonb_array_elements(coalesce(mp -> 'players', '[]'::jsonb)) pl
              where pl ->> 'key' like 'new:%' loop
    v_name := btrim(regexp_replace(v_p ->> 'name', '\s+', ' ', 'g'));
    if not v_new ? lower(v_name) then
      v_id := gen_random_uuid();
      insert into public.imported_players (id, external_key, name, source) values (v_id, 'sheet:' || v_id, v_name, 'sheet');
      v_new := v_new || jsonb_build_object(lower(v_name), 'i:' || v_id);
    end if;
  end loop;

  -- Replace: derived row writes skip the per-row audit; one summary row is written below.
  perform set_config('hal.no_audit', 'on', true);
  delete from public.caster_map_stats where match_id = p_match_id;
  delete from public.imported_map_stats where match_id = p_match_id and from_sheet;
  if jsonb_array_length(v_maps) = 0 then
    delete from public.caster_stat_sheets where match_id = p_match_id;
  else
    for v_map in select * from jsonb_array_elements(v_maps) loop
      v_n := (v_map ->> 'number')::int;
      for v_p in select * from jsonb_array_elements(coalesce(v_map -> 'players', '[]'::jsonb)) loop
        v_key := v_p ->> 'key';
        v_key := case when v_key like 'new:%'
                      then v_new ->> lower(btrim(regexp_replace(v_p ->> 'name', '\s+', ' ', 'g')))
                      else public.stat_sheet_key(v_key) end;
        v_team := case v_p ->> 'side' when 'home' then m.home_team_id else m.away_team_id end;
        if v_key like 'i:%' then
          insert into public.imported_map_stats (match_id, map_number, team_id, imported_player_id, kills, deaths, from_sheet)
          values (p_match_id, v_n, v_team, substr(v_key, 3)::uuid, (v_p ->> 'kills')::int, (v_p ->> 'deaths')::int, true);
        else
          insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths, entered_by)
          values (p_match_id, v_n, v_team, v_key, (select p.id from public.profiles p where p.discord_id = v_key),
                  (v_p ->> 'kills')::int, (v_p ->> 'deaths')::int, v_uid);
        end if;
        v_lines := v_lines + 1;
      end loop;
    end loop;

    insert into public.caster_stat_sheets (match_id, entered_by, screenshot_paths, notes, saved_at)
    values (p_match_id, v_uid, v_shots, v_notes, now())
    on conflict (match_id) do update
       set entered_by = excluded.entered_by,
           screenshot_paths = excluded.screenshot_paths,
           notes = excluded.notes,
           saved_at = excluded.saved_at;
  end if;
  perform set_config('hal.no_audit', v_prev, true);

  -- Someone added by name who is on no sheet any more (a typo, or really someone else) goes away.
  delete from public.imported_players ip
   where ip.source = 'sheet' and ip.user_id is null
     and not exists (select 1 from public.imported_map_stats i where i.imported_player_id = ip.id)
     and not exists (select 1 from public.imported_player_claims c where c.imported_player_id = ip.id);

  select r.role::text into v_role
    from public.staff_roles r
   where r.user_id = v_uid
   order by case r.role when 'owner' then 1 when 'admin' then 2 else 3 end
   limit 1;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (v_uid, v_role, case when jsonb_array_length(v_maps) = 0 then 'stats_cleared' else 'stats_saved' end,
          'caster_stat_sheets', p_match_id::text, null,
          jsonb_build_object('maps', jsonb_array_length(v_maps), 'lines', v_lines));

  -- The #results post shows the top performer: refresh it once the result stands.
  if m.status = 'confirmed' then
    perform public.enqueue_notification('match_result', jsonb_build_object('match_id', p_match_id, 'status', m.status, 'reason', 'stats'));
  end if;

  -- Only checked-in players may play (matches with player check-in). Staff are told in #admin-only.
  if m.schedule_by is not null then
    v_warnings := v_warnings || array(
      select format('%s [%s] wasn''t checked in (map %s). Staff have been told.', u.name, t.tag, array_to_string(u.maps, ', '))
        from public.sheet_unchecked_players(p_match_id) u join public.teams t on t.id = u.team_id);
    perform public.enqueue_notification('sheet_unchecked', jsonb_build_object('match_id', p_match_id));
  end if;

  return jsonb_build_object('maps', jsonb_array_length(v_maps), 'lines', v_lines, 'warnings', to_jsonb(v_warnings));
end;
$function$;

-- Readable lines for Staff check-in changes.
CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when p_action in ('checkin_added', 'checkin_removed') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'checkin_added' then ' checked in ' else ' took back the check-in of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || coalesce(' (' || (select t.tag from public.teams t where t.id::text = p_new ->> 'team_id') || ')', '')
      || ' for ' || public.audit_row_label('matches', p_row_id, null)
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('integrity_cleared', 'integrity_restricted', 'integrity_lifted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'integrity_cleared' then 'reviewed ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player') || ': no action'
           when 'integrity_restricted' then 'restricted ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || ' from ' || coalesce((select s.name from public.seasons s where s.id::text = p_new ->> 'season_id'), 'the season')
             || coalesce(' and took them off ' || (select t.name from public.teams t where t.id::text = p_new ->> 'team_id'), '')
             || ' pending an Admin review of their placement'
           else 'lifted the integrity restriction on ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || coalesce(' and placed them in the ' || (p_new ->> 'division') || ' division', '')
         end
    when p_action = 'season_ended' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' ended ' || coalesce(p_new ->> 'name', (select s.name from public.seasons s where s.id::text = p_row_id), 'a season')
      || coalesce('. Champion: ' || (p_new ->> 'champion'), '')
      || case when coalesce((p_new ->> 'cancelled_matches')::int, 0) > 0
              then format(' (%s unplayed %s canceled)', p_new ->> 'cancelled_matches',
                          case when p_new ->> 'cancelled_matches' = '1' then 'match' else 'matches' end)
              else '' end
    when p_action = 'result_overridden' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' overrode the result of ' || public.audit_row_label('matches', p_row_id, null) || ': '
      || case when p_old ->> 'status' = 'forfeit' then 'forfeit'
              when p_old ->> 'home_series' is null or p_old ->> 'status' not in ('confirmed', 'disputed') then 'no result'
              else (p_old ->> 'home_series') || '–' || (p_old ->> 'away_series') end
      || ' → ' || (p_new ->> 'home_series') || '–' || (p_new ->> 'away_series')
      || coalesce(' (maps ' || nullif(p_new ->> 'maps', '') || ')', '')
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('leaderboard_hidden', 'leaderboard_unhidden') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'leaderboard_hidden' then ' hid ' else ' put back ' end
      || coalesce(p_new ->> 'name', p_old ->> 'name', 'a player')
      || case p_action when 'leaderboard_hidden' then ' from the leaderboards' else ' on the leaderboards' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('achievement_given', 'achievement_taken_back') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'achievement_given' then ' gave the achievement "' else ' took back the achievement "' end
      || coalesce(p_new ->> 'name', '?') || case p_action when 'achievement_given' then '" to ' else '" from ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
    when p_action in ('division_placed', 'division_unplaced') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'division_placed' then ' placed ' else ' took back the division placement of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = coalesce(p_new ->> 'user_id', p_old ->> 'user_id')), 'a player')
      || case p_action when 'division_placed' then ' in ' || coalesce(p_new ->> 'division', 'a division')
                       else coalesce(' (' || (p_old ->> 'division') || ')', '') end
      || coalesce('. Reason: ' || (p_new ->> 'reason'), '')
    when p_action in ('rank_change_cleared', 'rank_change_reverted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'rank_change_cleared' then ' checked the rank change of ' else ' put back the old rank of ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || case p_action when 'rank_change_cleared' then ' (' || public.rank_label(p_new ->> 'from_rank') || ' → '
                         || public.rank_label(p_new ->> 'to_rank') || '): no action'
                       else ': ' || public.rank_label(p_new ->> 'from_rank') || ' (they had changed it to '
                         || public.rank_label(p_new ->> 'to_rank') || ')' end
    when p_action in ('comment_removed', 'comment_restored') then
      public.role_label(coalesce(p_actor_role, 'admin')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'comment_removed' then ' removed a comment by ' else ' restored a comment by ' end
      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'author_id'), 'a player')
      || ' on ' || public.audit_row_label('matches', p_new ->> 'match_id', null)
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'team_banned' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' banned ' || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || ' from the league: ' || coalesce(p_new ->> 'players', '0') || ' players banned, '
      || coalesce(p_new ->> 'forfeits', '0') || ' unplayed matches forfeited. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action = 'team_overhauled' then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' cleared the roster of ' || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || ' for an overhaul: ' || coalesce(p_new ->> 'released', '0')
      || case when p_new ->> 'released' = '1' then ' player' else ' players' end
      || ' released. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action in ('awards_prepared', 'awards_opened', 'award_nominee_added', 'award_nominee_removed', 'award_tie_decided') then
      public.role_label(coalesce(p_actor_role, 'owner')) || ' ' || coalesce(p_actor_name, 'unknown') || case p_action
        when 'awards_prepared' then ' drew up the award nominees for ' || coalesce(p_new ->> 'season', 'a season')
        when 'awards_opened' then ' opened award voting for ' || coalesce(p_new ->> 'season', 'a season')
        else case p_action when 'award_nominee_added' then ' nominated ' when 'award_nominee_removed' then ' removed the nomination of '
             else ' broke a tie in favor of ' end || coalesce(p_new ->> 'player', 'a player')
             || ' for ' || coalesce(p_new ->> 'award', 'an award') || ' (' || coalesce(p_new ->> 'season', 'a season')
             || '). Reason: ' || coalesce(p_new ->> 'reason', '') end
    when p_action = 'veto_order_saved' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' changed the map veto for '
      || case p_row_id when 'bo3_regular' then 'best-of-3 matches' when 'bo3_quarterfinal' then 'the quarterfinals'
           when 'bo5' then 'best-of-5 matches' else 'best-of-7 matches' end
      || case when p_old ->> 'seconds' <> p_new ->> 'seconds' then ' (time per turn: ' || (p_old ->> 'seconds') || ' → ' || (p_new ->> 'seconds') || ' seconds)' else '' end
    when p_action in ('veto_start', 'veto_pause', 'veto_resume', 'veto_reset', 'veto_override', 'veto_complete') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'veto_start' then ' started' when 'veto_pause' then ' paused' when 'veto_resume' then ' resumed'
           when 'veto_reset' then ' restarted' when 'veto_complete' then ' finished' else ' changed' end
      || ' the map veto of ' || public.audit_row_label('matches', p_row_id, null)
      || case when p_action <> 'veto_override' then ''
           when p_new ->> 'step' = 'side' then ': side on map ' || coalesce(p_new ->> 'map_number', '?') || ', Team ' || coalesce(p_old ->> 'value', '?') || ' → Team ' || coalesce(p_new ->> 'value', '?')
           else ': ' || coalesce('map ' || (p_new ->> 'map_number'), 'a ban in ' || (p_new ->> 'mode'), 'a map') || ', ' || coalesce(p_old ->> 'value', '?') || ' → ' || coalesce(p_new ->> 'value', '?') end
      || '. Reason: ' || coalesce(p_new ->> 'reason', '')
    when p_action in ('application_returned', 'approved_without_application') then
      public.role_label(coalesce(p_actor_role, 'admin')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'application_returned' then ' asked for more on the application of ' else ' approved ' end
      || coalesce(p_new ->> 'team', 'a team') || ' [' || coalesce(p_new ->> 'tag', '?') || ']'
      || case p_action when 'approved_without_application' then ' without an application. Reason: ' || coalesce(p_new ->> 'reason', '') else '' end
    when p_action = 'csv_import' then
      format('HSL bot imported %s from the old site: %s teams, %s players, %s matches, %s stat lines',
             coalesce((select s.name from public.seasons s where s.id::text = p_row_id), 'a season'),
             coalesce(p_new ->> 'teams', '0'), coalesce(p_new ->> 'players', '0'),
             coalesce(p_new ->> 'matches', '0'), coalesce(p_new ->> 'stats', '0'))
    when p_action = 'imported_player_linked' then
      case when p_actor_role = 'system' then 'HSL bot' else public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end
      || ' linked imported player '
      || coalesce((select ip.name from public.imported_players ip where ip.id::text = p_row_id), 'a player')
      || ' to ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'an account')
      || case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)'
                when p_new ->> 'how' = 'claim' then ' (approved their claim' || coalesce(': ' || (p_new ->> 'reason'), '') || ')'
                else '' end
    when p_action = 'imported_claim_denied' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' denied the claim of ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || ' to imported player ' || coalesce(p_new ->> 'name', 'a player')
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action = 'imported_players_merged' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' merged imported player ' || coalesce(p_old ->> 'name', '?') || ' into ' || coalesce(p_new ->> 'name', '?')
    when p_action = 'imported_player_removed' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' removed imported player ' || coalesce(p_old ->> 'name', '?')
      || ' from the roster of ' || coalesce(p_old ->> 'team', 'a team')
    when p_action = 'captain_set' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' made ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'captain_id'), 'a player')
      || ' captain of ' || coalesce((select t.name from public.teams t where t.id::text = p_row_id), 'a team')
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('stats_saved', 'stats_cleared') then
      concat_ws(' ',
        public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'stats_saved' then 'entered player stats for' else 'cleared the player stats of' end,
        public.audit_row_label('matches', p_row_id, null))
      || case when p_action = 'stats_saved'
              then format(' (%s %s, %s player lines)', p_new ->> 'maps', case when p_new ->> 'maps' = '1' then 'map' else 'maps' end, p_new ->> 'lines')
              else '' end
    when p_action in ('match_uncounted', 'match_counted') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || case p_action when 'match_uncounted' then ' stopped counting ' else ' counted ' end
      || public.audit_row_label('matches', p_row_id, null)
      || case p_action when 'match_uncounted' then ' in standings and stats' else ' in standings and stats again' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    when p_action in ('time_set', 'deadline_extended', 'forfeit_set') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'time_set' then
             'set the time of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'scheduled_at')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
             || coalesce(', confirming a warning: ' || rtrim(p_new ->> 'override', '.'), '')
           when 'deadline_extended' then
             'extended the deadline of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'play_by')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
           else
             case p_new ->> 'side'
               when 'both' then 'recorded a double forfeit in '
               else 'recorded a forfeit by ' || coalesce((select t.tag from public.teams t where t.id::text = p_new ->> 'forfeit_team_id'), 'a team') || ' in '
             end || public.audit_row_label('matches', p_row_id, null)
         end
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

revoke execute on function public.match_checked_in(uuid), public.checkin_people(uuid), public.team_checked_in(uuid, uuid),
  public.checkin_state(uuid), public.match_checkin_state(uuid), public.checkin_changed(uuid),
  public.player_check_in_as(uuid, uuid, boolean, public.submission_source), public.player_check_in(uuid, boolean),
  public.admin_set_checkin(uuid, uuid, boolean, text), public.sheet_unchecked_players(uuid),
  public.matches_clear_player_checkins(), public.match_absences_checkin_changed() from public, anon, authenticated;
grant execute on function public.match_checkin_state(uuid), public.player_check_in(uuid, boolean),
  public.admin_set_checkin(uuid, uuid, boolean, text) to authenticated;
grant execute on function public.checkin_state(uuid), public.player_check_in_as(uuid, uuid, boolean, public.submission_source),
  public.sheet_unchecked_players(uuid) to service_role;
