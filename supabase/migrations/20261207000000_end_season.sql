-- End of season (Dec 7, 2026; owner request).
--
-- An Admin ends a season with Control center → Season → End season (admin_end_season), never by
-- editing the status. It needs a champion (season_champion: the grand final winner when the
-- winners-bracket team won it, otherwise the reset (GF2) winner), cancels matches nobody played,
-- marks the season complete, makes every player of that season a free agent again, writes one
-- audit row and asks the bot to clean up Discord (season_discord_cleanup + discord-sync
-- action season_cleanup): every team role, team text and voice channel, match/matchup channel
-- (archived ones too), preseason channel and empty match category of the season is deleted, and
-- every rostered player is resynced (Captain/Player off, Free Agent back on). Results, standings,
-- stats and the Hall of Champions stay.
--
-- It also scopes four "is this player on a team" checks to the running season, so Season 1
-- rosters stop counting once the season is over: team_members_sync_free_agent,
-- free_agent_posts_guard, profiles_guard (free agent toggle) and lfg_upsert_as.

-- ---------------------------------------------------------------------------------------------
-- 1. Season columns and the cleanup queue
-- ---------------------------------------------------------------------------------------------
alter table public.seasons
  add column ended_at timestamptz,
  add column ended_by uuid references public.profiles (id) on delete set null,
  add column champion_team_id uuid references public.teams (id) on delete set null;

create table public.season_discord_cleanup (
  season_id uuid primary key references public.seasons (id) on delete cascade,
  requested_at timestamptz not null default now(),
  requested_by uuid references public.profiles (id) on delete set null,
  lease_until timestamptz,
  attempts integer not null default 0,
  user_cursor uuid,
  counts jsonb not null default '{}'::jsonb,
  last_error text,
  finished_at timestamptz
);
alter table public.season_discord_cleanup enable row level security;
revoke all on public.season_discord_cleanup from anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 2. Quiet sync flag: bulk profile writes during the season end skip the per-user Discord sync
--    (the cleanup resyncs those players one by one instead of 100 parallel calls).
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
  if coalesce(current_setting('hal.import', true), '') = 'on'
     or coalesce(current_setting('hal.quiet_sync', true), '') = 'on' then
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

-- ---------------------------------------------------------------------------------------------
-- 3. The champion
-- ---------------------------------------------------------------------------------------------
create function public.season_champion(p_season_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from public.playoff_brackets b where b.season_id = p_season_id) then (
      select case
        when gf.status not in ('confirmed', 'forfeit') or gf.winner_team_id is null then null
        when gf.winner_team_id = gf.home_team_id then gf.winner_team_id
        else (select r.winner_team_id from public.matches r
               where r.season_id = p_season_id and r.bracket_slot = 'GF2' and r.status in ('confirmed', 'forfeit'))
      end
      from public.matches gf
      where gf.season_id = p_season_id and gf.bracket_slot = 'GF' and gf.status <> 'cancelled'
    )
    else (
      -- No bracket (older playoff format): the last round's winner, once no playoff match is left.
      select m.winner_team_id from public.matches m
       where m.season_id = p_season_id and m.stage = 'playoff' and m.status in ('confirmed', 'forfeit')
         and m.winner_team_id is not null
         and not exists (select 1 from public.matches o
                          where o.season_id = p_season_id and o.stage = 'playoff'
                            and o.status not in ('confirmed', 'forfeit', 'cancelled'))
       order by m.playoff_round desc nulls last, m.scheduled_at desc
       limit 1
    )
  end;
$$;
revoke all on function public.season_champion(uuid) from public;
grant execute on function public.season_champion(uuid) to anon, authenticated;

-- Why there's no champion yet, for the End season drawer.
create function public.season_champion_problem(p_season_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when public.season_champion(p_season_id) is not null then null
    when exists (select 1 from public.playoff_brackets b where b.season_id = p_season_id) then
      case
        when exists (select 1 from public.matches r where r.season_id = p_season_id and r.bracket_slot = 'GF2' and r.status <> 'cancelled')
          then 'The grand final reset isn''t settled yet.'
        else 'The grand final isn''t settled yet.'
      end
    when exists (select 1 from public.matches m where m.season_id = p_season_id and m.stage = 'playoff' and m.status <> 'cancelled')
      then 'The playoffs aren''t finished yet.'
    else 'No playoffs have been played yet. Set the bracket on the Playoffs tab.'
  end;
$$;
revoke all on function public.season_champion_problem(uuid) from public, anon;
grant execute on function public.season_champion_problem(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Ending a season is only done through admin_end_season, and can't be undone from the site.
-- ---------------------------------------------------------------------------------------------
create function public.seasons_end_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status is distinct from old.status
     and (new.status = 'complete' or old.status = 'complete')
     and auth.uid() is not null
     and coalesce(current_setting('hal.season_ending', true), '') <> 'on' then
    if new.status = 'complete' then
      raise exception 'End a season with End season on Control center → Season. It checks for a champion and cleans up Discord.' using errcode = 'P0001';
    end if;
    raise exception 'An ended season can''t be reopened.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.seasons_end_guard() from public, anon, authenticated;
create trigger seasons_end_guard before update of status on public.seasons
  for each row execute function public.seasons_end_guard();

-- ---------------------------------------------------------------------------------------------
-- 5. Preview and end
-- ---------------------------------------------------------------------------------------------
create function public.season_end_preview(p_season_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  s public.seasons;
  v_champ uuid;
begin
  if not public.is_owner() then
    raise exception 'Only Admins can end a season.' using errcode = '42501';
  end if;
  select * into s from public.seasons where id = p_season_id;
  if not found then
    raise exception 'Season not found.' using errcode = 'P0001';
  end if;
  v_champ := public.season_champion(p_season_id);
  return jsonb_build_object(
    'season_id', s.id,
    'name', s.name,
    'status', s.status,
    'champion', (select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url)
                   from public.teams t where t.id = v_champ),
    'champion_problem', public.season_champion_problem(p_season_id),
    'unplayed_matches', (select count(*) from public.matches m where m.season_id = p_season_id
                           and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')),
    'disputed_matches', (select count(*) from public.matches m where m.season_id = p_season_id and m.status = 'disputed'),
    'team_roles', (select count(*) from public.teams t where t.season_id = p_season_id and t.discord_role_id is not null),
    'team_channels', (select count(*) from public.teams t where t.season_id = p_season_id and t.discord_channel_id is not null)
                     + (select count(*) from public.teams t where t.season_id = p_season_id and t.discord_voice_channel_id is not null),
    'match_channels', (select count(*) from public.matches m where m.season_id = p_season_id and m.discord_match_channel_id is not null),
    'preseason_channels', (select count(*) from public.preseason_pairings pp where pp.season_id = p_season_id and pp.discord_channel_id is not null),
    'players', (select count(distinct tm.user_id) from public.team_members tm join public.teams t on t.id = tm.team_id
                 where t.season_id = p_season_id and tm.left_at is null and not tm.is_emergency)
  );
end;
$$;
revoke all on function public.season_end_preview(uuid) from public, anon;
grant execute on function public.season_end_preview(uuid) to authenticated;

create function public.admin_end_season(p_season_id uuid, p_confirm text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.seasons;
  v_champ uuid;
  v_champ_label text;
  v_cancelled integer;
  v_free integer;
begin
  if not public.is_owner() then
    raise exception 'Only Admins can end a season.' using errcode = '42501';
  end if;
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Season not found.' using errcode = 'P0001';
  end if;
  if s.status not in ('regular', 'playoffs') then
    raise exception 'Only a season in the regular season or playoffs can be ended.' using errcode = 'P0001';
  end if;
  if lower(btrim(coalesce(p_confirm, ''))) <> lower(btrim(s.name)) then
    raise exception 'Type the season name exactly to confirm.' using errcode = 'P0001';
  end if;
  v_champ := public.season_champion(p_season_id);
  if v_champ is null then
    raise exception 'The season can''t end without a champion. %', public.season_champion_problem(p_season_id) using errcode = 'P0001';
  end if;
  select t.name || ' [' || t.tag || ']' into v_champ_label from public.teams t where t.id = v_champ;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  perform set_config('hal.quiet_sync', 'on', true);

  -- Nobody played these: cancel them (with any pending time proposals and reschedules).
  update public.match_time_proposals set status = 'cancelled', responded_at = now()
   where status = 'pending'
     and match_id in (select m.id from public.matches m where m.season_id = p_season_id
                       and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports'));
  update public.reschedule_requests set status = 'cancelled', responded_at = now()
   where status = 'pending'
     and match_id in (select m.id from public.matches m where m.season_id = p_season_id
                       and m.status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports'));
  with c as (
    update public.matches set status = 'cancelled'
     where season_id = p_season_id and status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')
    returning id
  )
  select count(*) into v_cancelled from c;

  perform set_config('hal.season_ending', 'on', true);
  update public.seasons
     set status = 'complete', ended_at = now(), ended_by = auth.uid(), champion_team_id = v_champ
   where id = p_season_id;
  perform set_config('hal.season_ending', 'off', true);

  -- Everyone who played this season is a free agent again (Season 2 starts with no teams).
  update public.profiles p
     set is_free_agent = true
   where not p.is_free_agent
     and p.is_player
     and exists (select 1 from public.team_members tm join public.teams t on t.id = tm.team_id
                  where tm.user_id = p.id and t.season_id = p_season_id and tm.left_at is null and not tm.is_emergency)
     and not exists (select 1 from public.team_members tm
                      join public.seasons x on x.id = tm.season_id
                     where tm.user_id = p.id and tm.left_at is null and not tm.is_emergency
                       and x.status in ('signups', 'regular', 'playoffs'));
  get diagnostics v_free = row_count;

  perform set_config('hal.quiet_sync', 'off', true);
  perform set_config('hal.no_audit', 'off', true);
  perform set_config('hal.internal', 'off', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), 'owner', 'season_ended', 'seasons', p_season_id::text,
          jsonb_build_object('status', s.status),
          jsonb_build_object('status', 'complete', 'name', s.name, 'champion_team_id', v_champ, 'champion', v_champ_label,
                             'cancelled_matches', v_cancelled, 'free_agents', v_free));

  insert into public.season_discord_cleanup (season_id, requested_by)
  values (p_season_id, auth.uid())
  on conflict (season_id) do update
    set requested_at = now(), requested_by = excluded.requested_by, finished_at = null, attempts = 0,
        user_cursor = null, last_error = null, lease_until = null, counts = '{}'::jsonb;
  perform public.discord_sync_enqueue('season_cleanup', jsonb_build_object('season_id', p_season_id));

  return jsonb_build_object('champion_team_id', v_champ, 'champion', v_champ_label,
                            'cancelled_matches', v_cancelled, 'free_agents', v_free);
end;
$$;
revoke all on function public.admin_end_season(uuid, text) from public, anon;
grant execute on function public.admin_end_season(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 6. Cleanup status (Admin page) and the bot's helpers (service role only)
-- ---------------------------------------------------------------------------------------------
create function public.season_cleanup_status(p_season_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case when public.is_admin() then (
    select jsonb_build_object(
      'requested_at', c.requested_at, 'finished_at', c.finished_at, 'running', coalesce(c.lease_until > now(), false),
      'attempts', c.attempts, 'last_error', c.last_error, 'counts', c.counts)
      from public.season_discord_cleanup c where c.season_id = p_season_id)
  end;
$$;
revoke all on function public.season_cleanup_status(uuid) from public, anon;
grant execute on function public.season_cleanup_status(uuid) to authenticated;

-- Take the cleanup for up to 3 minutes. Several runs can't overlap.
create function public.season_cleanup_claim(p_season_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.season_discord_cleanup
     set lease_until = now() + interval '3 minutes', attempts = attempts + 1
   where season_id = p_season_id and finished_at is null
     and (lease_until is null or lease_until < now());
  return found;
end;
$$;

create function public.season_cleanup_release(p_season_id uuid, p_cursor uuid, p_counts jsonb, p_finished boolean, p_error text)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.season_discord_cleanup
     set lease_until = null,
         user_cursor = p_cursor,
         counts = coalesce(p_counts, counts),
         last_error = p_error,
         finished_at = case when p_finished then now() end
   where season_id = p_season_id;
$$;

-- Admin "Run cleanup again" (via discord-sync): start over for a season that has ended.
create function public.season_cleanup_reset(p_season_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.seasons s where s.id = p_season_id and s.status = 'complete') then
    return false;
  end if;
  insert into public.season_discord_cleanup (season_id) values (p_season_id)
  on conflict (season_id) do update
    set finished_at = null, attempts = 0, user_cursor = null, last_error = null, lease_until = null;
  return true;
end;
$$;

-- Unfinished cleanups the scheduler should nudge (gives up after 6 tries; the Admin can rerun).
create function public.season_cleanup_due()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select c.season_id from public.season_discord_cleanup c
   where c.finished_at is null and c.attempts < 6 and (c.lease_until is null or c.lease_until < now());
$$;

-- The season's rostered players with a Discord account, after a cursor, in id order.
create function public.season_cleanup_players(p_season_id uuid, p_after uuid, p_limit integer)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select distinct tm.user_id
    from public.team_members tm
    join public.teams t on t.id = tm.team_id
    join public.profiles p on p.id = tm.user_id
   where t.season_id = p_season_id and not tm.is_emergency and p.discord_id is not null
     and (p_after is null or tm.user_id > p_after)
   order by tm.user_id
   limit greatest(1, least(p_limit, 200));
$$;

-- Forget deleted match and preseason channels without filling the audit log.
create function public.season_cleanup_forget_channels(p_match_ids uuid[], p_pairing_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform set_config('hal.no_audit', 'on', true);
  update public.matches
     set discord_match_channel_id = null,
         discord_match_channel_closed_at = coalesce(discord_match_channel_closed_at, now())
   where id = any (coalesce(p_match_ids, '{}'));
  update public.preseason_pairings set discord_channel_id = null where id = any (coalesce(p_pairing_ids, '{}'));
  perform set_config('hal.no_audit', 'off', true);
end;
$$;

revoke all on function public.season_cleanup_claim(uuid) from public, anon, authenticated;
revoke all on function public.season_cleanup_release(uuid, uuid, jsonb, boolean, text) from public, anon, authenticated;
revoke all on function public.season_cleanup_reset(uuid) from public, anon, authenticated;
revoke all on function public.season_cleanup_due() from public, anon, authenticated;
revoke all on function public.season_cleanup_players(uuid, uuid, integer) from public, anon, authenticated;
revoke all on function public.season_cleanup_forget_channels(uuid[], uuid[]) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- 7. "On a team" means a team in the running season (Season 1 rosters stay as history).
--    Plus the audit feed line for season_ended.
-- ---------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.free_agent_posts_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if public.is_internal() then
    return new;
  end if;
  if new.active and (tg_op = 'INSERT' or not old.active) then
    -- Staff-only accounts can't be free agents, admins included.
    if not exists (select 1 from public.profiles p where p.id = new.user_id and p.is_player) then
      raise exception 'Staff-only accounts can''t post as a free agent.' using errcode = 'P0001';
    end if;
    if not public.is_admin() then
      if exists (
        select 1 from public.team_members tm
         where tm.user_id = new.user_id and tm.left_at is null and not tm.is_emergency
           and tm.season_id in (select s2.id from public.seasons s2 where s2.status in ('signups', 'regular', 'playoffs'))
      ) then
        raise exception 'You are on a team. Leave it to post as a free agent.' using errcode = 'P0001';
      end if;
      if not public.is_profile_complete(new.user_id) then
        raise exception '%', coalesce(public.rank_block_reason(new.user_id), 'Finish your profile before posting as a free agent.')
          using errcode = 'P0001';
      end if;
    end if;
    update public.profiles set is_free_agent = true where id = new.user_id and not is_free_agent;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.profiles_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.is_player is distinct from old.is_player then
    if not public.is_internal() and not public.is_owner() then
      raise exception 'Only the owner can change whether an account plays' using errcode = '42501';
    end if;
    if not new.is_player and exists (
      select 1 from public.team_members tm
        join public.seasons s on s.id = tm.season_id
       where tm.user_id = new.id and tm.left_at is null and not tm.is_emergency
         and s.status in ('signups', 'regular', 'playoffs')
    ) then
      raise exception 'This account is on a team this season. Remove it from the team first.' using errcode = 'P0001';
    end if;
  end if;
  if not new.is_player then
    new.is_free_agent := false;
  end if;

  if new.cod_rank is distinct from old.cod_rank then
    new.rank_exception_at := null;
    new.rank_exception_by := null;
  elsif (new.rank_exception_at is distinct from old.rank_exception_at or new.rank_exception_by is distinct from old.rank_exception_by)
        and not public.is_internal() and coalesce(current_setting('bil.rank_exception', true), '') <> 'on' then
    raise exception 'Only admins can approve rank exceptions' using errcode = '42501';
  end if;

  if public.is_internal() then
    return new;
  end if;
  if new.banned_until is distinct from old.banned_until
     and (not public.is_admin() or old.id = (select auth.uid())) then
    raise exception 'Only league staff can change bans' using errcode = '42501';
  end if;

  if new.age_confirmed_at is distinct from old.age_confirmed_at then
    if old.age_confirmed_at is not null then
      raise exception 'Age confirmation cannot be changed once given' using errcode = '42501';
    end if;
    new.age_confirmed_at := now();
  end if;
  if new.controller_confirmed_at is distinct from old.controller_confirmed_at then
    if old.controller_confirmed_at is not null then
      raise exception 'Controller confirmation cannot be changed once given' using errcode = '42501';
    end if;
    new.controller_confirmed_at := now();
  end if;

  if new.is_free_agent and not old.is_free_agent and exists (
    select 1 from public.team_members tm
     where tm.user_id = new.id and tm.left_at is null and not tm.is_emergency
       and tm.season_id in (select s2.id from public.seasons s2 where s2.status in ('signups', 'regular', 'playoffs'))
  ) then
    raise exception 'You are on a team. Leave it to list yourself as a free agent.' using errcode = 'P0001';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.team_members_sync_free_agent()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.is_emergency then
    return new;
  end if;
  update public.profiles p
     set is_free_agent = not exists (
       select 1 from public.team_members tm
        where tm.user_id = p.id and tm.left_at is null and not tm.is_emergency
          and tm.season_id in (select s2.id from public.seasons s2 where s2.status in ('signups', 'regular', 'playoffs'))
     )
   where p.id = new.user_id;
  -- Joining a team takes your free agent post down.
  if new.left_at is null then
    update public.free_agent_posts set active = false where user_id = new.user_id and active;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.lfg_upsert_as(p_user_id uuid, p_role text, p_availability text, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.profiles;
  v_post public.free_agent_posts;
  v_last timestamptz;
  v_role text := nullif(btrim(coalesce(p_role, '')), '');
  v_season uuid;
  v_prev text := coalesce(current_setting('hal.internal', true), '');
begin
  select * into p from public.profiles where id = p_user_id;
  if not found then
    raise exception 'Player not found' using errcode = 'P0002';
  end if;
  if p.banned_until > now() then
    raise exception 'You are banned from league play' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.team_members tm where tm.user_id = p_user_id and tm.left_at is null and not tm.is_emergency
               and tm.season_id in (select s2.id from public.seasons s2 where s2.status in ('signups', 'regular', 'playoffs'))) then
    raise exception 'You are on a team. Leave it to post as a free agent.' using errcode = 'P0001';
  end if;
  if not public.is_profile_complete(p_user_id) then
    raise exception 'Finish your profile (Activision ID, platform and age) before posting.' using errcode = 'P0001';
  end if;
  -- Role: AR, SMG or Flex in any case.
  if v_role is not null then
    v_role := case lower(v_role) when 'ar' then 'AR' when 'smg' then 'SMG' when 'flex' then 'Flex' else null end;
    if v_role is null then
      raise exception 'Role must be AR, SMG or Flex (or leave it blank)' using errcode = 'P0001';
    end if;
  end if;

  select * into v_post from public.free_agent_posts where user_id = p_user_id and active;

  select id into v_season from public.seasons where status in ('signups', 'regular', 'playoffs') limit 1;
  perform set_config('hal.internal', 'on', true);
  if v_post.id is null then
    insert into public.free_agent_posts (user_id, season_id, platform, preferred_role, availability, note, active)
    values (p_user_id, v_season, p.platform, v_role, left(nullif(btrim(p_availability), ''), 280), left(nullif(btrim(p_note), ''), 1000), true)
    returning * into v_post;
  else
    update public.free_agent_posts
       set platform = p.platform, preferred_role = v_role,
           availability = left(nullif(btrim(p_availability), ''), 280), note = left(nullif(btrim(p_note), ''), 1000)
     where id = v_post.id
    returning * into v_post;
  end if;
  update public.profiles set is_free_agent = true where id = p_user_id and not is_free_agent;
  perform set_config('hal.internal', v_prev, true);

  return jsonb_build_object(
    'post_id', v_post.id,
    'platform', v_post.platform,
    'role', v_post.preferred_role,
    'availability', v_post.availability,
    'note', v_post.note,
    'activision_id', p.activision_id,
    'discord_username', p.discord_username,
    'channel_id', v_post.discord_channel_id,
    'message_id', v_post.discord_message_id
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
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
