-- Admin result override needs a reason (public audit log).
-- admin_set_result(match, maps) becomes admin_set_result(match, maps, reason): same rules as before
-- (best of 3, fixed modes, recusal, forfeit counts undone, open map mismatches settled), plus a
-- required reason. The per-row match / match_maps audit rows are replaced by one readable row,
-- action 'result_overridden', with the old and new series, the maps and the reason.

/** "250–100, 1–6, 5–6": a match's map scores in order (home first). Internal. */
create function public.result_maps_text(p_match_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select string_agg(mm.home_score || '–' || mm.away_score, ', ' order by mm.map_number)
    from public.match_maps mm
   where mm.match_id = p_match_id and mm.home_score is not null and mm.away_score is not null;
$$;
revoke all on function public.result_maps_text(uuid) from public, anon, authenticated;

drop function public.admin_set_result(uuid, jsonb);

create function public.admin_set_result(p_match_id uuid, p_maps jsonb, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_n integer := coalesce(jsonb_array_length(p_maps), 0);
  v_need integer := public.series_wins_needed();
  v_map jsonb;
  i integer;
  v_hs integer;
  v_as integer;
  v_slot uuid;
  v_h integer := 0;
  v_a integer := 0;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev text := coalesce(current_setting('hal.no_audit', true), '');
  v_old jsonb;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Give a reason. It goes in the public audit log.' using errcode = 'P0001';
  end if;
  if length(v_reason) > 500 then
    raise exception 'Keep the reason under 500 characters' using errcode = 'P0001';
  end if;
  v_old := jsonb_build_object('status', m.status, 'home_series', m.home_series, 'away_series', m.away_series,
                              'maps', public.result_maps_text(p_match_id));
  -- One readable audit row below replaces the per-row match / map changes.
  perform set_config('hal.no_audit', 'on', true);
  perform public.undo_forfeit_counts(m);
  if v_n < v_need or v_n > public.series_max_maps() then
    raise exception 'A series is % to % maps', v_need, public.series_max_maps() using errcode = 'P0001';
  end if;

  for i in 1 .. v_n loop
    v_map := p_maps -> (i - 1);
    if v_h = v_need or v_a = v_need then
      raise exception 'Map % was played after the series was decided', i using errcode = 'P0001';
    end if;
    v_hs := public.report_int(v_map, 'home_score', format('Map %s home score', i), 100000);
    v_as := public.report_int(v_map, 'away_score', format('Map %s away score', i), 100000);
    if v_hs = v_as then
      raise exception 'Map % can''t end in a tie', i using errcode = 'P0001';
    end if;
    if public.try_uuid(v_map ->> 'mode_id') is null or public.try_uuid(v_map ->> 'map_id') is null then
      raise exception 'Map %: choose a mode and map', i using errcode = 'P0001';
    end if;
    v_slot := public.series_mode_for(i);
    if v_slot is not null and v_slot <> (v_map ->> 'mode_id')::uuid then
      raise exception 'Map % is always %', i, (select name from public.game_modes where id = v_slot) using errcode = 'P0001';
    end if;
    if v_hs > v_as then v_h := v_h + 1; else v_a := v_a + 1; end if;

    insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id, stats_status)
    values (p_match_id, i, (v_map ->> 'mode_id')::uuid, (v_map ->> 'map_id')::uuid, v_hs, v_as,
            case when v_hs > v_as then m.home_team_id else m.away_team_id end, 'confirmed')
    on conflict (match_id, map_number) do update
       set mode_id = excluded.mode_id, map_id = excluded.map_id, home_score = excluded.home_score,
           away_score = excluded.away_score, winner_team_id = excluded.winner_team_id;
  end loop;
  if v_h < v_need and v_a < v_need then
    raise exception 'The series isn''t finished: one team needs % map wins', v_need using errcode = 'P0001';
  end if;
  delete from public.match_maps where match_id = p_match_id and map_number > v_n;

  -- Map-level mismatches are superseded by this result.
  update public.stat_mismatches s
     set resolved_value = 'set by admin result', resolved_by = (select auth.uid()), resolved_at = now()
    from public.match_maps mm
   where mm.id = s.match_map_id and mm.match_id = p_match_id and s.kind = 'map_score' and s.resolved_at is null;

  update public.matches
     set status = 'confirmed', home_series = v_h, away_series = v_a,
         winner_team_id = case when v_h > v_a then m.home_team_id else m.away_team_id end,
         forfeit_team_id = null, double_forfeit = false, time_tbd = false, confirmed_at = now(), result_source = 'admin'
   where id = p_match_id;
  perform set_config('hal.no_audit', v_prev, true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, 'result_overridden', 'matches', p_match_id::text,
          v_old,
          jsonb_build_object('home_series', v_h, 'away_series', v_a, 'maps', public.result_maps_text(p_match_id), 'reason', v_reason));
end;
$$;
revoke all on function public.admin_set_result(uuid, jsonb, text) from public, anon;
grant execute on function public.admin_set_result(uuid, jsonb, text) to authenticated;

create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_action = 'result_overridden' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' overrode the result of ' || public.audit_row_label('matches', p_row_id, null) || ': '
      || case when p_old ->> 'home_series' is null or p_old ->> 'status' not in ('confirmed', 'forfeit', 'disputed')
              then 'no result'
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
