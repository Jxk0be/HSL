-- Step 8: caster stats and the Caster section.
--
-- Player stats (kills and deaths per player per map) come only from casters. A player is anyone
-- in the Discord server or any registered player, keyed by Discord id. Unregistered people are
-- tracked through the server_members cache and attach to their profile when they first sign in.
--
-- Player key decision: the editor's player key is the Discord id. It is returned only by
-- staff/caster-only functions (stat_player_options, caster_sheet); every public function returns
-- names and profile ids, never Discord ids.

-- ---------------------------------------------------------------------------------------------
-- 1. Server members cache (filled by the bot: discord-scheduler hourly, discord-sync on request)
-- ---------------------------------------------------------------------------------------------
create table public.server_members (
  discord_id   text primary key check (discord_id ~ '^[0-9]{5,25}$'),
  username     text not null,
  display_name text not null,
  avatar_url   text,
  in_server    boolean not null default true,
  user_id      uuid references public.profiles (id) on delete set null,
  synced_at    timestamptz not null default now()
);
create index server_members_user_id_idx on public.server_members (user_id);
alter table public.server_members enable row level security;
revoke all on public.server_members from anon, authenticated;

/**
 * Upserts a page of guild members from the bot ([{id, username, display_name, avatar_url}]).
 * With p_complete (the last page of a full listing) everyone not seen since p_started is marked
 * as out of the server. Service role only.
 */
create function public.server_members_upsert(p_members jsonb, p_complete boolean default false, p_started timestamptz default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  insert into public.server_members as s (discord_id, username, display_name, avatar_url, in_server, user_id, synced_at)
  select x ->> 'id',
         left(coalesce(nullif(x ->> 'username', ''), 'unknown'), 100),
         left(coalesce(nullif(x ->> 'display_name', ''), nullif(x ->> 'username', ''), 'unknown'), 100),
         nullif(x ->> 'avatar_url', ''),
         true,
         (select p.id from public.profiles p where p.discord_id = x ->> 'id'),
         now()
    from jsonb_array_elements(coalesce(p_members, '[]'::jsonb)) x
   where (x ->> 'id') ~ '^[0-9]{5,25}$'
  on conflict (discord_id) do update
     set username = excluded.username,
         display_name = excluded.display_name,
         avatar_url = excluded.avatar_url,
         in_server = true,
         user_id = coalesce(excluded.user_id, s.user_id),
         synced_at = now();
  get diagnostics v_count = row_count;

  if p_complete and p_started is not null then
    update public.server_members set in_server = false where in_server and synced_at < p_started;
  end if;
  return v_count;
end;
$$;
revoke execute on function public.server_members_upsert(jsonb, boolean, timestamptz) from public, anon, authenticated;

/** When the last full member sync ran (the scheduler refreshes hourly). Service role only. */
create function public.server_members_synced_at()
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select max(synced_at) from public.server_members;
$$;
revoke execute on function public.server_members_synced_at() from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. Caster stream channel on the profile
-- ---------------------------------------------------------------------------------------------
alter table public.profiles
  add column stream_url text check (stream_url is null or (length(stream_url) <= 300 and public.is_stream_url(stream_url)));
grant select (stream_url) on public.profiles to anon, authenticated;
grant update (stream_url) on public.profiles to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Stats tables (no direct access; written only by caster_save_stats)
-- ---------------------------------------------------------------------------------------------
create table public.caster_stat_sheets (
  match_id         uuid primary key references public.matches (id) on delete cascade,
  entered_by       uuid references public.profiles (id) on delete set null,
  -- {"1": ["casters/<match>/map1-x.webp", ...], "2": [...]}: scoreboard screenshots per map number.
  screenshot_paths jsonb not null default '{}'::jsonb check (jsonb_typeof(screenshot_paths) = 'object'),
  notes            text check (notes is null or length(notes) <= 1000),
  saved_at         timestamptz not null default now()
);
create index caster_stat_sheets_entered_by_idx on public.caster_stat_sheets (entered_by);

create table public.caster_map_stats (
  id          uuid primary key default gen_random_uuid(),
  match_id    uuid not null references public.matches (id) on delete cascade,
  map_number  smallint not null check (map_number between 1 and 5),
  team_id     uuid not null references public.teams (id) on delete cascade,
  discord_id  text not null check (discord_id ~ '^[0-9]{5,25}$'),
  user_id     uuid references public.profiles (id) on delete set null,
  kills       integer not null check (kills between 0 and 300),
  deaths      integer not null check (deaths between 0 and 300),
  entered_by  uuid references public.profiles (id) on delete set null,
  updated_at  timestamptz not null default now(),
  unique (match_id, map_number, discord_id)
);
create index caster_map_stats_user_id_idx on public.caster_map_stats (user_id);
create index caster_map_stats_team_id_idx on public.caster_map_stats (team_id);
create index caster_map_stats_discord_id_idx on public.caster_map_stats (discord_id);
create index caster_map_stats_entered_by_idx on public.caster_map_stats (entered_by);

alter table public.caster_stat_sheets enable row level security;
alter table public.caster_map_stats enable row level security;
revoke all on public.caster_stat_sheets, public.caster_map_stats from anon, authenticated;

create trigger caster_stat_sheets_audit after insert or update or delete on public.caster_stat_sheets
  for each row execute function public.audit_staff_change();
create trigger caster_map_stats_audit after insert or update or delete on public.caster_map_stats
  for each row execute function public.audit_staff_change();

-- A new or relinked profile picks up its server member row and any stat lines entered for its
-- Discord id before it signed in.
create function public.profiles_link_discord_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
begin
  if new.discord_id is null then
    return null;
  end if;
  perform set_config('hal.no_audit', 'on', true);
  update public.server_members set user_id = new.id where discord_id = new.discord_id and user_id is distinct from new.id;
  update public.caster_map_stats set user_id = new.id where discord_id = new.discord_id and user_id is distinct from new.id;
  perform set_config('hal.no_audit', v_prev, true);
  return null;
end;
$$;
revoke execute on function public.profiles_link_discord_stats() from public, anon, authenticated;
create trigger profiles_link_discord_stats after insert or update of discord_id on public.profiles
  for each row execute function public.profiles_link_discord_stats();

-- ---------------------------------------------------------------------------------------------
-- 4. Who may enter stats for a match
-- ---------------------------------------------------------------------------------------------
/**
 * Caster, Admin or Staff; never on either team (recusal); a caster only when they claimed the
 * match (broadcast_by) or nobody did.
 */
create function public.can_enter_stats_for(p_user_id uuid, p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select (public.is_admin_for(p_user_id)
             or (public.has_role_for(p_user_id, 'caster') and (m.broadcast_by is null or m.broadcast_by = p_user_id)))
           and not public.is_party_to_match_for(p_user_id, m.id)
      from public.matches m
     where m.id = p_match_id
  ), false);
$$;
revoke execute on function public.can_enter_stats_for(uuid, uuid) from public, anon, authenticated;

create function public.can_enter_stats(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null and public.can_enter_stats_for((select auth.uid()), p_match_id);
$$;
revoke execute on function public.can_enter_stats(uuid) from public, anon;
grant execute on function public.can_enter_stats(uuid) to authenticated;

/** Casters, Admin and Staff (the people who use the Caster section). */
create function public.is_stats_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.is_caster() or public.is_admin();
$$;
revoke execute on function public.is_stats_staff() from public, anon;
grant execute on function public.is_stats_staff() to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 5. Player options for the editor
-- ---------------------------------------------------------------------------------------------
/**
 * Registered players and server members merged by Discord id: both teams' current rosters first
 * (team_id set, sub flagged), then everyone else matching p_search (30 max). Casters, Admin and
 * Staff only. player_key is the Discord id (see the note at the top).
 */
create function public.stat_player_options(p_match_id uuid, p_search text default null)
returns table (
  player_key   text,
  display_name text,
  user_id      uuid,
  team_id      uuid,
  is_sub       boolean,
  registered   boolean,
  in_server    boolean,
  banned       boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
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
           concat_ws(' ', p.activision_id, p.discord_username, s.display_name, s.username) as haystack
      from public.profiles p
      full join public.server_members s on s.discord_id = p.discord_id
     where coalesce(p.discord_id, s.discord_id) is not null
  ),
  roster as (
    select tm.user_id, tm.team_id, tm.role = 'sub' as sub
      from public.team_members tm
     where tm.team_id in (m.home_team_id, m.away_team_id) and tm.left_at is null
  )
  select x.key, x.name, x.uid, r.team_id, coalesce(r.sub, false), x.reg, x.srv, x.ban
    from people x
    left join roster r on r.user_id = x.uid
   where r.team_id is not null
      or (v_q is not null and x.haystack ilike '%' || public.like_pattern(v_q) || '%')
   order by (r.team_id is null), r.team_id = m.away_team_id, coalesce(r.sub, false), lower(x.name)
   limit 60;
end;
$$;
revoke execute on function public.stat_player_options(uuid, text) from public, anon;
grant execute on function public.stat_player_options(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Saving a sheet
-- ---------------------------------------------------------------------------------------------
/**
 * Replaces the match's whole stat sheet in one transaction. p_sheet:
 *   { "notes": text?, "maps": [ { "number": 1, "screenshots": [path...],
 *       "players": [ { "key": discord_id, "side": "home"|"away", "kills": n, "deaths": n } ] } ] }
 * An empty maps list deletes the sheet. Returns { maps, lines, warnings: [text] }.
 */
create function public.caster_save_stats(p_match_id uuid, p_sheet jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
  if public.is_party_to_match(p_match_id) then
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
    if v_n is null or v_n < 1 or v_n > public.series_max_maps() then
      raise exception 'Map numbers go from 1 to %', public.series_max_maps() using errcode = 'P0001';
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
$$;
revoke execute on function public.caster_save_stats(uuid, jsonb) from public, anon;
grant execute on function public.caster_save_stats(uuid, jsonb) to authenticated;

-- Audit feed lines for the summary rows above.
create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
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
$$;

-- ---------------------------------------------------------------------------------------------
-- 7. Reading sheets
-- ---------------------------------------------------------------------------------------------
/**
 * The stored sheet for the editor (casters, Admin, Staff): notes, screenshots, who entered it,
 * whether the viewer may edit it, and every line with its player key and name.
 */
create function public.caster_sheet(p_match_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v jsonb;
begin
  if not public.is_stats_staff() then
    raise exception 'Only casters, Admin and Staff can open stat sheets' using errcode = '42501';
  end if;
  select jsonb_build_object(
           'can_edit', public.can_enter_stats(p_match_id),
           'recused', public.is_party_to_match(p_match_id),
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
$$;
revoke execute on function public.caster_sheet(uuid) from public, anon;
grant execute on function public.caster_sheet(uuid) to authenticated;

/**
 * Matches the Caster section lists under "Stats needed": confirmed matches with no sheet, and
 * sheets with more maps than the confirmed result (flagged). Oldest first. Casters, Admin, Staff.
 */
create function public.caster_stats_queue()
returns table (
  match_id       uuid,
  week           smallint,
  stage          text,
  scheduled_at   timestamptz,
  home_tag       text,
  away_tag       text,
  home_name      text,
  away_name      text,
  result_maps    integer,
  sheet_maps     integer,
  flagged        boolean,
  claimed_by     text,
  entered_by     text,
  can_edit       boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_stats_staff() then
    raise exception 'Only casters, Admin and Staff can see the stats queue' using errcode = '42501';
  end if;
  return query
  with base as (
    select m.*,
           (select count(*)::int from public.match_maps mm where mm.match_id = m.id) as rmaps,
           (select count(distinct c.map_number)::int from public.caster_map_stats c where c.match_id = m.id) as smaps,
           s.entered_by as sheet_by
      from public.matches m
      left join public.caster_stat_sheets s on s.match_id = m.id
     where m.status = 'confirmed'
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
$$;
revoke execute on function public.caster_stats_queue() from public, anon;
grant execute on function public.caster_stats_queue() to authenticated;

/**
 * Public: a confirmed match's caster stats (names and profile ids, never Discord ids). Empty
 * until the result is confirmed.
 */
create function public.match_caster_stats(p_match_id uuid)
returns table (map_number smallint, team_id uuid, user_id uuid, player_name text, kills integer, deaths integer)
language sql
stable
security definer
set search_path = ''
as $$
  select c.map_number, c.team_id, c.user_id,
         coalesce(p.activision_id, sm.display_name, 'Player'),
         c.kills, c.deaths
    from public.caster_map_stats c
    join public.matches m on m.id = c.match_id and m.status = 'confirmed'
    left join public.profiles p on p.id = c.user_id
    left join public.server_members sm on sm.discord_id = c.discord_id
   where c.match_id = p_match_id
   order by c.map_number, c.team_id, c.kills desc;
$$;
grant execute on function public.match_caster_stats(uuid) to anon, authenticated;

/**
 * Public /casters page: every caster with their stream link, the match they are live on, and
 * their last 5 casts (with VOD links).
 */
create function public.caster_directory()
returns table (user_id uuid, name text, avatar_url text, stream_url text, live_match_id uuid, live_url text, recent jsonb)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id,
         coalesce(p.discord_username, p.activision_id, 'HSL caster'),
         p.avatar_url,
         p.stream_url,
         lm.id,
         lm.broadcast_url,
         coalesce((
           select jsonb_agg(x order by x ->> 'scheduled_at' desc)
             from (
               select jsonb_build_object('match_id', m.id, 'scheduled_at', m.scheduled_at, 'week', m.week, 'stage', m.stage,
                                         'home_tag', ht.tag, 'away_tag', at.tag, 'home_series', m.home_series,
                                         'away_series', m.away_series, 'vod_url', coalesce(m.vod_url, m.broadcast_url)) as x
                 from public.matches m
                 join public.teams ht on ht.id = m.home_team_id
                 join public.teams at on at.id = m.away_team_id
                where m.broadcast_by = p.id and m.status in ('confirmed', 'disputed', 'awaiting_reports')
                order by m.scheduled_at desc
                limit 5
             ) r
         ), '[]'::jsonb)
    from public.profiles p
    left join lateral (
      select m.id, m.broadcast_url from public.matches m
       where m.broadcast_by = p.id and m.broadcast_live
       order by m.broadcast_started_at desc nulls last limit 1
    ) lm on true
   where exists (select 1 from public.staff_roles r where r.user_id = p.id and r.role = 'caster')
   order by lm.id is null, lower(coalesce(p.discord_username, p.activision_id, ''));
$$;
grant execute on function public.caster_directory() to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 8. Scoreboard screenshots: screenshots/casters/{match}/map{n}-<id>.webp
-- ---------------------------------------------------------------------------------------------
create policy "screenshots: casters upload sheets" on storage.objects for insert to authenticated
  with check (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'casters'
              and public.can_enter_stats(public.try_uuid((storage.foldername(name))[2])));
create policy "screenshots: casters replace sheets" on storage.objects for update to authenticated
  using (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'casters'
         and public.can_enter_stats(public.try_uuid((storage.foldername(name))[2])));
create policy "screenshots: casters delete sheets" on storage.objects for delete to authenticated
  using (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'casters'
         and public.can_enter_stats(public.try_uuid((storage.foldername(name))[2])));
create policy "screenshots: caster sheets read" on storage.objects for select to authenticated
  using (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'casters'
         and (public.is_stats_staff()
              or (public.match_settled(public.try_uuid((storage.foldername(name))[2]))
                  and public.is_party_to_match(public.try_uuid((storage.foldername(name))[2])))));
