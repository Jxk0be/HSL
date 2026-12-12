-- Admin and Staff can take an unclaimed imported player off a team's roster. Unclaimed players hold
-- their roster spot (imported_spots), so a team with imports who never sign in is "full" and can't
-- add anyone. The player and their stats stay; if they sign in and are linked later, they get their
-- stats but not a roster spot.

create function public.admin_remove_imported_player(p_imported_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  ip public.imported_players;
  v_team text;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  select * into ip from public.imported_players where id = p_imported_id for update;
  if not found then
    raise exception 'Imported player not found' using errcode = 'P0001';
  end if;
  if ip.team_id is not null and not public.can_staff_team(ip.team_id) then
    raise exception 'Recused: you''re on this player''s team' using errcode = '42501';
  end if;
  if ip.user_id is not null then
    raise exception 'This player is linked to an account: remove them from the roster instead' using errcode = 'P0001';
  end if;
  if ip.team_id is null then
    raise exception 'This player isn''t on a roster' using errcode = 'P0001';
  end if;
  select t.name into v_team from public.teams t where t.id = ip.team_id;

  perform set_config('hal.no_audit', 'on', true);
  update public.imported_players
     set team_id = null, role = null, is_captain = false,
         note = left(concat_ws(' · ', ip.note, 'Removed from the roster of ' || v_team), 500)
   where id = ip.id;
  perform set_config('hal.no_audit', '', true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'imported_player_removed', 'imported_players', ip.id::text,
          jsonb_build_object('name', ip.name, 'team', v_team, 'team_id', ip.team_id, 'role', ip.role), null);
end;
$$;
revoke all on function public.admin_remove_imported_player(uuid) from public, anon;
grant execute on function public.admin_remove_imported_player(uuid) to authenticated;

-- Same audit lines as before, plus 'imported_player_removed'.
CREATE OR REPLACE FUNCTION public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select case
    when p_action in ('integrity_cleared', 'integrity_restricted', 'integrity_lifted') then
      public.role_label(coalesce(p_actor_role, 'integrity')) || ' ' || coalesce(p_actor_name, 'unknown') || ' '
      || case p_action
           when 'integrity_cleared' then 'reviewed ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player') || ': no action'
           when 'integrity_restricted' then 'restricted ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || ' from ' || coalesce((select s.name from public.seasons s where s.id::text = p_new ->> 'season_id'), 'the season')
             || coalesce(' and took them off ' || (select t.name from public.teams t where t.id::text = p_new ->> 'team_id'), '')
             || ' pending an Admin review of their placement'
           else 'lifted the integrity restriction on ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
             || coalesce(' and placed them in the ' || (p_new ->> 'division') || ' division', '')
         end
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
    when p_action = 'imported_player_removed' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' removed imported player ' || coalesce(p_old ->> 'name', '?')
      || ' from the roster of ' || coalesce(p_old ->> 'team', 'a team')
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
