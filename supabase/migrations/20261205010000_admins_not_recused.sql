-- Admins (stored role owner) are exempt from recusal (owner decision, Dec 5, 2026): every Admin
-- plays on a team, so recusal locked each of them out of their own team's matches. Staff and
-- casters stay recused. Every action is still in the public audit log under the Admin's name.

create or replace function public.can_staff_match(p_match_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.is_owner() or (public.is_admin() and not public.is_party_to_match(p_match_id));
$$;

create or replace function public.can_staff_match_for(p_user_id uuid, p_match_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.has_role_for(p_user_id, 'owner')
      or (public.is_admin_for(p_user_id) and not public.is_party_to_match_for(p_user_id, p_match_id));
$$;

create or replace function public.can_staff_team(p_team_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.is_owner() or (public.is_admin() and not public.is_on_team(p_team_id));
$$;

create or replace function public.can_staff_team_for(p_user_id uuid, p_team_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.has_role_for(p_user_id, 'owner')
      or (public.is_admin_for(p_user_id) and not public.is_on_team_for(p_user_id, p_team_id));
$$;

create or replace function public.can_enter_stats_for(p_user_id uuid, p_match_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select public.has_role_for(p_user_id, 'owner')
        or ((public.is_admin_for(p_user_id)
              or (public.has_role_for(p_user_id, 'caster') and (m.broadcast_by is null or m.broadcast_by = p_user_id)))
            and not public.is_party_to_match_for(p_user_id, m.id))
      from public.matches m
     where m.id = p_match_id
  ), false);
$$;

-- The update policy repeated the team check in its WITH CHECK; can_staff_match already covers it.
drop policy "staff update matches (recused)" on public.matches;
create policy "staff update matches (recused)" on public.matches
  for update to authenticated
  using ((select public.can_staff_match(id)))
  with check (
    (select public.is_owner())
    or ((select public.can_staff_match(id))
        and not (select public.is_on_team(home_team_id))
        and not (select public.is_on_team(away_team_id)))
  );

drop policy "staff create matches between teams they are not on" on public.matches;
create policy "staff create matches between teams they are not on" on public.matches
  for insert to authenticated
  with check (
    (select public.is_owner())
    or ((select public.is_admin())
        and not (select public.is_on_team(home_team_id))
        and not (select public.is_on_team(away_team_id)))
  );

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
  if m.time_tbd or m.scheduled_at > now() then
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
      if v_key is null or v_key !~ '^[0-9]{5,25}$' then
        raise exception 'Map %: choose a player for every row', v_n using errcode = 'P0001';
      end if;
      if v_side not in ('home', 'away') then
        raise exception 'Map %: every player needs a side', v_n using errcode = 'P0001';
      end if;
      if v_key = any (v_seen_keys) then
        raise exception 'Map %: a player is listed twice', v_n using errcode = 'P0001';
      end if;
      v_seen_keys := v_seen_keys || v_key;
      if not exists (select 1 from public.profiles where discord_id = v_key)
         and not exists (select 1 from public.server_members where discord_id = v_key) then
        raise exception 'Map %: unknown player. Pick them from the list', v_n using errcode = 'P0001';
      end if;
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

  -- Replace: derived row writes skip the per-row audit; one summary row is written below.
  perform set_config('hal.no_audit', 'on', true);
  delete from public.caster_map_stats where match_id = p_match_id;
  if jsonb_array_length(v_maps) = 0 then
    delete from public.caster_stat_sheets where match_id = p_match_id;
  else
    insert into public.caster_map_stats (match_id, map_number, team_id, discord_id, user_id, kills, deaths, entered_by)
    select p_match_id,
           (mp ->> 'number')::smallint,
           case pl ->> 'side' when 'home' then m.home_team_id else m.away_team_id end,
           pl ->> 'key',
           (select p.id from public.profiles p where p.discord_id = pl ->> 'key'),
           (pl ->> 'kills')::int,
           (pl ->> 'deaths')::int,
           v_uid
      from jsonb_array_elements(v_maps) mp
     cross join lateral jsonb_array_elements(coalesce(mp -> 'players', '[]'::jsonb)) pl;
    get diagnostics v_lines = row_count;

    insert into public.caster_stat_sheets (match_id, entered_by, screenshot_paths, notes, saved_at)
    values (p_match_id, v_uid, v_shots, v_notes, now())
    on conflict (match_id) do update
       set entered_by = excluded.entered_by,
           screenshot_paths = excluded.screenshot_paths,
           notes = excluded.notes,
           saved_at = excluded.saved_at;
  end if;
  perform set_config('hal.no_audit', v_prev, true);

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

  return jsonb_build_object('maps', jsonb_array_length(v_maps), 'lines', v_lines, 'warnings', to_jsonb(v_warnings));
end;
$function$;

CREATE OR REPLACE FUNCTION public.claim_broadcast(p_match_id uuid, p_claim boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
begin
  if not (public.is_caster() or public.is_admin()) then
    raise exception 'Only casters and admins can claim a broadcast' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if public.is_party_to_match(p_match_id) and not public.is_owner() then
    raise exception 'You cannot cast your own team''s match' using errcode = '42501';
  end if;
  if m.broadcast_live then
    raise exception 'This match is live; end the broadcast first' using errcode = 'P0001';
  end if;
  if p_claim then
    if m.broadcast_by is not null and m.broadcast_by <> (select auth.uid()) then
      raise exception 'Another caster already has this match' using errcode = 'P0001';
    end if;
    if m.status in ('confirmed', 'forfeit', 'cancelled') then
      raise exception 'This match is already over' using errcode = 'P0001';
    end if;
    update public.matches set broadcast_by = (select auth.uid()) where id = p_match_id;
  else
    if m.broadcast_by is distinct from (select auth.uid()) and not public.is_admin() then
      raise exception 'Only the caster who claimed it (or an admin) can release it' using errcode = '42501';
    end if;
    update public.matches set broadcast_by = null, broadcast_url = null where id = p_match_id;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_broadcast(p_match_id uuid, p_live boolean, p_url text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
begin
  if not (public.is_caster() or public.is_admin()) then
    raise exception 'Only casters and admins can set a broadcast' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if public.is_party_to_match(p_match_id) and not public.is_owner() then
    raise exception 'You cannot take staff actions on your own team''s match' using errcode = '42501';
  end if;
  if p_live and not public.is_stream_url(btrim(coalesce(p_url, ''))) then
    raise exception 'Use an https:// link to Twitch, YouTube or Kick' using errcode = 'P0001';
  end if;
  if p_live and m.status in ('cancelled', 'forfeit') then
    raise exception 'This match isn''t being played' using errcode = 'P0001';
  end if;
  if m.broadcast_by is not null and m.broadcast_by <> (select auth.uid()) and not public.is_admin() then
    raise exception 'Another caster has this match' using errcode = 'P0001';
  end if;

  update public.matches
     set broadcast_live = p_live,
         -- Ending keeps the link as the VOD / stream link.
         broadcast_url = case when p_live then btrim(p_url) else broadcast_url end,
         broadcast_by = case when p_live or broadcast_by is null then (select auth.uid()) else broadcast_by end,
         broadcast_started_at = case when p_live and not m.broadcast_live then now() else broadcast_started_at end
   where id = p_match_id;

  if p_live and not m.broadcast_live then
    perform public.enqueue_notification('broadcast_live', jsonb_build_object(
      'match_id', p_match_id, 'url', btrim(p_url), 'caster_id', (select auth.uid())));
  elsif not p_live and m.broadcast_live then
    perform public.enqueue_notification('broadcast_ended', jsonb_build_object('match_id', p_match_id));
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_vod(p_match_id uuid, p_url text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_url text := nullif(btrim(coalesce(p_url, '')), '');
begin
  if not (public.is_caster() or public.is_admin()) then
    raise exception 'Only casters and admins can add a replay' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if public.is_party_to_match(p_match_id) and not public.is_owner() then
    raise exception 'You cannot take staff actions on your own team''s match' using errcode = '42501';
  end if;
  if m.broadcast_by is not null and m.broadcast_by <> (select auth.uid()) and not public.is_admin() then
    raise exception 'Another caster cast this match' using errcode = 'P0001';
  end if;
  if v_url is not null and not public.is_stream_url(v_url) then
    raise exception 'Use an https:// link to Twitch, YouTube or Kick' using errcode = 'P0001';
  end if;
  update public.matches
     set vod_url = v_url,
         broadcast_by = coalesce(broadcast_by, (select auth.uid()))
   where id = p_match_id;
  -- Audited by the audit_staff_change trigger on matches, like set_broadcast.
end;
$function$;

CREATE OR REPLACE FUNCTION public.caster_sheet(p_match_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v jsonb;
begin
  if not public.is_stats_staff() then
    raise exception 'Only casters, Admin and Staff can open stat sheets' using errcode = '42501';
  end if;
  select jsonb_build_object(
           'can_edit', public.can_enter_stats(p_match_id),
           'recused', public.is_party_to_match(p_match_id) and not public.is_owner(),
           'claimed_by', (select coalesce(p.discord_username, p.activision_id) from public.matches m join public.profiles p on p.id = m.broadcast_by where m.id = p_match_id),
           'entered_by', (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = s.entered_by),
           'saved_at', s.saved_at,
           'notes', s.notes,
           'screenshots', coalesce(s.screenshot_paths, '{}'::jsonb),
           'lines', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'map_number', c.map_number,
                      'side', case when c.team_id = m.home_team_id then 'home' else 'away' end,
                      'key', c.discord_id,
                      'name', coalesce(p.activision_id, sm.display_name, p.discord_username, 'Player'),
                      'kills', c.kills,
                      'deaths', c.deaths) order by c.map_number, c.team_id = m.away_team_id, c.kills desc)
               from public.caster_map_stats c
               join public.matches m on m.id = c.match_id
               left join public.profiles p on p.id = c.user_id
               left join public.server_members sm on sm.discord_id = c.discord_id
              where c.match_id = p_match_id), '[]'::jsonb))
    into v
    from (select 1) one
    left join public.caster_stat_sheets s on s.match_id = p_match_id;
  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.scheduling_desk(p_season_id uuid, p_week integer DEFAULT NULL::integer)
 RETURNS TABLE(match_id uuid, division_id uuid, division_name text, stage match_stage, playoff_round integer, week integer, status match_status, time_tbd boolean, scheduled_at timestamp with time zone, default_at timestamp with time zone, play_by timestamp with time zone, double_forfeit boolean, forfeit_team_id uuid, winner_team_id uuid, home_series integer, away_series integer, home_team_id uuid, home_name text, home_tag text, home_logo_url text, home_forfeits integer, away_team_id uuid, away_name text, away_tag text, away_logo_url text, away_forfeits integer, home_tried boolean, away_tried boolean, proposal_count integer, pending_proposal jsonb, predicted_outcome text, reschedule jsonb, discord_match_channel_id text, recused boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then
    raise exception 'Only Admin and Staff can open the scheduling desk' using errcode = '42501';
  end if;
  return query
  select m.id, m.division_id, d.name, m.stage, m.playoff_round::int, m.week::int,
         m.status, m.time_tbd, m.scheduled_at, m.default_at, m.play_by,
         m.double_forfeit, m.forfeit_team_id, m.winner_team_id, m.home_series::int, m.away_series::int,
         ht.id, ht.name, ht.tag, ht.logo_url, ht.forfeit_count::int,
         at.id, at.name, at.tag, at.logo_url, at.forfeit_count::int,
         coalesce(tf.home_tried, false), coalesce(tf.away_tried, false),
         (select count(*)::int from public.match_time_proposals p where p.match_id = m.id),
         (select jsonb_build_object('id', p.id, 'team_id', p.team_id, 'proposed_at', p.proposed_at, 'created_at', p.created_at,
                                    'by', coalesce(pr.discord_username, pr.activision_id))
            from public.match_time_proposals p
            left join public.profiles pr on pr.id = p.proposed_by
           where p.match_id = m.id and p.status = 'pending'
           order by p.created_at desc limit 1),
         case when m.time_tbd and m.play_by is not null and m.status = 'scheduled'
              then public.deadline_outcome(m.stage, coalesce(tf.home_tried, false), coalesce(tf.away_tried, false)) end,
         (select jsonb_build_object('id', r.id, 'team_id', r.requested_by_team_id, 'proposed_at', r.proposed_at,
                                    'status', r.status, 'created_at', r.created_at, 'responded_at', r.responded_at)
            from public.reschedule_requests r
           where r.match_id = m.id
           order by r.status = 'pending' desc, r.created_at desc limit 1),
         m.discord_match_channel_id,
         public.is_party_to_match(m.id) and not public.is_owner()
    from public.matches m
    join public.teams ht on ht.id = m.home_team_id
    join public.teams at on at.id = m.away_team_id
    left join public.divisions d on d.id = m.division_id
    left join lateral public.match_tried_flags(m.id) tf on true
   where m.season_id = p_season_id
     and m.stage in ('regular', 'playoff')
     and (p_week is null or m.week = p_week)
   order by m.week, coalesce(m.play_by, m.scheduled_at), m.scheduled_at, ht.name;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dispute_thread_people(p_dispute_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with d as (
    select d.id, m.home_team_id, m.away_team_id
      from public.disputes d join public.matches m on m.id = d.match_id
     where d.id = p_dispute_id
  ),
  captains as (
    select distinct p.discord_id
      from d join public.teams t on t.id in (d.home_team_id, d.away_team_id)
      join public.profiles p on p.id in (t.captain_id, t.co_captain_id)
     where p.discord_id is not null
  ),
  admins as (
    select distinct p.id, p.discord_id,
           not public.has_role_for(p.id, 'owner') and exists (
             select 1 from public.team_members tm, d
              where tm.user_id = p.id and tm.left_at is null and tm.team_id in (d.home_team_id, d.away_team_id)
           ) as recused
      from public.staff_roles r join public.profiles p on p.id = r.user_id
     where r.role in ('owner', 'admin') and p.discord_id is not null
  )
  select jsonb_build_object(
    'captains', coalesce((select jsonb_agg(discord_id) from captains), '[]'::jsonb),
    'admins', coalesce((select jsonb_agg(discord_id) from admins where not recused and discord_id not in (select discord_id from captains)), '[]'::jsonb),
    'recused', (select count(*) from admins where recused)
  );
$function$;
