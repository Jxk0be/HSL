-- Admin and Staff can hide a player from the leaderboards (left the league, banned, ...).
-- Stored per player, not per season: the row keeps the player key plus whatever identifies the
-- person once their key changes (profile id, imported player, Discord id for server members), so
-- a hidden imported player stays hidden after they sign in. Their stats stay on match, team and
-- player pages (history); only the season leaderboard (and the lists built on it) and player of
-- the week skip them. Every hide/unhide writes a public audit line with the reason.

create table public.leaderboard_hidden (
  player_key text primary key,
  name text not null,
  user_id uuid references public.profiles (id) on delete cascade,
  imported_player_id uuid references public.imported_players (id) on delete cascade,
  discord_id text,
  reason text not null check (length(btrim(reason)) between 1 and 300),
  hidden_by uuid references public.profiles (id) on delete set null,
  hidden_at timestamptz not null default now()
);
create index leaderboard_hidden_user_idx on public.leaderboard_hidden (user_id);
create index leaderboard_hidden_imported_idx on public.leaderboard_hidden (imported_player_id);
alter table public.leaderboard_hidden enable row level security;
revoke all on public.leaderboard_hidden from anon, authenticated;
create trigger audit_staff_change after insert or update or delete on public.leaderboard_hidden
  for each row execute function public.audit_staff_change();

/** Internal: is this stat line's player hidden from the leaderboards? */
create function public.leaderboard_is_hidden(p_key text, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.leaderboard_hidden h
     where h.player_key = p_key
        or (p_user is not null and (
              h.user_id = p_user
              or h.imported_player_id in (select ip.id from public.imported_players ip where ip.user_id = p_user)
              or h.discord_id = (select p.discord_id from public.profiles p where p.id = p_user)))
  );
$$;
revoke all on function public.leaderboard_is_hidden(text, uuid) from public, anon, authenticated;

create function public.admin_hide_from_leaderboard(p_player_key text, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
  v_user uuid;
  v_imported uuid;
  v_discord text;
  v_team uuid;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if p_reason is null or btrim(p_reason) = '' then
    raise exception 'Give a reason. It goes in the public audit log.' using errcode = 'P0001';
  end if;
  if length(btrim(p_reason)) > 300 then
    raise exception 'Keep the reason under 300 characters' using errcode = 'P0001';
  end if;
  select (array_agg(l.name order by l.scheduled_at desc))[1], (array_agg(l.user_id) filter (where l.user_id is not null))[1]
    into v_name, v_user
    from public.stat_lines() l where l.player_key = p_player_key;
  if v_name is null then
    raise exception 'This player isn''t on any leaderboard' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.leaderboard_hidden where player_key = p_player_key) then
    raise exception 'This player is already hidden' using errcode = 'P0001';
  end if;
  if p_player_key like 'i:%' then
    v_imported := substr(p_player_key, 3)::uuid;
  elsif p_player_key like 'm:%' then
    select sm.discord_id into v_discord from public.server_members sm where sm.public_id::text = substr(p_player_key, 3);
  end if;

  -- Recusal: not a player on your own team.
  select tm.team_id into v_team from public.team_members tm
   where v_user is not null and tm.user_id = v_user and tm.left_at is null and not tm.is_emergency
   limit 1;
  if v_team is null and v_imported is not null then
    select ip.team_id into v_team from public.imported_players ip where ip.id = v_imported;
  end if;
  if v_team is not null and not public.can_staff_team(v_team) then
    raise exception 'Recused: this player is on your team' using errcode = '42501';
  end if;

  perform set_config('hal.no_audit', 'on', true);
  insert into public.leaderboard_hidden (player_key, name, user_id, imported_player_id, discord_id, reason, hidden_by)
  values (p_player_key, v_name, v_user, v_imported, v_discord, btrim(p_reason), auth.uid());
  perform set_config('hal.no_audit', '', true);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'leaderboard_hidden', 'leaderboard_hidden', p_player_key, null,
          jsonb_build_object('name', v_name, 'reason', btrim(p_reason)));
end;
$$;
revoke all on function public.admin_hide_from_leaderboard(text, text) from public, anon;
grant execute on function public.admin_hide_from_leaderboard(text, text) to authenticated;

create function public.admin_unhide_from_leaderboard(p_player_key text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  h public.leaderboard_hidden;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into h from public.leaderboard_hidden where player_key = p_player_key;
  if not found then
    raise exception 'This player isn''t hidden' using errcode = 'P0001';
  end if;
  perform set_config('hal.no_audit', 'on', true);
  delete from public.leaderboard_hidden where player_key = p_player_key;
  perform set_config('hal.no_audit', '', true);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'leaderboard_unhidden', 'leaderboard_hidden', p_player_key,
          jsonb_build_object('name', h.name, 'reason', h.reason), jsonb_build_object('name', h.name));
end;
$$;
revoke all on function public.admin_unhide_from_leaderboard(text) from public, anon;
grant execute on function public.admin_unhide_from_leaderboard(text) to authenticated;

/** Admin and Staff: who is hidden, why and by whom. */
create function public.leaderboard_hidden_list()
returns table (player_key text, name text, reason text, hidden_by_name text, hidden_at timestamptz)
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
  select h.player_key, h.name, h.reason, coalesce(p.discord_username, p.activision_id), h.hidden_at
    from public.leaderboard_hidden h
    left join public.profiles p on p.id = h.hidden_by
   order by h.hidden_at desc;
end;
$$;
revoke all on function public.leaderboard_hidden_list() from public, anon;
grant execute on function public.leaderboard_hidden_list() to authenticated;

-- The season leaderboard (and the Standings/Home lists built on it) skips hidden players.
create or replace function public.season_leaderboard(p_season_id uuid)
returns table (
  player_key text, user_id uuid, name text, avatar_url text, calling_card text,
  team_id uuid, team_name text, team_tag text, team_logo_url text,
  maps_played integer, kills integer, deaths integer, kd numeric, map_wins integer, win_pct numeric,
  incomplete boolean, incomplete_reason text
)
language sql
stable
security definer
set search_path = ''
as $$
  with l as (
    select * from public.stat_lines() s where s.season_id = p_season_id
  ),
  tot as (
    select l.player_key,
           (array_agg(l.user_id) filter (where l.user_id is not null))[1] as user_id,
           (array_agg(l.name order by l.scheduled_at desc))[1] as name,
           (array_agg(l.avatar_url order by l.scheduled_at desc))[1] as avatar_url,
           (array_agg(l.calling_card order by l.scheduled_at desc))[1] as calling_card,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           count(*) filter (where l.map_won)::int as wins
      from l group by l.player_key
  ),
  main_team as (
    select distinct on (l.player_key) l.player_key, l.team_id
      from l
     group by l.player_key, l.team_id
     order by l.player_key, count(*) desc, max(l.scheduled_at) desc
  )
  select t.player_key, t.user_id, t.name, t.avatar_url, t.calling_card,
         tm.id, tm.name, tm.tag, tm.logo_url,
         t.maps, t.kills, t.deaths,
         round(t.kills::numeric / greatest(t.deaths, 1), 2),
         t.wins,
         round(t.wins * 100.0 / t.maps, 1),
         f.user_id is not null,
         case when f.user_id is not null then coalesce(nullif(btrim(f.note), ''), 'Marked incomplete by league staff') end
    from tot t
    left join main_team mt on mt.player_key = t.player_key
    left join public.teams tm on tm.id = mt.team_id
    left join public.player_stat_flags f on f.season_id = p_season_id and f.user_id = t.user_id
   where not public.leaderboard_is_hidden(t.player_key, t.user_id)
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name;
$$;

-- Player of the week skips them too.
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
     and not public.leaderboard_is_hidden(t.player_key, t.user_id)
   order by round(t.kills::numeric / greatest(t.deaths, 1), 2) desc, t.kills desc, t.name
   limit least(greatest(coalesce(p_limit, 3), 1), 10);
$$;


create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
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
