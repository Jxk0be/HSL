-- Team overhaul (owner, Dec 18, 2026): an Admin clears a team's whole roster in one step, so a new captain and
-- new players can take the team over and rebrand it. The softer alternative to admin_ban_team:
--  * the team keeps its place: record, forfeits, matches, bracket slot, division, Discord role and channels,
--  * nobody is banned: everyone who was on it is a free agent again and keeps their own stats,
--  * spots held by imported players who never signed in are released too,
--  * what the old captains left open is closed (recruiting post, invites, match time proposals, emergency subs).
-- The new roster goes in with admin_add_player (the first player added becomes captain), the new name and logo
-- with the usual team edit. The reason is public (audit log), like ban and forfeit reasons.

create or replace function public.admin_overhaul_team(p_team_id uuid, p_reason text, p_confirm text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
              where t.id in (m.home_team_id, m.away_team_id) and m.status in ('checkin_open', 'live', 'awaiting_reports')) then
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
$$;
revoke all on function public.admin_overhaul_team(uuid, text, text) from public, anon;
grant execute on function public.admin_overhaul_team(uuid, text, text) to authenticated;

-- Readable audit line (the reason is public).
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action = ''team_overhauled'' then\n'
    '      public.role_label(coalesce(p_actor_role, ''owner'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || '' cleared the roster of '' || coalesce(p_new ->> ''team'', ''a team'') || '' ['' || coalesce(p_new ->> ''tag'', ''?'') || '']''\n'
    '      || '' for an overhaul: '' || coalesce(p_new ->> ''released'', ''0'')\n'
    '      || case when p_new ->> ''released'' = ''1'' then '' player'' else '' players'' end\n'
    '      || '' released. Reason: '' || coalesce(p_new ->> ''reason'', '''')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
