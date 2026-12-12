-- XP and levels (docs/achievements-levels-plan.md, step 2).
-- Owner decision, Dec 12, 2026: NO triggers on matches, stats or 8s. A scheduled job recalculates every
-- player from the full record, so confirming a match, saving stats and the playoff bracket never run any
-- of this code. The job only reads league tables and writes player_progress. Nothing is ever added to a
-- stored total, so a corrected result or a late account link fixes itself on the next pass.

---------------------------------------------------------------- Tables
create table public.xp_rules (
  key text primary key,
  label text not null check (length(label) between 2 and 80),
  points integer not null check (points between 0 and 10000),
  sort_order smallint not null
);
alter table public.xp_rules enable row level security;
revoke all on public.xp_rules from anon, authenticated;
grant select on public.xp_rules to anon, authenticated;
create policy xp_rules_read on public.xp_rules for select to anon, authenticated using (true);

create table public.player_progress (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  xp integer not null default 0 check (xp >= 0),
  level smallint not null default 1 check (level between 1 and 50),
  -- Where the XP comes from: { "<xp_rules.key>": {"count": 6, "points": 300}, ... }
  sources jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.player_progress enable row level security;
revoke all on public.player_progress from anon, authenticated;
grant select on public.player_progress to anon, authenticated;
create policy player_progress_read on public.player_progress for select to anon, authenticated using (true);
comment on table public.player_progress is 'Derived: rebuilt by progress_refresh(). Not audited, never edited by hand.';

---------------------------------------------------------------- Levels
-- Level n to n + 1 costs 200 + 50 * (n - 1) XP; levels run 1 to 50.
create function public.xp_for_level(p_level integer)
returns integer language sql immutable set search_path = '' as $$
  select 200 * (l.n - 1) + 25 * (l.n - 1) * (l.n - 2)
    from (select least(greatest(coalesce(p_level, 1), 1), 50) as n) l;
$$;

create function public.level_for_xp(p_xp integer)
returns integer language sql immutable set search_path = '' as $$
  select max(n)::integer from generate_series(1, 50) n
   where n = 1 or public.xp_for_level(n) <= coalesce(p_xp, 0);
$$;

---------------------------------------------------------------- Match MVP, in one place
-- Best K/D in the match across both teams among players with 2+ maps (ties all count).
create function public.match_mvps()
returns table (match_id uuid, player_key text, user_id uuid)
language sql stable security definer set search_path = '' as $$
  select r.match_id, r.player_key, r.user_id
    from (
      select a.match_id, a.player_key, a.user_id,
             rank() over (partition by a.match_id
                          order by sum(a.kills)::numeric / greatest(sum(a.deaths), 1) desc, sum(a.kills) desc) as rk
        from public.stat_lines() a
       group by a.match_id, a.player_key, a.user_id
      having count(*) >= 2
    ) r
   where r.rk = 1;
$$;

-- Same result as before; only the MVP count now comes from match_mvps().
CREATE OR REPLACE FUNCTION public.player_breakdown(p_user_id uuid, p_season_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with lines as (
    select * from public.stat_lines() s
     where s.user_id = p_user_id and (p_season_id is null or s.season_id = p_season_id)
  ),
  per_match as (
    select match_id, max(scheduled_at) as scheduled_at, max(opponent_id::text)::uuid as opponent_id,
           bool_or(match_won) as won, bool_or(match_won is not null) as decided,
           sum(kills)::int as kills, sum(deaths)::int as deaths, count(*)::int as maps
      from lines group by match_id
  )
  select jsonb_build_object(
    'career', (
      select jsonb_build_object(
        'maps', count(*),
        'kills', coalesce(sum(kills), 0),
        'deaths', coalesce(sum(deaths), 0),
        'map_wins', count(*) filter (where map_won),
        'matches', (select count(*) from per_match),
        'wins', (select count(*) from per_match where won),
        'losses', (select count(*) from per_match where decided and not won),
        'mvps', (select count(*) from public.match_mvps() v where v.user_id = p_user_id and v.match_id in (select match_id from per_match)),
        'seasons', count(distinct season_id)
      ) from lines
    ),
    'weeks', coalesce((
      select jsonb_agg(jsonb_build_object('week', week, 'maps', maps, 'kills', kills, 'deaths', deaths) order by week)
        from (select week, count(*) as maps, sum(kills) as kills, sum(deaths) as deaths
                from lines group by week) w
    ), '[]'::jsonb),
    'modes', coalesce((
      select jsonb_agg(jsonb_build_object('name', mode_name, 'maps', maps, 'kills', kills, 'deaths', deaths, 'wins', wins) order by maps desc, mode_name)
        from (select coalesce(mode_name, 'Mode') as mode_name, count(*) as maps, sum(kills) as kills, sum(deaths) as deaths,
                     count(*) filter (where map_won) as wins
                from lines group by 1) x
    ), '[]'::jsonb),
    'maps', coalesce((
      select jsonb_agg(jsonb_build_object('name', map_name, 'maps', maps, 'kills', kills, 'deaths', deaths, 'wins', wins) order by maps desc, map_name)
        from (select coalesce(map_name, 'Map') as map_name, count(*) as maps, sum(kills) as kills, sum(deaths) as deaths,
                     count(*) filter (where map_won) as wins
                from lines group by 1) x
    ), '[]'::jsonb),
    'best_match', (
      select jsonb_build_object('match_id', pm.match_id, 'kills', pm.kills, 'deaths', pm.deaths,
                                'maps', pm.maps, 'won', pm.won, 'scheduled_at', pm.scheduled_at, 'opponent', t.name)
        from per_match pm left join public.teams t on t.id = pm.opponent_id
       order by pm.kills::numeric / greatest(pm.deaths, 1) desc, pm.kills desc limit 1
    )
  );
$function$;

---------------------------------------------------------------- XP from the record
-- One row per player and XP source. Null = everyone. League numbers come only from stat_lines(), so
-- preseason, unconfirmed and not-counted matches stay out; casting follows the same rules.
create function public.player_xp_lines(p_user_ids uuid[] default null)
returns table (user_id uuid, key text, count integer, points integer)
language sql stable security definer set search_path = '' as $$
  with lines as materialized (
    select s.user_id, s.match_id, s.map_won, s.match_won
      from public.stat_lines() s
     where s.user_id is not null and (p_user_ids is null or s.user_id = any (p_user_ids))
  ),
  eights as (
    -- Only the first 10 confirmed games of each Eastern day give XP.
    select e.user_id, e.won
      from (
        select ep.user_id, ep.team = em.winner as won,
               row_number() over (
                 partition by ep.user_id, (t.at at time zone 'America/New_York')::date
                 order by t.at, em.id) as n
          from public.eights_players ep
          join public.eights_matches em on em.id = ep.match_id and em.status = 'confirmed'
          cross join lateral (select coalesce(em.rated_at, em.resolved_at, em.created_at) as at) t
         where ep.team is not null and (p_user_ids is null or ep.user_id = any (p_user_ids))
      ) e
     where e.n <= 10
  ),
  counted as (
    select m.id, m.broadcast_by, m.broadcast_started_at
      from public.matches m
     where m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
  ),
  tally as (
    -- Setup done at any rank (not is_profile_complete(), which a later rank rule can switch off again).
    select p.id as user_id, 'profile_complete' as key, 1 as n
      from public.profiles p
     where p.is_player and p.activision_id is not null and p.platform is not null and p.cod_rank is not null
    union all
    select l.user_id, 'league_map', count(*) from lines l group by 1
    union all
    select l.user_id, 'league_map_win', count(*) from lines l where l.map_won group by 1
    union all
    select l.user_id, 'league_match_win', count(distinct l.match_id) from lines l where l.match_won group by 1
    union all
    select v.user_id, 'league_mvp', count(*) from public.match_mvps() v where v.user_id is not null group by 1
    union all
    select tm.user_id, 'championship', count(distinct s.id)
      from public.seasons s
      join public.team_members tm
        on tm.team_id = s.champion_team_id and tm.season_id = s.id and not tm.is_emergency
       and (tm.left_at is null or tm.left_at >= s.ended_at)
     group by 1
    union all
    select e.user_id, 'eights_game', count(*) from eights e group by 1
    union all
    select e.user_id, 'eights_win', count(*) from eights e where e.won group by 1
    union all
    select c.broadcast_by, 'cast_match', count(*)
      from counted c where c.broadcast_by is not null and c.broadcast_started_at is not null group by 1
    union all
    select cs.entered_by, 'stat_sheet', count(*)
      from public.caster_stat_sheets cs join counted c on c.id = cs.match_id
     where cs.entered_by is not null group by 1
  )
  select t.user_id, t.key, t.n::integer, (t.n * r.points)::integer
    from tally t
    join public.xp_rules r on r.key = t.key
    join public.profiles p on p.id = t.user_id
   where p_user_ids is null or t.user_id = any (p_user_ids);
$$;

-- Rebuilds player_progress for these players (null = everyone) in one pass. Only changed rows are written.
create function public.progress_refresh(p_user_ids uuid[] default null)
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_changed integer;
begin
  perform pg_advisory_xact_lock(hashtext('hsl_progress'));
  with fresh as (
    select p.id as user_id, coalesce(sum(x.points), 0)::integer as xp,
           coalesce(jsonb_object_agg(x.key, jsonb_build_object('count', x.count, 'points', x.points))
                    filter (where x.key is not null), '{}'::jsonb) as sources
      from public.profiles p
      left join public.player_xp_lines(p_user_ids) x on x.user_id = p.id
     where p_user_ids is null or p.id = any (p_user_ids)
     group by p.id
  )
  insert into public.player_progress as pp (user_id, xp, level, sources)
  select f.user_id, f.xp, public.level_for_xp(f.xp), f.sources from fresh f
  on conflict (user_id) do update
     set xp = excluded.xp, level = excluded.level, sources = excluded.sources, updated_at = now()
   where (pp.xp, pp.level, pp.sources) is distinct from (excluded.xp, excluded.level, excluded.sources);
  get diagnostics v_changed = row_count;
  return v_changed;
end;
$$;

-- The scheduled pass. Skips its turn if another refresh is still running.
create function public.progress_tick()
returns integer language plpgsql security definer set search_path = '' as $$
begin
  if not pg_try_advisory_xact_lock(hashtext('hsl_progress')) then
    return null;
  end if;
  return public.progress_refresh();
end;
$$;

---------------------------------------------------------------- What the site reads and writes
-- A player's level, how far into it they are, and where the XP came from. Level 1 before the first pass.
create function public.player_xp(p_user_id uuid)
returns table (xp integer, level integer, level_xp integer, level_needs integer, sources jsonb)
language sql stable security definer set search_path = '' as $$
  select coalesce(pp.xp, 0), l.level, coalesce(pp.xp, 0) - public.xp_for_level(l.level),
         -- Null at the top level: there is no next one.
         case when l.level < 50 then public.xp_for_level(l.level + 1) - public.xp_for_level(l.level) end,
         coalesce((
           select jsonb_agg(jsonb_build_object('key', r.key, 'label', r.label,
                                               'count', pp.sources -> r.key -> 'count',
                                               'points', pp.sources -> r.key -> 'points') order by r.sort_order)
             from public.xp_rules r where pp.sources ? r.key), '[]'::jsonb)
    from public.profiles p
    left join public.player_progress pp on pp.user_id = p.id
    cross join lateral (select coalesce(pp.level, 1)::integer as level) l
   where p.id = p_user_id;
$$;

-- Admins tune one value; everyone is recalculated right away. The audit trigger logs it.
create function public.admin_set_xp_rule(p_key text, p_points integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_owner() then
    raise exception 'Only Admins can change XP values' using errcode = '42501';
  end if;
  if p_points is null or p_points < 0 or p_points > 10000 then
    raise exception 'XP has to be a whole number from 0 to 10,000' using errcode = 'P0001';
  end if;
  update public.xp_rules set points = p_points where key = p_key and points <> p_points;
  if not found then
    if not exists (select 1 from public.xp_rules where key = p_key) then
      raise exception 'XP value not found' using errcode = 'P0002';
    end if;
    return;
  end if;
  perform public.progress_refresh();
end;
$$;

-- Same as before, plus a readable label for xp_rules.
CREATE OR REPLACE FUNCTION public.audit_row_label(p_table text, p_row_id text, p_data jsonb)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid := public.try_uuid(p_row_id);
  v_label text;
  v_user uuid;
begin
  case p_table
    when 'matches' then
      select format('match %s vs %s (week %s)', ht.tag, at.tag, m.week) into v_label
        from public.matches m
        join public.teams ht on ht.id = m.home_team_id
        join public.teams at on at.id = m.away_team_id
       where m.id = v_id;
    when 'match_maps' then
      select format('map %s of %s vs %s (week %s)', mm.map_number, ht.tag, at.tag, m.week) into v_label
        from public.match_maps mm
        join public.matches m on m.id = mm.match_id
        join public.teams ht on ht.id = m.home_team_id
        join public.teams at on at.id = m.away_team_id
       where mm.id = v_id;
    when 'teams' then
      select format('team %s [%s]', t.name, t.tag) into v_label from public.teams t where t.id = v_id;
      v_label := coalesce(v_label, 'team ' || (p_data ->> 'name'));
    when 'team_members' then
      select format('%s on %s', coalesce(p.discord_username, 'a player'), t.name) into v_label
        from public.team_members tm
        join public.teams t on t.id = tm.team_id
        left join public.profiles p on p.id = tm.user_id
       where tm.id = v_id;
      v_label := coalesce(v_label, 'a roster spot');
    when 'team_invites' then
      select format('invite for %s to %s', coalesce(p.discord_username, 'a player'), t.name) into v_label
        from public.team_invites i
        join public.teams t on t.id = i.team_id
        left join public.profiles p on p.id = i.user_id
       where i.id = v_id;
    when 'staff_roles' then
      v_user := public.try_uuid(split_part(p_row_id, ':', 1));
      select format('%s role for %s', public.role_label(split_part(p_row_id, ':', 2)), coalesce(p.discord_username, 'a user'))
        into v_label from public.profiles p where p.id = v_user;
      v_label := coalesce(v_label, public.role_label(split_part(p_row_id, ':', 2)) || ' role');
    when 'seasons' then
      select 'season ' || s.name into v_label from public.seasons s where s.id = v_id;
    when 'divisions' then
      select 'division ' || d.name into v_label from public.divisions d where d.id = v_id;
    when 'game_modes' then
      select 'mode ' || g.name into v_label from public.game_modes g where g.id = v_id;
    when 'maps' then
      select 'map ' || mp.name into v_label from public.maps mp where mp.id = v_id;
    when 'map_modes' then
      select format('map pool entry %s / %s', mp.name, g.name) into v_label
        from public.maps mp, public.game_modes g
       where mp.id = public.try_uuid(split_part(p_row_id, ':', 1))
         and g.id = public.try_uuid(split_part(p_row_id, ':', 2));
    when 'calling_cards' then
      v_label := 'calling card ' || coalesce(p_data ->> 'name', left(coalesce(p_row_id, ''), 8));
    when 'penalties' then
      v_label := 'penalty' || coalesce(' (' || (p_data ->> 'type') || ')', '');
    when 'xp_rules' then
      select 'XP value "' || r.label || '"' into v_label from public.xp_rules r where r.key = p_row_id;
    when 'app_settings' then
      v_label := 'setting ' || p_row_id;
    else
      null;
  end case;

  return coalesce(
    v_label,
    coalesce(p_data ->> 'name', replace(regexp_replace(p_table, 's$', ''), '_', ' ') || ' ' || left(coalesce(p_row_id, ''), 8))
  );
end;
$function$;

---------------------------------------------------------------- Grants
do $grants$
declare f text;
begin
  foreach f in array array['public.match_mvps()', 'public.player_xp_lines(uuid[])', 'public.progress_refresh(uuid[])',
                           'public.progress_tick()', 'public.xp_for_level(integer)', 'public.level_for_xp(integer)',
                           'public.player_xp(uuid)', 'public.admin_set_xp_rule(text, integer)'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end
$grants$;
grant execute on function public.player_xp(uuid) to anon, authenticated;
grant execute on function public.admin_set_xp_rule(text, integer) to authenticated;

---------------------------------------------------------------- Values, backfill, schedule
insert into public.xp_rules (key, label, points, sort_order) values
  ('profile_complete', 'Finish your player profile', 100, 1),
  ('league_map', 'Play a league map', 50, 2),
  ('league_map_win', 'Win a league map', 50, 3),
  ('league_match_win', 'Win a league match', 100, 4),
  ('league_mvp', 'Match MVP', 100, 5),
  ('championship', 'Win the championship', 1000, 6),
  ('eights_game', 'Play an 8s game (first 10 per day)', 40, 7),
  ('eights_win', 'Win an 8s game (first 10 per day)', 40, 8),
  ('cast_match', 'Cast a league match', 150, 9),
  ('stat_sheet', 'Enter a match''s player stats', 50, 10),
  ('achievement_common', 'Unlock a Common achievement', 100, 11),
  ('achievement_rare', 'Unlock a Rare achievement', 250, 12),
  ('achievement_epic', 'Unlock an Epic achievement', 500, 13),
  ('achievement_legendary', 'Unlock a Legendary achievement', 1000, 14);
-- After the seed, so the starting values don't fill the audit log.
create trigger xp_rules_audit after insert or update or delete on public.xp_rules
  for each row execute function public.audit_staff_change();

select public.progress_refresh();

-- Every 2 minutes; gives up after 20 seconds rather than ever holding the database.
select cron.schedule('hsl-progress', '*/2 * * * *', $cron$set statement_timeout = '20s'; select public.progress_tick()$cron$);
