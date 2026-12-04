-- Step 11: import the old site's season (CSV export) into HSL.
--
-- * import_batches / import_keys: one row per applied batch (by checksum) and one stable external
--   key per imported row ("team:1", "player:42", "match:12"...), so running the import twice
--   changes nothing. Service role only.
-- * imported_players: everyone from the old site, rostered or not. Most have no Discord id, so
--   they can't live in server_members / caster_map_stats. They attach to a profile ("claim") when
--   someone signs in with their Discord id, or when an Admin links them on Control center →
--   Imported players. Claiming puts them on their imported team (not a roster change) and makes
--   the designated captain the team's captain.
-- * imported_map_stats: their kills and deaths per map; stat_lines() reads them next to caster
--   stats, so every leaderboard and stat page counts them.
-- * Imported teams may have no captain until one is claimed or an Admin picks one.
-- * The transaction flag hal.import mutes Discord sync and the bot outbox while importing.

-- ---------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------
create table public.import_batches (
  id uuid primary key default gen_random_uuid(),
  source text not null,
  checksum text not null unique,
  applied_at timestamptz not null default now(),
  summary jsonb not null default '{}'::jsonb
);
alter table public.import_batches enable row level security;

create table public.import_keys (
  key text primary key,
  kind text not null,
  row_id uuid not null,
  batch_id uuid not null references public.import_batches (id) on delete cascade,
  created_at timestamptz not null default now()
);
create index import_keys_row_idx on public.import_keys (row_id);
create index import_keys_batch_idx on public.import_keys (batch_id);
alter table public.import_keys enable row level security;

create table public.imported_players (
  id uuid primary key default gen_random_uuid(),
  external_key text not null unique,
  name text not null check (length(btrim(name)) between 1 and 60),
  activision_id text check (activision_id is null or length(activision_id) <= 60),
  discord_id text check (discord_id is null or discord_id ~ '^[0-9]{5,25}$'),
  team_id uuid references public.teams (id) on delete set null,
  role public.member_role,
  is_captain boolean not null default false,
  user_id uuid references public.profiles (id) on delete set null,
  claimed_at timestamptz,
  imported_at timestamptz not null default now(),
  note text check (note is null or length(note) <= 500),
  check ((team_id is null) = (role is null))
);
create index imported_players_team_idx on public.imported_players (team_id);
create index imported_players_user_idx on public.imported_players (user_id);
create index imported_players_discord_idx on public.imported_players (discord_id) where discord_id is not null;
alter table public.imported_players enable row level security;
create policy imported_players_admin_read on public.imported_players
  for select to authenticated using ((select public.is_admin()));

create table public.imported_map_stats (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  map_number smallint not null check (map_number between 1 and 5),
  team_id uuid not null references public.teams (id) on delete cascade,
  imported_player_id uuid not null references public.imported_players (id) on delete cascade,
  kills int not null check (kills between 0 and 300),
  deaths int not null check (deaths between 0 and 300),
  created_at timestamptz not null default now(),
  unique (match_id, map_number, imported_player_id)
);
create index imported_map_stats_player_idx on public.imported_map_stats (imported_player_id);
create index imported_map_stats_team_idx on public.imported_map_stats (team_id);
alter table public.imported_map_stats enable row level security;
create policy imported_map_stats_admin_read on public.imported_map_stats
  for select to authenticated using ((select public.is_admin()));

revoke all on public.import_batches, public.import_keys from anon, authenticated;
revoke insert, update, delete on public.imported_players, public.imported_map_stats from anon, authenticated;
revoke all on public.imported_players, public.imported_map_stats from anon;
grant select on public.imported_players, public.imported_map_stats to authenticated;

create trigger audit_staff_change after insert or update or delete on public.imported_players
  for each row execute function public.audit_staff_change();
create trigger audit_staff_change after insert or update or delete on public.imported_map_stats
  for each row execute function public.audit_staff_change();

-- ---------------------------------------------------------------------------------------------
-- 2. Imported teams may start without a captain.
-- ---------------------------------------------------------------------------------------------
alter table public.teams add column imported_at timestamptz;
grant select (imported_at) on public.teams to anon, authenticated;
alter table public.teams alter column captain_id drop not null;
alter table public.teams add constraint teams_captain_required
  check (captain_id is not null or imported_at is not null);

create or replace function public.teams_add_captain()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.captain_id is not null then
    insert into public.team_members (team_id, season_id, user_id, role)
    values (new.id, new.season_id, new.captain_id, 'starter');
  end if;
  return new;
end;
$$;

create or replace function public.discord_sync_teams_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    perform public.discord_sync_enqueue('team_removed', jsonb_build_object(
      'team_id', old.id, 'role_id', old.discord_role_id, 'channel_id', old.discord_channel_id,
      'voice_channel_id', old.discord_voice_channel_id));
    return old;
  end if;
  -- Ignore writes that only store Discord ids (the sync function's own updates).
  if tg_op = 'UPDATE'
     and new.status is not distinct from old.status
     and new.name is not distinct from old.name
     and new.tag is not distinct from old.tag
     and new.captain_id is not distinct from old.captain_id
     and new.co_captain_id is not distinct from old.co_captain_id then
    return new;
  end if;
  perform public.discord_sync_enqueue('team_sync', jsonb_build_object('team_id', new.id));
  if tg_op = 'UPDATE' and old.captain_id is not null and new.captain_id is distinct from old.captain_id then
    perform public.discord_sync_enqueue('user_sync', jsonb_build_object('user_id', old.captain_id));
  end if;
  if tg_op = 'UPDATE' and old.co_captain_id is not null and new.co_captain_id is distinct from old.co_captain_id then
    perform public.discord_sync_enqueue('user_sync', jsonb_build_object('user_id', old.co_captain_id));
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- 3. hal.import mutes Discord sync and the bot outbox (no #results posts for old matches).
-- ---------------------------------------------------------------------------------------------
create or replace function public.discord_sync_enqueue(p_action text, p_payload jsonb default '{}'::jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
begin
  if coalesce(current_setting('hal.import', true), '') = 'on' then
    return;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'discord_sync_url' limit 1;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'discord_sync_secret' limit 1;
  if v_url is null or v_secret is null then
    return;
  end if;
  perform net.http_post(
    url := v_url,
    body := jsonb_build_object('action', p_action) || coalesce(p_payload, '{}'::jsonb),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-hal-sync-secret', v_secret),
    timeout_milliseconds := 10000
  );
end;
$$;

create or replace function public.enqueue_notification(p_type text, p_payload jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications_outbox (type, payload)
  select p_type, p_payload
   where coalesce(current_setting('hal.import', true), '') <> 'on';
$$;

-- ---------------------------------------------------------------------------------------------
-- 4. Rosters: unclaimed imported players hold their spot; claiming isn't a roster change.
-- ---------------------------------------------------------------------------------------------
/** Unclaimed imported players still holding a spot on the team (optionally one role). */
create function public.imported_spots(p_team_id uuid, p_role public.member_role default null)
returns int
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::int from public.imported_players ip
   where ip.team_id = p_team_id and ip.user_id is null
     and (p_role is null or ip.role = p_role);
$$;
revoke all on function public.imported_spots(uuid, public.member_role) from public, anon, authenticated;

create or replace function public.team_open_spots(p_team_id uuid)
returns table (open integer, starters_open integer, subs_open integer)
language sql
stable
security definer
set search_path = ''
as $$
  select greatest(s.max_roster - count(tm.id) - public.imported_spots(t.id), 0)::int,
         greatest(s.max_starters - count(tm.id) filter (where tm.role = 'starter') - public.imported_spots(t.id, 'starter'), 0)::int,
         greatest(s.max_subs - count(tm.id) filter (where tm.role = 'sub') - public.imported_spots(t.id, 'sub'), 0)::int
    from public.teams t
    join public.seasons s on s.id = t.season_id
    left join public.team_members tm
      on tm.team_id = t.id and tm.left_at is null and not tm.is_emergency
   where t.id = p_team_id
   group by t.id, s.max_roster, s.max_starters, s.max_subs;
$$;

create or replace function public.team_members_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team public.teams;
  v_season public.seasons;
  v_active int;
  v_role_count int;
  v_role_cap int;
  v_counts_as_change boolean;
  v_is_join boolean;
  v_is_drop boolean;
  v_roster_rpc boolean := coalesce(current_setting('hal.roster_rpc', true), '') = 'on';
  v_team_delete boolean := coalesce(current_setting('hal.team_delete', true), '') = 'on';
  v_import_claim boolean := coalesce(current_setting('hal.import_claim', true), '') = 'on';
begin
  select * into v_team from public.teams where id = new.team_id;
  select * into v_season from public.seasons where id = v_team.season_id;
  new.season_id := v_team.season_id;

  v_is_join := tg_op = 'INSERT' and new.left_at is null;
  v_is_drop := tg_op = 'UPDATE' and old.left_at is null and new.left_at is not null;

  if tg_op = 'UPDATE' then
    if new.team_id <> old.team_id or new.user_id <> old.user_id then
      raise exception 'Move players by dropping and re-adding them' using errcode = 'P0001';
    end if;
    if old.left_at is not null and new.left_at is null then
      raise exception 'Re-add a dropped player with a new invite' using errcode = 'P0001';
    end if;
    -- Direct updates by captains (non-staff) may only switch starter/sub; drops use the RPCs.
    if not public.is_internal() and not v_roster_rpc and not public.can_staff_team(new.team_id)
       and (new.left_at is distinct from old.left_at
            or new.is_emergency is distinct from old.is_emergency
            or new.emergency_match_id is distinct from old.emergency_match_id
            or new.joined_at is distinct from old.joined_at) then
      raise exception 'Use Remove player or Leave team to change the roster' using errcode = '42501';
    end if;
  end if;

  if v_is_drop then
    if new.user_id = v_team.captain_id and not v_team_delete then
      raise exception 'Transfer the captaincy before the captain leaves' using errcode = 'P0001';
    end if;
    if new.user_id = v_team.co_captain_id then
      perform set_config('hal.internal', 'on', true);
      update public.teams set co_captain_id = null where id = v_team.id;
      perform set_config('hal.internal', '', true);
    end if;
  end if;

  if v_is_join then
    if v_team.status = 'removed' then
      raise exception 'This team has been removed from the league' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.profiles p where p.id = new.user_id and p.banned_until > now()) then
      raise exception 'This player is banned' using errcode = 'P0001';
    end if;

    if new.is_emergency then
      if not exists (
        select 1 from public.matches m
         where m.id = new.emergency_match_id and new.team_id in (m.home_team_id, m.away_team_id)
      ) then
        raise exception 'An emergency sub must be tied to one of this team''s matches' using errcode = 'P0001';
      end if;
      if exists (
        select 1 from public.team_members tm
         where tm.season_id = new.season_id and tm.user_id = new.user_id
           and tm.left_at is null and not tm.is_emergency
      ) then
        raise exception 'Emergency subs must be free agents' using errcode = 'P0001';
      end if;
    else
      -- Unclaimed imported players hold their spots (the one being claimed is already marked).
      select count(*) into v_active
        from public.team_members tm
       where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency;
      if v_active + public.imported_spots(new.team_id) >= v_season.max_roster then
        raise exception 'Roster is full (max % players)', v_season.max_roster using errcode = 'P0001';
      end if;

      if exists (
        select 1 from public.team_members tm
         where tm.season_id = new.season_id and tm.user_id = new.user_id
           and tm.left_at is null and not tm.is_emergency
      ) then
        raise exception 'This player is already on a team this season' using errcode = 'P0001';
      end if;

      -- Rule 3.11: 1 day before joining (or creating) another team in the same division.
      if v_team.division_id is not null and exists (
        select 1
          from public.team_members tm
          join public.teams t on t.id = tm.team_id
         where tm.user_id = new.user_id
           and t.division_id = v_team.division_id
           and t.id <> v_team.id
           and t.status <> 'removed'
           and tm.left_at > now() - interval '1 day'
           and tm.left_at > timestamptz '2026-11-30 16:10:00+00'
      ) then
        raise exception 'A player who leaves or is dropped can''t join another team in the same division for 24 hours'
          using errcode = 'P0001';
      end if;
    end if;
  end if;

  -- Starter / sub caps, on joining or switching role.
  if not new.is_emergency and new.left_at is null
     and (v_is_join or (tg_op = 'UPDATE' and new.role is distinct from old.role)) then
    v_role_cap := case new.role when 'starter' then v_season.max_starters else v_season.max_subs end;
    select count(*) into v_role_count
      from public.team_members tm
     where tm.team_id = new.team_id and tm.left_at is null and not tm.is_emergency
       and tm.role = new.role and tm.id <> new.id;
    if v_role_count + public.imported_spots(new.team_id, new.role) >= v_role_cap then
      raise exception '% spots are full (max %)',
        case new.role when 'starter' then 'Starter' else 'Sub' end, v_role_cap
        using errcode = 'P0001';
    end if;
  end if;

  -- Roster lock and roster-change limits (not for emergency spots, team deletions or an
  -- imported player taking the spot they already had).
  if (v_is_join or v_is_drop) and not new.is_emergency and not v_team_delete
     and not (v_is_join and v_import_claim) then
    if v_season.roster_lock_at is not null and now() >= v_season.roster_lock_at
       and not public.is_internal() and not public.can_staff_team(new.team_id)
       and coalesce(current_setting('hal.staff_approved', true), '') <> 'on' then
      raise exception 'Rosters are locked for this season' using errcode = 'P0001';
    end if;

    -- Building the roster before the season starts is free; adds/drops in season count.
    v_counts_as_change := v_season.status in ('regular', 'playoffs')
                          and not (v_is_join and new.user_id = v_team.captain_id);
    if v_counts_as_change then
      if v_team.roster_changes_used >= v_season.max_roster_changes then
        raise exception 'No roster changes left (% per season)', v_season.max_roster_changes
          using errcode = 'P0001';
      end if;
      perform set_config('hal.internal', 'on', true);
      update public.teams set roster_changes_used = roster_changes_used + 1 where id = v_team.id;
      perform set_config('hal.internal', '', true);
    end if;
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- 5. Claiming: attach an imported player to a profile.
-- ---------------------------------------------------------------------------------------------
/**
 * Internal. Links the imported player to the user, puts them on their imported team (same role,
 * joined at the import time, not a roster change) and makes a designated captain the captain of a
 * team that has none. Never raises for roster problems: it records them in `note` instead, so a
 * sign-in can't fail because of it. Returns 'claimed', 'claimed_no_roster' or 'already_claimed'.
 */
create function public.import_claim_player(p_imported_id uuid, p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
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

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.imported_players set user_id = p_user_id, claimed_at = now() where id = ip.id;

  select * into v_team from public.teams where id = ip.team_id;
  if found and v_team.status = 'approved' then
    begin
      if not exists (select 1 from public.team_members tm
                      where tm.team_id = v_team.id and tm.user_id = p_user_id and tm.left_at is null) then
        perform set_config('hal.import_claim', 'on', true);
        insert into public.team_members (team_id, season_id, user_id, role, joined_at)
        values (v_team.id, v_team.season_id, p_user_id, ip.role, ip.imported_at);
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
$$;
revoke all on function public.import_claim_player(uuid, uuid) from public, anon, authenticated;

/** Signing in with (or linking) a Discord id claims the imported players with that id. */
create function public.profiles_claim_imported()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if new.discord_id is null then
    return null;
  end if;
  for v_id in
    select ip.id from public.imported_players ip
     where ip.discord_id = new.discord_id and ip.user_id is null
     order by ip.imported_at
  loop
    begin
      perform public.import_claim_player(v_id, new.id);
      insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
      values (null, 'system', 'imported_player_linked', 'imported_players', v_id::text, null,
              jsonb_build_object('user_id', new.id, 'how', 'discord'));
    exception when others then
      null; -- never block a sign-in
    end;
  end loop;
  return null;
end;
$$;
revoke all on function public.profiles_claim_imported() from public, anon, authenticated;

create trigger profiles_claim_imported
  after insert or update of discord_id on public.profiles
  for each row execute function public.profiles_claim_imported();

-- ---------------------------------------------------------------------------------------------
-- 6. Stats: imported lines count everywhere caster stats do.
-- ---------------------------------------------------------------------------------------------
create or replace function public.stat_lines()
returns table (player_key text, user_id uuid, name text, avatar_url text, calling_card text, team_id uuid,
               opponent_id uuid, match_id uuid, season_id uuid, week integer, scheduled_at timestamptz,
               map_number smallint, mode_name text, map_name text, map_won boolean, match_won boolean,
               kills integer, deaths integer)
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(p.id::text, 'm:' || sm.public_id::text, 'l:' || c.id::text),
         p.id,
         coalesce(p.activision_id, sm.display_name, 'Player'),
         coalesce(p.avatar_url, sm.avatar_url),
         p.calling_card,
         c.team_id,
         case when m.home_team_id = c.team_id then m.away_team_id else m.home_team_id end,
         m.id, m.season_id, m.week::int, m.scheduled_at,
         c.map_number, g.name, mp.name,
         mm.winner_team_id = c.team_id,
         case when m.winner_team_id is not null then m.winner_team_id = c.team_id end,
         c.kills, c.deaths
    from public.caster_map_stats c
    join public.matches m on m.id = c.match_id and m.status = 'confirmed' and m.stage <> 'preseason'
    join public.match_maps mm on mm.match_id = c.match_id and mm.map_number = c.map_number
    left join public.game_modes g on g.id = mm.mode_id
    left join public.maps mp on mp.id = mm.map_id
    left join public.profiles p on p.id = c.user_id
    left join public.server_members sm on sm.discord_id = c.discord_id
  union all
  select coalesce(p.id::text, 'i:' || ip.id::text),
         p.id,
         coalesce(p.activision_id, ip.name),
         p.avatar_url,
         p.calling_card,
         s.team_id,
         case when m.home_team_id = s.team_id then m.away_team_id else m.home_team_id end,
         m.id, m.season_id, m.week::int, m.scheduled_at,
         s.map_number, g.name, mp.name,
         mm.winner_team_id = s.team_id,
         case when m.winner_team_id is not null then m.winner_team_id = s.team_id end,
         s.kills, s.deaths
    from public.imported_map_stats s
    join public.imported_players ip on ip.id = s.imported_player_id
    join public.matches m on m.id = s.match_id and m.status = 'confirmed' and m.stage <> 'preseason'
    join public.match_maps mm on mm.match_id = s.match_id and mm.map_number = s.map_number
    left join public.game_modes g on g.id = mm.mode_id
    left join public.maps mp on mp.id = mm.map_id
    left join public.profiles p on p.id = ip.user_id;
$$;

create or replace function public.match_caster_stats(p_match_id uuid)
returns table (map_number smallint, team_id uuid, player_key text, user_id uuid, player_name text, kills integer, deaths integer)
language sql
stable
security definer
set search_path = ''
as $$
  select x.map_number, x.team_id, x.player_key, x.user_id, x.player_name, x.kills, x.deaths
    from (
      select c.map_number, c.team_id,
             coalesce(p.id::text, 'm:' || sm.public_id::text, 'l:' || c.id::text) as player_key,
             p.id as user_id,
             coalesce(p.activision_id, sm.display_name, 'Player') as player_name,
             c.kills, c.deaths
        from public.caster_map_stats c
        join public.matches m on m.id = c.match_id and m.status = 'confirmed'
        left join public.profiles p on p.id = c.user_id
        left join public.server_members sm on sm.discord_id = c.discord_id
       where c.match_id = p_match_id
      union all
      select s.map_number, s.team_id,
             coalesce(p.id::text, 'i:' || ip.id::text),
             p.id,
             coalesce(p.activision_id, ip.name),
             s.kills, s.deaths
        from public.imported_map_stats s
        join public.imported_players ip on ip.id = s.imported_player_id
        join public.matches m on m.id = s.match_id and m.status = 'confirmed'
        left join public.profiles p on p.id = ip.user_id
       where s.match_id = p_match_id
    ) x
   order by x.map_number, x.team_id, x.kills desc;
$$;

create or replace function public.week_top_players(p_from timestamptz, p_to timestamptz, p_limit integer default 3)
returns table (player_key text, user_id uuid, discord_id text, name text, team_tag text, maps integer, kills integer, deaths integer, kd numeric)
language sql
stable
security definer
set search_path = ''
as $$
  with l as (
    select * from public.stat_lines() s where s.scheduled_at >= p_from and s.scheduled_at < p_to
  ),
  tot as (
    select l.player_key,
           (array_agg(l.user_id) filter (where l.user_id is not null))[1] as user_id,
           (array_agg(l.name order by l.scheduled_at desc))[1] as name,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths
      from l group by l.player_key
  ),
  main_team as (
    select distinct on (l.player_key) l.player_key, l.team_id
      from l group by l.player_key, l.team_id
     order by l.player_key, count(*) desc, max(l.scheduled_at) desc
  )
  select t.player_key, t.user_id,
         coalesce(p.discord_id, sm.discord_id, ip.discord_id),
         t.name, tm.tag, t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2)
    from tot t
    left join public.profiles p on p.id = t.user_id
    left join public.server_members sm on 'm:' || sm.public_id::text = t.player_key
    left join public.imported_players ip on 'i:' || ip.id::text = t.player_key
    left join main_team mt on mt.player_key = t.player_key
    left join public.teams tm on tm.id = mt.team_id
   where t.maps >= 2
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name
   limit least(greatest(coalesce(p_limit, 3), 1), 10);
$$;

-- Imported matches already have their stats: keep them off the casters' "Stats needed" queue.
create or replace function public.caster_stats_queue()
returns table (match_id uuid, week smallint, stage text, scheduled_at timestamptz, home_tag text, away_tag text,
               home_name text, away_name text, result_maps integer, sheet_maps integer, flagged boolean,
               claimed_by text, entered_by text, can_edit boolean)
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
       and not exists (select 1 from public.imported_map_stats i where i.match_id = m.id)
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

create or replace function public.account_history(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(concat_ws(', ',
    case when exists (select 1 from public.player_map_stats where user_id = p_user)
           or exists (select 1 from public.caster_map_stats where user_id = p_user)
           or exists (select 1 from public.imported_players where user_id = p_user) then 'match stats' end,
    case when exists (select 1 from public.caster_stat_sheets where entered_by = p_user) then 'stat sheets they entered' end,
    case when exists (select 1 from public.report_submissions where submitted_by = p_user) then 'match reports' end,
    case when exists (select 1 from public.checkins where captain_id = p_user) then 'check-ins' end,
    case when exists (select 1 from public.disputes where opened_by = p_user)
           or exists (select 1 from public.dispute_evidence where added_by = p_user)
           or exists (select 1 from public.dispute_comments where author_id = p_user) then 'disputes' end,
    case when exists (select 1 from public.reschedule_requests where requested_by = p_user) then 'reschedule requests' end,
    case when exists (select 1 from public.roster_requests where requested_by = p_user) then 'emergency sub requests' end,
    case when exists (select 1 from public.penalties where issued_by = p_user) then 'penalties they issued' end,
    case when exists (select 1 from public.teams where captain_id = p_user) then 'a team they captain' end,
    case when exists (select 1 from public.eights_players where user_id = p_user) then '8s matches' end
  ), '');
$$;

-- ---------------------------------------------------------------------------------------------
-- 7. The import itself (service role: scripts/import-csv.ts).
-- ---------------------------------------------------------------------------------------------
/** The row an external key points at, or null. */
create function public.import_key_row(p_key text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select row_id from public.import_keys where key = p_key;
$$;
revoke all on function public.import_key_row(text) from public, anon, authenticated;

/** Does the work; import_apply wraps it (rollback for a dry run). Payload: see docs/IMPORT.md. */
create function public.import_run(p jsonb, p_batch_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_season uuid;
  v_division uuid;
  v_id uuid;
  v_home uuid;
  v_away uuid;
  v_loser uuid;
  v_winner uuid;
  v_mode uuid;
  v_map uuid;
  v_team uuid;
  v_player uuid;
  v_match uuid;
  r jsonb;
  mp jsonb;
  v_counts jsonb := '{}'::jsonb;
  v_claims int := 0;
  v_claim text;
  v_prof uuid;
begin
  -- Season
  v_season := public.import_key_row(p -> 'season' ->> 'key');
  if v_season is null then
    if exists (select 1 from public.seasons where status in ('signups', 'regular', 'playoffs')) then
      raise exception 'Another season is already running; the import creates its own' using errcode = 'P0001';
    end if;
    insert into public.seasons (name, status, starts_on, regular_weeks, matches_per_week, team_scheduling, play_by_time)
    values (p -> 'season' ->> 'name', (p -> 'season' ->> 'status')::public.season_status,
            (p -> 'season' ->> 'starts_on')::date,
            coalesce((p -> 'season' ->> 'regular_weeks')::int, 8),
            coalesce((p -> 'season' ->> 'matches_per_week')::int, 2),
            true, '19:00')
    returning id into v_season;
    insert into public.import_keys (key, kind, row_id, batch_id) values (p -> 'season' ->> 'key', 'season', v_season, p_batch_id);
    v_counts := v_counts || jsonb_build_object('seasons', 1);
  end if;

  -- Division
  v_division := public.import_key_row(p -> 'division' ->> 'key');
  if v_division is null then
    insert into public.divisions (season_id, name, tier)
    values (v_season, p -> 'division' ->> 'name', 1)
    returning id into v_division;
    insert into public.import_keys (key, kind, row_id, batch_id) values (p -> 'division' ->> 'key', 'division', v_division, p_batch_id);
    v_counts := v_counts || jsonb_build_object('divisions', 1);
  end if;

  -- Teams
  for r in select * from jsonb_array_elements(coalesce(p -> 'teams', '[]'::jsonb)) loop
    if public.import_key_row(r ->> 'key') is not null then
      v_counts := jsonb_set(v_counts, '{teams_existing}', to_jsonb(coalesce((v_counts ->> 'teams_existing')::int, 0) + 1));
      continue;
    end if;
    insert into public.teams (season_id, division_id, name, tag, status, forfeit_count, imported_at)
    values (v_season, v_division, r ->> 'name', r ->> 'tag', (r ->> 'status')::public.team_status,
            coalesce((r ->> 'forfeit_count')::int, 0), now())
    returning id into v_id;
    insert into public.import_keys (key, kind, row_id, batch_id) values (r ->> 'key', 'team', v_id, p_batch_id);
    v_counts := jsonb_set(v_counts, '{teams}', to_jsonb(coalesce((v_counts ->> 'teams')::int, 0) + 1));
  end loop;

  -- Players
  for r in select * from jsonb_array_elements(coalesce(p -> 'players', '[]'::jsonb)) loop
    if public.import_key_row(r ->> 'key') is not null then
      v_counts := jsonb_set(v_counts, '{players_existing}', to_jsonb(coalesce((v_counts ->> 'players_existing')::int, 0) + 1));
      continue;
    end if;
    v_team := case when r ->> 'team_key' is not null then public.import_key_row(r ->> 'team_key') end;
    if r ->> 'team_key' is not null and v_team is null then
      raise exception 'Player % points at unknown team %', r ->> 'key', r ->> 'team_key' using errcode = 'P0001';
    end if;
    insert into public.imported_players (external_key, name, activision_id, discord_id, team_id, role, is_captain, note)
    values (r ->> 'key', btrim(r ->> 'name'), nullif(btrim(r ->> 'activision_id'), ''), nullif(r ->> 'discord_id', ''),
            v_team, case when v_team is not null then (r ->> 'role')::public.member_role end,
            v_team is not null and coalesce((r ->> 'captain')::boolean, false),
            nullif(r ->> 'note', ''))
    returning id into v_id;
    insert into public.import_keys (key, kind, row_id, batch_id) values (r ->> 'key', 'player', v_id, p_batch_id);
    v_counts := jsonb_set(v_counts, '{players}', to_jsonb(coalesce((v_counts ->> 'players')::int, 0) + 1));
  end loop;

  -- Matches and their maps
  for r in select * from jsonb_array_elements(coalesce(p -> 'matches', '[]'::jsonb)) loop
    if public.import_key_row(r ->> 'key') is not null then
      v_counts := jsonb_set(v_counts, '{matches_existing}', to_jsonb(coalesce((v_counts ->> 'matches_existing')::int, 0) + 1));
      continue;
    end if;
    v_home := public.import_key_row(r ->> 'home_key');
    v_away := public.import_key_row(r ->> 'away_key');
    if v_home is null or v_away is null then
      raise exception 'Match % points at an unknown team', r ->> 'key' using errcode = 'P0001';
    end if;
    v_loser := case r ->> 'forfeit' when 'home' then v_home when 'away' then v_away end;
    v_winner := case
                  when r ->> 'forfeit' = 'both' then null
                  when v_loser is not null then case when v_loser = v_home then v_away else v_home end
                  when (r ->> 'home_series')::int > (r ->> 'away_series')::int then v_home
                  else v_away end;
    insert into public.matches (season_id, division_id, week, stage, home_team_id, away_team_id,
                                default_at, scheduled_at, play_by, time_tbd, status,
                                home_series, away_series, winner_team_id, forfeit_team_id, double_forfeit,
                                confirmed_at, result_source)
    values (v_season, v_division, (r ->> 'week')::smallint, 'regular', v_home, v_away,
            (r ->> 'scheduled_at')::timestamptz, (r ->> 'scheduled_at')::timestamptz, (r ->> 'play_by')::timestamptz, false,
            case when r ->> 'forfeit' is null then 'confirmed' else 'forfeit' end::public.match_status,
            case when r ->> 'forfeit' is null then (r ->> 'home_series')::smallint end,
            case when r ->> 'forfeit' is null then (r ->> 'away_series')::smallint end,
            v_winner, v_loser, r ->> 'forfeit' = 'both',
            (r ->> 'confirmed_at')::timestamptz,
            case when r ->> 'forfeit' is null then 'admin' else 'forfeit' end)
    returning id into v_match;
    insert into public.import_keys (key, kind, row_id, batch_id) values (r ->> 'key', 'match', v_match, p_batch_id);
    v_counts := jsonb_set(v_counts, '{matches}', to_jsonb(coalesce((v_counts ->> 'matches')::int, 0) + 1));

    for mp in select * from jsonb_array_elements(coalesce(r -> 'maps', '[]'::jsonb)) loop
      select id into v_mode from public.game_modes where lower(name) = lower(mp ->> 'mode');
      select id into v_map from public.maps where lower(name) = lower(mp ->> 'map');
      if v_mode is null or v_map is null then
        raise exception 'Match %: unknown mode or map "%" / "%"', r ->> 'key', mp ->> 'mode', mp ->> 'map' using errcode = 'P0001';
      end if;
      insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id)
      values (v_match, (mp ->> 'number')::smallint, v_mode, v_map, (mp ->> 'home_score')::int, (mp ->> 'away_score')::int,
              case when (mp ->> 'home_score')::int > (mp ->> 'away_score')::int then v_home
                   when (mp ->> 'away_score')::int > (mp ->> 'home_score')::int then v_away end);
      v_counts := jsonb_set(v_counts, '{match_maps}', to_jsonb(coalesce((v_counts ->> 'match_maps')::int, 0) + 1));
    end loop;
  end loop;

  -- Player stats
  for r in select * from jsonb_array_elements(coalesce(p -> 'stats', '[]'::jsonb)) loop
    if public.import_key_row(r ->> 'key') is not null then
      v_counts := jsonb_set(v_counts, '{stats_existing}', to_jsonb(coalesce((v_counts ->> 'stats_existing')::int, 0) + 1));
      continue;
    end if;
    v_match := public.import_key_row(r ->> 'match_key');
    v_team := public.import_key_row(r ->> 'team_key');
    v_player := public.import_key_row(r ->> 'player_key');
    if v_match is null or v_team is null or v_player is null then
      raise exception 'Stat line % points at an unknown match, team or player', r ->> 'key' using errcode = 'P0001';
    end if;
    if not exists (select 1 from public.match_maps where match_id = v_match and map_number = (r ->> 'map_number')::smallint) then
      raise exception 'Stat line %: the match has no map %', r ->> 'key', r ->> 'map_number' using errcode = 'P0001';
    end if;
    insert into public.imported_map_stats (match_id, map_number, team_id, imported_player_id, kills, deaths)
    values (v_match, (r ->> 'map_number')::smallint, v_team, v_player, (r ->> 'kills')::int, (r ->> 'deaths')::int)
    returning id into v_id;
    insert into public.import_keys (key, kind, row_id, batch_id) values (r ->> 'key', 'stat', v_id, p_batch_id);
    v_counts := jsonb_set(v_counts, '{stats}', to_jsonb(coalesce((v_counts ->> 'stats')::int, 0) + 1));
  end loop;

  -- Anyone already signed in with an imported Discord id claims their player now.
  for v_id, v_prof in
    select ip.id, pr.id from public.imported_players ip
      join public.profiles pr on pr.discord_id = ip.discord_id
     where ip.user_id is null
  loop
    v_claim := public.import_claim_player(v_id, v_prof);
    v_claims := v_claims + 1;
  end loop;
  v_counts := v_counts || jsonb_build_object('claimed_now', v_claims, 'season_id', v_season);
  return v_counts;
end;
$$;
revoke all on function public.import_run(jsonb, uuid) from public, anon, authenticated;

/**
 * Service role only. Dry run unless p_apply: everything runs, then rolls back and the counts are
 * returned. A checksum seen before returns {"status": "already_applied"} and changes nothing.
 */
create function public.import_apply(p_payload jsonb, p_apply boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_batch uuid;
  v_counts jsonb;
  v_checksum text := p_payload ->> 'checksum';
begin
  if v_checksum is null or p_payload ->> 'source' is null then
    raise exception 'The payload needs a source and a checksum' using errcode = 'P0001';
  end if;
  select id into v_batch from public.import_batches where checksum = v_checksum;
  if found then
    return jsonb_build_object('status', 'already_applied', 'batch_id', v_batch);
  end if;

  begin
    perform set_config('hal.internal', 'on', true);
    perform set_config('hal.no_audit', 'on', true);
    perform set_config('hal.import', 'on', true);

    insert into public.import_batches (source, checksum) values (p_payload ->> 'source', v_checksum)
    returning id into v_batch;
    v_counts := public.import_run(p_payload, v_batch);
    update public.import_batches set summary = v_counts where id = v_batch;
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (null, 'system', 'csv_import', 'seasons', v_counts ->> 'season_id', null,
            jsonb_build_object('source', p_payload ->> 'source', 'batch_id', v_batch) || (v_counts - 'season_id'));

    perform set_config('hal.import', '', true);
    perform set_config('hal.no_audit', '', true);
    perform set_config('hal.internal', '', true);

    if not p_apply then
      raise exception using errcode = 'HSL01', message = v_counts::text;
    end if;
  exception when sqlstate 'HSL01' then
    return jsonb_build_object('status', 'dry_run') || sqlerrm::jsonb;
  end;
  return jsonb_build_object('status', 'applied', 'batch_id', v_batch) || v_counts;
end;
$$;
revoke all on function public.import_apply(jsonb, boolean) from public, anon, authenticated;
grant execute on function public.import_apply(jsonb, boolean) to service_role;

-- ---------------------------------------------------------------------------------------------
-- 8. Control center → Imported players (Admin and Staff, recusal applies).
-- ---------------------------------------------------------------------------------------------
create function public.admin_imported_players()
returns table (id uuid, name text, activision_id text, discord_hint text, team_id uuid, team_name text, team_tag text,
               team_status text, team_has_captain boolean, role text, is_captain boolean, user_id uuid, user_name text,
               claimed_at timestamptz, note text, maps integer, kills integer, deaths integer, recused boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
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
         t.id is not null and not public.can_staff_team(t.id)
    from public.imported_players ip
    left join public.teams t on t.id = ip.team_id
    left join public.profiles p on p.id = ip.user_id
    left join lateral (
      select count(*)::int as maps, sum(s.kills)::int as kills, sum(s.deaths)::int as deaths
        from public.imported_map_stats s where s.imported_player_id = ip.id
    ) st on true
   order by ip.user_id is not null, t.name nulls last, ip.name;
end;
$$;
revoke all on function public.admin_imported_players() from public, anon;
grant execute on function public.admin_imported_players() to authenticated;

create function public.admin_link_imported_player(p_imported_id uuid, p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  ip public.imported_players;
  v_result text;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into ip from public.imported_players where id = p_imported_id;
  if not found then
    raise exception 'Imported player not found' using errcode = 'P0001';
  end if;
  if ip.team_id is not null and not public.can_staff_team(ip.team_id) then
    raise exception 'Recused: you''re on this player''s team' using errcode = '42501';
  end if;
  if exists (select 1 from public.team_members tm join public.teams t on t.id = tm.team_id
              where tm.user_id = p_user_id and tm.left_at is null and not public.can_staff_team(t.id)) then
    raise exception 'Recused: that account is on your team' using errcode = '42501';
  end if;
  if ip.user_id is not null then
    raise exception 'This player is already linked to an account' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Account not found' using errcode = 'P0001';
  end if;
  v_result := public.import_claim_player(p_imported_id, p_user_id);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'imported_player_linked', 'imported_players', p_imported_id::text, null,
          jsonb_build_object('user_id', p_user_id, 'how', 'admin', 'result', v_result));
  return v_result;
end;
$$;
revoke all on function public.admin_link_imported_player(uuid, uuid) from public, anon;
grant execute on function public.admin_link_imported_player(uuid, uuid) to authenticated;

/** Two imported rows are one person: move the stats onto `keep` and delete `drop`. */
create function public.admin_merge_imported_players(p_keep uuid, p_drop uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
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

  perform set_config('hal.no_audit', 'on', true);
  update public.imported_map_stats set imported_player_id = p_keep where imported_player_id = p_drop;
  update public.import_keys set row_id = p_keep where row_id = p_drop and kind = 'player';
  update public.imported_players
     set activision_id = coalesce(k.activision_id, d.activision_id),
         discord_id = coalesce(k.discord_id, d.discord_id),
         team_id = coalesce(k.team_id, d.team_id),
         role = case when k.team_id is not null then k.role else d.role end,
         is_captain = k.is_captain or (k.team_id is null and d.is_captain),
         note = left(concat_ws(' · ', k.note, 'Merged with ' || d.name), 500)
   where id = p_keep;
  delete from public.imported_players where id = p_drop;
  perform set_config('hal.no_audit', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'imported_players_merged', 'imported_players', p_keep::text,
          jsonb_build_object('name', d.name), jsonb_build_object('name', k.name));
end;
$$;
revoke all on function public.admin_merge_imported_players(uuid, uuid) from public, anon;
grant execute on function public.admin_merge_imported_players(uuid, uuid) to authenticated;

/** Pick the captain of a team (imported teams start without one). The player must be rostered. */
create function public.admin_set_team_captain(p_team_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  t public.teams;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not public.can_staff_team(p_team_id) then
    raise exception 'Recused: you''re on this team' using errcode = '42501';
  end if;
  select * into t from public.teams where id = p_team_id for update;
  if not found then
    raise exception 'Team not found' using errcode = 'P0001';
  end if;
  if t.status = 'removed' then
    raise exception 'This team has been removed from the league' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.team_members tm
                  where tm.team_id = p_team_id and tm.user_id = p_user_id and tm.left_at is null and not tm.is_emergency) then
    raise exception 'The captain must be on the roster' using errcode = 'P0001';
  end if;
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.teams
     set captain_id = p_user_id,
         co_captain_id = case when co_captain_id = p_user_id then null else co_captain_id end
   where id = p_team_id;
  perform set_config('hal.no_audit', '', true);
  perform set_config('hal.internal', '', true);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'captain_set', 'teams', p_team_id::text,
          jsonb_build_object('captain_id', t.captain_id), jsonb_build_object('captain_id', p_user_id));
end;
$$;
revoke all on function public.admin_set_team_captain(uuid, uuid) from public, anon;
grant execute on function public.admin_set_team_captain(uuid, uuid) to authenticated;

/** Public: a team's imported players who haven't signed in yet (team page "Waiting to sign in"). */
create function public.team_imported_players(p_team_id uuid)
returns table (id uuid, name text, role text, is_captain boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select ip.id, ip.name, ip.role::text, ip.is_captain
    from public.imported_players ip
   where ip.team_id = p_team_id and ip.user_id is null
   order by ip.is_captain desc, ip.role, ip.name;
$$;
revoke all on function public.team_imported_players(uuid) from public;
grant execute on function public.team_imported_players(uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 9. Readable audit lines.
-- ---------------------------------------------------------------------------------------------
create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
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
      || case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)' else '' end
    when p_action = 'imported_players_merged' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' merged imported player ' || coalesce(p_old ->> 'name', '?') || ' into ' || coalesce(p_new ->> 'name', '?')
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
    when p_action in ('time_set', 'deadline_extended', 'forfeit_set') then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'time_set' then
             'set the time of ' || public.audit_row_label('matches', p_row_id, null) || ' to '
             || to_char((p_new ->> 'scheduled_at')::timestamptz at time zone 'America/New_York', 'Dy Mon FMDD, FMHH12:MI AM "ET"')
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
$$;
