-- Banning one player takes them off their team (owner, Dec 23, 2026). A team ban (admin_ban_team) is separate and
-- unchanged: it never calls ban_player, and a banned team keeps its frozen roster.
--  * any ban, short or permanent, takes the player off their team in the running season (also after the roster
--    lock); past seasons' rosters, stats and results stay, and so does the spot on a team that is itself banned,
--  * it's the normal staff removal: a banned captain hands over to the co-captain (else the team has no captain
--    until Staff pick one), and the audit log, Transactions and Discord roles follow from the usual triggers,
--  * their free agent post, pending invites, check-ins and emergency sub spots for matches that haven't started close,
--  * lifting a ban changes nobody's roster.

-- An approved emergency sub request can be closed by our own functions, so the team can ask for someone else.
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.roster_requests_guard()'::regprocedure);
  v_new := replace(v, 'if old.status <> ''pending'' and new.status is distinct from old.status then',
    'if old.status <> ''pending'' and new.status is distinct from old.status
     and not (public.is_internal() and old.status = ''approved'' and new.status = ''denied'') then');
  if v_new = v then raise exception 'roster_requests_guard: patch point not found'; end if;
  execute v_new;
end;
$patch$;

create or replace function public.ban_player(p_user_id uuid, p_until timestamptz, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_spot uuid;
  v_match uuid;
  v_requests uuid[];
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if p_user_id = (select auth.uid()) then
    raise exception 'Staff cannot ban themselves' using errcode = '42501';
  end if;
  if length(btrim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Give a reason (it is shown in the audit log)' using errcode = 'P0001';
  end if;
  if p_until is not null and p_until <= now() then
    raise exception 'The ban must end in the future' using errcode = 'P0001';
  end if;
  -- Recused from players on any of the caller's own teams (a player can have a spot in several seasons).
  if exists (
    select 1 from public.team_members tm
     where tm.user_id = p_user_id and tm.left_at is null and not tm.is_emergency
       and not public.can_staff_team(tm.team_id)
  ) then
    raise exception 'Recused: this player is on your team' using errcode = '42501';
  end if;

  update public.profiles set banned_until = p_until where id = p_user_id;
  insert into public.penalties (user_id, team_id, type, note)
  values (p_user_id, null, case when p_until is null then 'other'::public.penalty_type else 'ban'::public.penalty_type end,
          case when p_until is null then 'Ban lifted: ' else format('Banned until %s: ', to_char(p_until at time zone 'America/New_York', 'Mon DD, YYYY')) end
          || btrim(p_reason));
  if p_until is null then
    return;
  end if;

  -- 1. Off the team. Not as an internal write: team_members_guard then treats it as a staff removal and hands
  --    over the captaincy.
  select tm.id into v_spot
    from public.team_members tm
    join public.teams t on t.id = tm.team_id
    join public.seasons s on s.id = t.season_id
   where tm.user_id = p_user_id and tm.left_at is null and not tm.is_emergency
     and s.status in ('signups', 'regular', 'playoffs') and t.banned_at is null
   for update of t, tm;
  if v_spot is not null then
    update public.team_members set left_at = now() where id = v_spot;
  end if;

  -- 2. What else they had open. The ban itself is the audit entry for these.
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.free_agent_posts set active = false where user_id = p_user_id and active;
  update public.team_invites set status = 'cancelled', responded_at = now()
   where user_id = p_user_id and status = 'pending';

  -- 3. Emergency sub requests and spots, and check-ins, for matches that haven't started. Later ones are history.
  with closed as (
    update public.roster_requests r
       set status = 'denied', reviewed_by = (select auth.uid()), reviewed_at = now()
      from public.matches m
     where r.user_id = p_user_id and r.type = 'emergency_sub' and r.status in ('pending', 'approved')
       and m.id = r.match_id and m.status in ('scheduled', 'checkin_open') and (m.time_tbd or m.scheduled_at > now())
    returning r.id
  )
  select array_agg(id) into v_requests from closed;
  -- The team channel already heard "approved" for some of these: let the new outcome post.
  delete from public.bot_events
   where kind in (select 'esub_done:' || x from unnest(v_requests) x);
  update public.team_members tm set left_at = now()
    from public.matches m
   where tm.user_id = p_user_id and tm.is_emergency and tm.left_at is null
     and m.id = tm.emergency_match_id and m.status in ('scheduled', 'checkin_open') and (m.time_tbd or m.scheduled_at > now());
  for v_match in
    update public.player_checkins c set withdrawn_at = now()
      from public.matches m
     where c.user_id = p_user_id and c.withdrawn_at is null
       and m.id = c.match_id and m.status in ('scheduled', 'checkin_open') and m.scheduled_at > now()
    returning c.match_id
  loop
    perform public.checkin_changed(v_match);
  end loop;
  perform set_config('hal.internal', v_prev_internal, true);
  perform set_config('hal.no_audit', v_prev_audit, true);
end;
$$;
revoke all on function public.ban_player(uuid, timestamptz, text) from public, anon;
grant execute on function public.ban_player(uuid, timestamptz, text) to authenticated;
