-- Season 1 schedule change (Dec 6, 2026): games against teams that left the league stay on the
-- Matches page as history but no longer count. matches.counted = false keeps a settled match out of
-- standings (match_results_v), every player stat (stat_lines), team map/mode stats and site_counts.
-- Staff set it with admin_set_match_counted(match, counted, reason) (one audit row with the reason).

alter table public.matches add column counted boolean not null default true;
comment on column public.matches.counted is
  'False = kept as history but left out of standings and every stat (set with admin_set_match_counted).';

create or replace view public.match_results_v with (security_invoker = true) as
SELECT m.id AS match_id,
    m.season_id,
    m.division_id,
    m.stage,
    m.playoff_round,
    m.week,
    m.scheduled_at,
    m.status,
    s.team_id,
    s.opponent_id,
    s.is_home,
        CASE
            WHEN m.status = 'forfeit'::public.match_status THEN NOT m.double_forfeit AND m.forfeit_team_id <> s.team_id
            ELSE m.winner_team_id = s.team_id
        END AS won,
        CASE
            WHEN m.status = 'forfeit'::public.match_status THEN
            CASE
                WHEN m.double_forfeit OR m.forfeit_team_id = s.team_id THEN 0
                ELSE public.wins_needed(m.best_of::integer)
            END
            WHEN s.is_home THEN COALESCE(m.home_series::integer, 0)
            ELSE COALESCE(m.away_series::integer, 0)
        END AS maps_won,
        CASE
            WHEN m.status = 'forfeit'::public.match_status THEN
            CASE
                WHEN m.double_forfeit OR m.forfeit_team_id = s.team_id THEN public.wins_needed(m.best_of::integer)
                ELSE 0
            END
            WHEN s.is_home THEN COALESCE(m.away_series::integer, 0)
            ELSE COALESCE(m.home_series::integer, 0)
        END AS maps_lost,
    COALESCE(( SELECT
                CASE
                    WHEN s.is_home THEN mm.home_score - mm.away_score
                    ELSE mm.away_score - mm.home_score
                END AS "case"
           FROM public.match_maps mm
          WHERE mm.match_id = m.id AND mm.home_score IS NOT NULL AND mm.away_score IS NOT NULL
          ORDER BY mm.map_number DESC
         LIMIT 1), 0) AS deciding_diff
   FROM public.matches m
     CROSS JOIN LATERAL ( VALUES (m.home_team_id,m.away_team_id,true), (m.away_team_id,m.home_team_id,false)) s(team_id, opponent_id, is_home)
  WHERE m.counted AND (m.status = 'confirmed'::public.match_status AND m.winner_team_id IS NOT NULL OR m.status = 'forfeit'::public.match_status AND (m.forfeit_team_id IS NOT NULL OR m.double_forfeit));

create or replace view public.team_maps_played_v with (security_invoker = true) as
 select m.season_id, s.team_id, count(mm.id)::integer as maps_played
   from public.matches m
   join public.match_maps mm on mm.match_id = m.id
   cross join lateral (values (m.home_team_id), (m.away_team_id)) s(team_id)
  where m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
  group by m.season_id, s.team_id;

create or replace view public.team_mode_records_v with (security_invoker = true) as
 select m.season_id, s.team_id, mm.mode_id, gm.name as mode_name,
        (count(*) filter (where w.winner = s.team_id))::integer as wins,
        (count(*) filter (where w.winner <> s.team_id))::integer as losses
   from public.matches m
   join public.match_maps mm on mm.match_id = m.id
   join public.game_modes gm on gm.id = mm.mode_id
   cross join lateral (values (m.home_team_id), (m.away_team_id)) s(team_id)
   cross join lateral (
     select coalesce(mm.winner_team_id,
              case when mm.home_score > mm.away_score then m.home_team_id
                   when mm.away_score > mm.home_score then m.away_team_id end) as winner
   ) w
  where m.status = 'confirmed' and m.stage <> 'preseason' and m.counted and w.winner is not null
  group by m.season_id, s.team_id, mm.mode_id, gm.name;

CREATE OR REPLACE FUNCTION public.stat_lines()
 RETURNS TABLE(player_key text, user_id uuid, name text, avatar_url text, calling_card text, team_id uuid, opponent_id uuid, match_id uuid, season_id uuid, week integer, scheduled_at timestamp with time zone, map_number smallint, mode_name text, map_name text, map_won boolean, match_won boolean, kills integer, deaths integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    join public.matches m on m.id = c.match_id and m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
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
    join public.matches m on m.id = s.match_id and m.status = 'confirmed' and m.stage <> 'preseason' and m.counted
    join public.match_maps mm on mm.match_id = s.match_id and mm.map_number = s.map_number
    left join public.game_modes g on g.id = mm.mode_id
    left join public.maps mp on mp.id = mm.map_id
    left join public.profiles p on p.id = ip.user_id;
$function$;

CREATE OR REPLACE FUNCTION public.site_counts()
 RETURNS TABLE(players bigint, teams bigint, matches bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    (select count(*) from public.profiles p where p.is_player and public.is_profile_complete(p.id)),
    (select count(*) from public.teams t
       join public.seasons s on s.id = t.season_id
      where t.status = 'approved' and s.status in ('signups', 'regular', 'playoffs')),
    (select count(*) from public.matches m
      where m.status in ('confirmed', 'forfeit') and m.stage <> 'preseason' and m.counted);
$function$;

CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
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

create function public.admin_set_match_counted(p_match_id uuid, p_counted boolean, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
begin
  if not public.is_admin() then
    raise exception 'Only staff can change whether a match counts' using errcode = '42501';
  end if;
  if v_reason is null or length(v_reason) > 500 then
    raise exception 'Give a reason (up to 500 characters)' using errcode = 'P0001';
  end if;
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  if m.counted = p_counted then
    return;
  end if;
  perform set_config('hal.no_audit', 'on', true);
  update public.matches set counted = p_counted where id = p_match_id;
  perform set_config('hal.no_audit', v_prev, true);
  perform public.desk_audit(case when p_counted then 'match_counted' else 'match_uncounted' end, p_match_id,
                            jsonb_build_object('counted', m.counted),
                            jsonb_build_object('counted', p_counted, 'reason', v_reason));
end;
$$;
revoke all on function public.admin_set_match_counted(uuid, boolean, text) from public, anon;
grant execute on function public.admin_set_match_counted(uuid, boolean, text) to authenticated;
