-- Players added by name on a stat sheet ("guests").
--
-- Someone with no account (and not in the Discord server) played a match with Staff's OK. A caster or
-- Staff types their name on the stat sheet; they become an imported_players row with source 'sheet',
-- no team, no roster spot, no Activision ID. Everything that already works for imported players then
-- works for them: their stats count (player key 'i:<id>'), and when they join, Staff link the account
-- on Control center -> Imported players (or the player claims it) and the stats move to the profile.
--
-- Their lines live in imported_map_stats with from_sheet = true, so re-saving a sheet replaces them
-- and never touches lines that came from the CSV import. Unlinked CSV players can be picked too.

alter table public.imported_players
  add column source text not null default 'import' check (source in ('import', 'sheet'));
alter table public.imported_map_stats
  add column from_sheet boolean not null default false;

/**
 * The key to store for a sheet line. An imported player linked to an account is that account: their
 * Discord id, so the line goes to caster_map_stats and can't double up with the account's own line.
 * Null = unknown player. Internal.
 */
create function public.stat_sheet_key(p_key text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_key ~ '^[0-9]{5,25}$' then
      case when exists (select 1 from public.profiles where discord_id = p_key)
             or exists (select 1 from public.server_members where discord_id = p_key) then p_key end
    when p_key ~ '^i:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
      (select coalesce(p.discord_id, 'i:' || ip.id::text)
         from public.imported_players ip
         left join public.profiles p on p.id = ip.user_id
        where ip.id = substr(p_key, 3)::uuid)
  end;
$$;
revoke execute on function public.stat_sheet_key(text) from public, anon, authenticated;

/** True when the account and the imported player both have a line on the same map. Internal. */
create function public.imported_map_clash(p_imported_id uuid, p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_user_id is not null and exists (
    select 1
      from public.imported_map_stats a
     where a.imported_player_id = p_imported_id
       and (exists (select 1 from public.caster_map_stats c
                     where c.match_id = a.match_id and c.map_number = a.map_number and c.user_id = p_user_id)
         or exists (select 1 from public.imported_map_stats b
                      join public.imported_players bp on bp.id = b.imported_player_id
                     where b.match_id = a.match_id and b.map_number = a.map_number
                       and bp.user_id = p_user_id and bp.id <> p_imported_id)));
$$;
revoke execute on function public.imported_map_clash(uuid, uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Saving a sheet: keys are a Discord id, 'i:<imported player id>', or 'new:…' with a name.
-- ---------------------------------------------------------------------------------------------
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

  return jsonb_build_object('maps', jsonb_array_length(v_maps), 'lines', v_lines, 'warnings', to_jsonb(v_warnings));
end;
$function$;

-- ---------------------------------------------------------------------------------------------
-- Reading: the editor, the queue and the player search
-- ---------------------------------------------------------------------------------------------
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
                      'map_number', l.map_number,
                      'side', case when l.team_id = m.home_team_id then 'home' else 'away' end,
                      'key', l.key,
                      'name', l.name,
                      'kills', l.kills,
                      'deaths', l.deaths) order by l.map_number, l.team_id = m.away_team_id, l.kills desc)
               from (
                 select c.match_id, c.map_number, c.team_id, c.discord_id as key,
                        coalesce(p.activision_id, sm.display_name, p.discord_username, 'Player') as name, c.kills, c.deaths
                   from public.caster_map_stats c
                   left join public.profiles p on p.id = c.user_id
                   left join public.server_members sm on sm.discord_id = c.discord_id
                  where c.match_id = p_match_id
                 union all
                 select i.match_id, i.map_number, i.team_id, coalesce(p.discord_id, 'i:' || ip.id::text),
                        coalesce(p.activision_id, ip.name), i.kills, i.deaths
                   from public.imported_map_stats i
                   join public.imported_players ip on ip.id = i.imported_player_id
                   left join public.profiles p on p.id = ip.user_id
                  where i.match_id = p_match_id and i.from_sheet
               ) l
               join public.matches m on m.id = l.match_id), '[]'::jsonb))
    into v
    from (select 1) one
    left join public.caster_stat_sheets s on s.match_id = p_match_id;
  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.caster_stats_queue()
 RETURNS TABLE(match_id uuid, week smallint, stage text, scheduled_at timestamp with time zone, home_tag text, away_tag text, home_name text, away_name text, result_maps integer, sheet_maps integer, flagged boolean, claimed_by text, entered_by text, can_edit boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_stats_staff() then
    raise exception 'Only casters, Admin and Staff can see the stats queue' using errcode = '42501';
  end if;
  return query
  with base as (
    select m.*,
           (select count(*)::int from public.match_maps mm where mm.match_id = m.id) as rmaps,
           (select count(distinct c.map_number)::int
              from (select x.map_number from public.caster_map_stats x where x.match_id = m.id
                    union all
                    select y.map_number from public.imported_map_stats y where y.match_id = m.id and y.from_sheet) c) as smaps,
           s.entered_by as sheet_by
      from public.matches m
      left join public.caster_stat_sheets s on s.match_id = m.id
     where m.status = 'confirmed'
       and not exists (select 1 from public.imported_map_stats i where i.match_id = m.id and not i.from_sheet)
  )
  select b.id, b.week, b.stage::text, b.scheduled_at, ht.tag, at.tag, ht.name, at.name,
         b.rmaps, b.smaps, b.smaps > b.rmaps,
         (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = b.broadcast_by),
         (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = b.sheet_by),
         public.can_enter_stats(b.id)
    from base b
    join public.teams ht on ht.id = b.home_team_id
    join public.teams at on at.id = b.away_team_id
   where b.smaps = 0 or b.smaps > b.rmaps
   order by b.scheduled_at
   limit 200;
end;
$function$;

-- New columns: `unlinked` (no account yet: added by name or imported) and `hint` (the team they played for).
drop function public.stat_player_options(uuid, text);
CREATE OR REPLACE FUNCTION public.stat_player_options(p_match_id uuid, p_search text DEFAULT NULL::text)
 RETURNS TABLE(player_key text, display_name text, user_id uuid, team_id uuid, is_sub boolean, is_esub boolean, registered boolean, in_server boolean, banned boolean, unlinked boolean, hint text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  m public.matches;
  v_q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if not public.is_stats_staff() then
    raise exception 'Only casters, Admin and Staff can enter stats' using errcode = '42501';
  end if;
  select * into m from public.matches where id = p_match_id;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;

  return query
  with people as (
    select coalesce(p.discord_id, s.discord_id) as key,
           coalesce(p.activision_id, s.display_name, p.discord_username, 'Player') as name,
           p.id as uid,
           p.id is not null as reg,
           coalesce(s.in_server, false) as srv,
           coalesce(p.banned_until > now(), false) as ban,
           concat_ws(' ', p.activision_id, p.discord_username, s.display_name, s.username) as haystack,
           false as unl,
           null::text as hnt
      from public.profiles p
      full join public.server_members s on s.discord_id = p.discord_id
     where coalesce(p.discord_id, s.discord_id) is not null
    union all
    -- No account yet. Someone whose Discord id is in the server list is already above.
    select 'i:' || ip.id::text, ip.name, null::uuid, false, false, false,
           concat_ws(' ', ip.name, ip.activision_id), true,
           coalesce((select t.tag from public.teams t where t.id = ip.team_id),
                    (select t.tag from public.imported_map_stats i
                       join public.matches im on im.id = i.match_id
                       join public.teams t on t.id = i.team_id
                      where i.imported_player_id = ip.id order by im.scheduled_at desc limit 1))
      from public.imported_players ip
     where ip.user_id is null
       and not exists (select 1 from public.server_members s2 where s2.discord_id = ip.discord_id)
  ),
  roster as (
    select distinct on (z.user_id) z.user_id, z.team_id, z.sub, z.esub
      from (
        select tm.user_id, tm.team_id, tm.role = 'sub' as sub, false as esub, 0 as pri
          from public.team_members tm
         where tm.team_id in (m.home_team_id, m.away_team_id) and tm.left_at is null
        union all
        select rr.user_id, rr.team_id, true, true, 1
          from public.roster_requests rr
         where rr.match_id = p_match_id
           and rr.type = 'emergency_sub'
           and rr.status = 'approved'
           and rr.team_id in (m.home_team_id, m.away_team_id)
      ) z
     order by z.user_id, z.pri
  )
  select x.key, x.name, x.uid, r.team_id, coalesce(r.sub, false), coalesce(r.esub, false), x.reg, x.srv, x.ban, x.unl, x.hnt
    from people x
    left join roster r on r.user_id = x.uid
   where r.team_id is not null
      or (v_q is not null and x.haystack ilike '%' || public.like_pattern(v_q) || '%')
   order by (r.team_id is null), r.team_id = m.away_team_id, coalesce(r.sub, false), coalesce(r.esub, false), lower(x.name)
   limit 60;
end;
$function$;
revoke execute on function public.stat_player_options(uuid, text) from public, anon;
grant execute on function public.stat_player_options(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Linking and merging: never two lines for one person on the same map
-- ---------------------------------------------------------------------------------------------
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
  if public.imported_map_clash(p_imported_id, p_user_id) then
    raise exception 'That account already has stats on a map % played, so they can''t be the same person', ip.name using errcode = 'P0001';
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

CREATE OR REPLACE FUNCTION public.admin_merge_imported_players(p_keep uuid, p_drop uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  k public.imported_players;
  d public.imported_players;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if p_keep = p_drop then
    raise exception 'Pick two different players' using errcode = 'P0001';
  end if;
  select * into k from public.imported_players where id = p_keep for update;
  select * into d from public.imported_players where id = p_drop for update;
  if k.id is null or d.id is null then
    raise exception 'Imported player not found' using errcode = 'P0001';
  end if;
  if (k.team_id is not null and not public.can_staff_team(k.team_id))
     or (d.team_id is not null and not public.can_staff_team(d.team_id)) then
    raise exception 'Recused: one of these players is on your team' using errcode = '42501';
  end if;
  if d.user_id is not null and d.user_id is distinct from k.user_id then
    raise exception 'The player you''re merging away is linked to an account: merge the other way round' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.imported_map_stats a join public.imported_map_stats b
               on a.match_id = b.match_id and a.map_number = b.map_number
              where a.imported_player_id = p_keep and b.imported_player_id = p_drop) then
    raise exception 'Both played the same map, so they can''t be the same person' using errcode = 'P0001';
  end if;
  if public.imported_map_clash(p_drop, k.user_id) then
    raise exception 'Both played the same map, so they can''t be the same person' using errcode = 'P0001';
  end if;

  perform set_config('hal.no_audit', 'on', true);
  update public.imported_map_stats set imported_player_id = p_keep where imported_player_id = p_drop;
  update public.import_keys set row_id = p_keep where row_id = p_drop and kind = 'player';
  update public.imported_players
     set source = case when 'import' in (k.source, d.source) then 'import' else 'sheet' end,
         activision_id = coalesce(k.activision_id, d.activision_id),
         discord_id = coalesce(k.discord_id, d.discord_id),
         team_id = coalesce(k.team_id, d.team_id),
         role = case when k.team_id is not null then k.role else d.role end,
         is_captain = k.is_captain or (k.team_id is null and d.is_captain),
         note = left(concat_ws(' · ', public.imported_note_without_flag(k.note, d.name), 'Merged with ' || d.name), 500)
   where id = p_keep;
  delete from public.imported_players where id = p_drop;
  perform set_config('hal.no_audit', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'imported_players_merged', 'imported_players', p_keep::text,
          jsonb_build_object('name', d.name), jsonb_build_object('name', k.name));
end;
$function$;

-- New columns: `source`, and `played_tag` (the last team they played for).
drop function public.admin_imported_players();
CREATE OR REPLACE FUNCTION public.admin_imported_players()
 RETURNS TABLE(id uuid, name text, activision_id text, discord_hint text, team_id uuid, team_name text, team_tag text, team_status text, team_has_captain boolean, role text, is_captain boolean, user_id uuid, user_name text, claimed_at timestamp with time zone, note text, maps integer, kills integer, deaths integer, recused boolean, source text, played_tag text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
  select ip.id, ip.name, ip.activision_id,
         case when ip.discord_id is not null then right(ip.discord_id, 4) end,
         t.id, t.name, t.tag, t.status::text, t.captain_id is not null,
         ip.role::text, ip.is_captain, ip.user_id,
         coalesce(p.discord_username, p.activision_id),
         ip.claimed_at, ip.note,
         coalesce(st.maps, 0), coalesce(st.kills, 0), coalesce(st.deaths, 0),
         t.id is not null and not public.can_staff_team(t.id),
         ip.source,
         (select pt.tag from public.imported_map_stats i
            join public.matches im on im.id = i.match_id
            join public.teams pt on pt.id = i.team_id
           where i.imported_player_id = ip.id order by im.scheduled_at desc limit 1)
    from public.imported_players ip
    left join public.teams t on t.id = ip.team_id
    left join public.profiles p on p.id = ip.user_id
    left join lateral (
      select count(*)::int as maps, sum(s.kills)::int as kills, sum(s.deaths)::int as deaths
        from public.imported_map_stats s where s.imported_player_id = ip.id
    ) st on true
   order by ip.user_id is not null, t.name nulls last, ip.name;
end;
$function$;
revoke execute on function public.admin_imported_players() from public, anon;
grant execute on function public.admin_imported_players() to authenticated;
