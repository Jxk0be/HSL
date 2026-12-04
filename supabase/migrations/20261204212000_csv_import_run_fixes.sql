-- import_run: cast result_source to its enum; double_forfeit is false when there's no forfeit.
/** Does the work; import_apply wraps it (rollback for a dry run). Payload: see docs/IMPORT.md. */
create or replace function public.import_run(p jsonb, p_batch_id uuid)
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
            v_winner, v_loser, coalesce(r ->> 'forfeit' = 'both', false),
            (r ->> 'confirmed_at')::timestamptz,
            (case when r ->> 'forfeit' is null then 'admin' else 'forfeit' end)::public.result_source)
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
