-- Step 7: captains report map scores only.
--
-- A captain's report is the series' maps (mode, map, home score, away score) and nothing else.
-- Player stats now come only from casters (step 8), so:
--   * submit_report_as(actor, ...) is the one implementation (service role: the bot); the site's
--     submit_report(...) wraps it with auth.uid(). Screenshots are optional (0 to 6 per map),
--     but any that are given must be uploaded to the reporting team's own folder. No player lines.
--   * apply_reports compares maps only. It never writes player_map_stats or player_stat
--     mismatches, and it upserts match_maps by map number instead of deleting them, so stats
--     a caster has already entered on a map survive a captain's (re)report. Maps beyond the
--     reported count are deleted.
--   * auto_confirm_reports: a lone report stands 24h after the match time, with or without
--     screenshots.
--   * report_submissions_guard keeps submitted_by when the service role writes (the bot).

-- ---------------------------------------------------------------------------
-- submit_report_as / submit_report
-- ---------------------------------------------------------------------------
create function public.submit_report_as(
  p_actor uuid,
  p_match_id uuid,
  p_report jsonb,
  p_source public.submission_source default 'site'
)
returns public.match_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_team uuid;
  v_maps jsonb := coalesce(p_report -> 'maps', 'null'::jsonb);
  v_n integer;
  v_map jsonb;
  v_i integer;
  v_hs integer;
  v_as integer;
  v_home_wins integer := 0;
  v_away_wins integer := 0;
  v_out_maps jsonb := '[]'::jsonb;
  v_paths text[] := '{}';
  v_map_paths text[];
  v_prefix text;
  v_path text;
  v_status public.match_status;
begin
  if p_actor is null then
    raise exception 'Sign in to report a match' using errcode = '42501';
  end if;

  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0001';
  end if;
  v_team := case
              when public.is_captain_of_for(p_actor, m.home_team_id) then m.home_team_id
              when public.is_captain_of_for(p_actor, m.away_team_id) then m.away_team_id
            end;
  if v_team is null then
    raise exception 'Only a captain or co-captain of either team can report this match' using errcode = '42501';
  end if;
  if m.status in ('confirmed', 'forfeit', 'cancelled') then
    raise exception 'This match is already settled; open a dispute instead' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.disputes d where d.match_id = p_match_id and d.status = 'open') then
    raise exception 'A dispute is open on this match. Admins will settle it; add a comment to the dispute instead.' using errcode = 'P0001';
  end if;
  if m.scheduled_at > now() then
    raise exception 'Reporting opens at the scheduled match time' using errcode = 'P0001';
  end if;

  if jsonb_typeof(v_maps) <> 'array' then
    raise exception 'The report has no maps' using errcode = 'P0001';
  end if;
  v_n := jsonb_array_length(v_maps);
  if v_n < 3 or v_n > 5 then
    raise exception 'A series is 3 to 5 maps' using errcode = 'P0001';
  end if;

  for v_i in 1 .. v_n loop
    v_map := v_maps -> (v_i - 1);

    -- Series maths: first to 3, nothing after it is decided, no ties.
    if v_home_wins = 3 or v_away_wins = 3 then
      raise exception 'Map % was played after the series was decided', v_i using errcode = 'P0001';
    end if;
    v_hs := public.report_int(v_map, 'home_score', format('Map %s home score', v_i), 100000);
    v_as := public.report_int(v_map, 'away_score', format('Map %s away score', v_i), 100000);
    if v_hs = v_as then
      raise exception 'Map % can''t end in a tie', v_i using errcode = 'P0001';
    end if;
    if v_hs > v_as then v_home_wins := v_home_wins + 1; else v_away_wins := v_away_wins + 1; end if;

    -- Mode and a map that is legal in it.
    if public.try_uuid(v_map ->> 'mode_id') is null
       or not exists (select 1 from public.game_modes where id = public.try_uuid(v_map ->> 'mode_id')) then
      raise exception 'Map %: choose a mode', v_i using errcode = 'P0001';
    end if;
    if not exists (
      select 1 from public.map_modes
       where map_id = public.try_uuid(v_map ->> 'map_id') and mode_id = (v_map ->> 'mode_id')::uuid
    ) then
      raise exception 'Map %: that map isn''t played in that mode', v_i using errcode = 'P0001';
    end if;

    -- Screenshots: optional, but each one must be uploaded to this team's folder.
    v_prefix := format('matches/%s/%s/map%s-', p_match_id, v_team, v_i);
    if jsonb_typeof(coalesce(v_map -> 'screenshots', '[]'::jsonb)) <> 'array' then
      raise exception 'Map %: screenshots must be a list', v_i using errcode = 'P0001';
    end if;
    select coalesce(array_agg(x), '{}') into v_map_paths
      from jsonb_array_elements_text(coalesce(v_map -> 'screenshots', '[]'::jsonb)) x;
    if cardinality(v_map_paths) > 6 then
      raise exception 'Map %: at most 6 screenshots', v_i using errcode = 'P0001';
    end if;
    foreach v_path in array v_map_paths loop
      if left(v_path, length(v_prefix)) <> v_prefix
         or not exists (select 1 from storage.objects o where o.bucket_id = 'screenshots' and o.name = v_path) then
        raise exception 'Map %: a screenshot didn''t upload, add it again or remove it', v_i using errcode = 'P0001';
      end if;
    end loop;
    v_paths := v_paths || v_map_paths;

    v_out_maps := v_out_maps || jsonb_build_object(
      'number', v_i, 'mode_id', v_map ->> 'mode_id', 'map_id', v_map ->> 'map_id',
      'home_score', v_hs, 'away_score', v_as
    );
  end loop;

  if v_home_wins < 3 and v_away_wins < 3 then
    raise exception 'The series isn''t finished: one team needs 3 map wins' using errcode = 'P0001';
  end if;

  insert into public.report_submissions (match_id, team_id, submitted_by, home_series, away_series, maps, player_stats, screenshot_paths, source)
  values (p_match_id, v_team, p_actor, v_home_wins, v_away_wins, v_out_maps, '[]'::jsonb, v_paths, p_source)
  on conflict (match_id, team_id) do update
     set submitted_by = excluded.submitted_by,
         submitted_at = now(),
         home_series = excluded.home_series,
         away_series = excluded.away_series,
         maps = excluded.maps,
         player_stats = '[]'::jsonb,
         screenshot_paths = excluded.screenshot_paths,
         source = excluded.source;

  select status into v_status from public.matches where id = p_match_id;
  return v_status;
end;
$$;

revoke execute on function public.submit_report_as(uuid, uuid, jsonb, public.submission_source) from public, anon, authenticated;
grant execute on function public.submit_report_as(uuid, uuid, jsonb, public.submission_source) to service_role;

create or replace function public.submit_report(p_match_id uuid, p_report jsonb, p_source public.submission_source default 'site')
returns public.match_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'Sign in to report a match' using errcode = '42501';
  end if;
  return public.submit_report_as(v_uid, p_match_id, p_report, p_source);
end;
$$;

-- ---------------------------------------------------------------------------
-- The service role (the bot) writes submitted_by itself.
-- ---------------------------------------------------------------------------
create or replace function public.report_submissions_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if public.is_internal() or public.can_staff_match(new.match_id) then
    return new;
  end if;
  new.submitted_by := coalesce((select auth.uid()), new.submitted_by);
  new.submitted_at := now();
  if exists (
    select 1 from public.matches m
     where m.id = new.match_id and m.status in ('confirmed', 'forfeit', 'cancelled')
  ) then
    raise exception 'This match is already settled; open a dispute instead' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.disputes d where d.match_id = new.match_id and d.status = 'open') then
    raise exception 'A dispute is open on this match. Admins will settle it; add a comment to the dispute instead.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- apply_reports: maps only.
-- ---------------------------------------------------------------------------
create or replace function public.apply_reports(
  p_match_id uuid,
  p_home public.report_submissions,
  p_away public.report_submissions,
  p_source public.result_source
)
returns public.match_status
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
  v_n integer;
  i integer;
  hm jsonb;
  am jsonb;
  v_mm uuid;
  v_equal boolean;
  v_map_bad boolean := false;
  f text;
  v_home integer;
  v_away integer;
  v_status public.match_status;
begin
  select * into m from public.matches where id = p_match_id;
  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);

  -- Map comparisons are rebuilt from scratch every time (idempotent).
  delete from public.stat_mismatches s
   using public.match_maps mm
   where mm.id = s.match_map_id and mm.match_id = p_match_id and s.kind = 'map_score';

  if p_home.id is null or p_away.id is null then
    -- Waiting for the other report. Maps already on the match (from an earlier comparison
    -- or a caster) stay until both reports are in.
    update public.matches
       set status = 'awaiting_reports', home_series = null, away_series = null,
           winner_team_id = null, confirmed_at = null, result_source = null
     where id = p_match_id;
    v_status := 'awaiting_reports';
  else
    v_n := greatest(jsonb_array_length(p_home.maps), jsonb_array_length(p_away.maps));
    for i in 1 .. v_n loop
      hm := p_home.maps -> (i - 1);
      am := p_away.maps -> (i - 1);
      v_equal := hm is not null and am is not null
             and hm -> 'home_score' = am -> 'home_score'
             and hm -> 'away_score' = am -> 'away_score';

      insert into public.match_maps (match_id, map_number, mode_id, map_id, home_score, away_score, winner_team_id)
      values (
        p_match_id, i,
        coalesce(hm ->> 'mode_id', am ->> 'mode_id')::uuid,
        coalesce(hm ->> 'map_id', am ->> 'map_id')::uuid,
        case when v_equal then (hm ->> 'home_score')::integer end,
        case when v_equal then (hm ->> 'away_score')::integer end,
        case when v_equal then
          case when (hm ->> 'home_score')::integer > (hm ->> 'away_score')::integer then m.home_team_id else m.away_team_id end
        end
      )
      on conflict (match_id, map_number) do update
         set mode_id = excluded.mode_id, map_id = excluded.map_id,
             home_score = excluded.home_score, away_score = excluded.away_score,
             winner_team_id = excluded.winner_team_id
      returning id into v_mm;

      if hm is null or am is null then
        insert into public.stat_mismatches (match_map_id, kind, field, home_value, away_value)
        values (v_mm, 'map_score', 'played',
                case when hm is null then 'not reported' else 'played' end,
                case when am is null then 'not reported' else 'played' end);
        v_map_bad := true;
      else
        if hm ->> 'mode_id' <> am ->> 'mode_id' then
          insert into public.stat_mismatches (match_map_id, kind, field, home_value, away_value)
          values (v_mm, 'map_score', 'mode',
                  (select name from public.game_modes where id = (hm ->> 'mode_id')::uuid),
                  (select name from public.game_modes where id = (am ->> 'mode_id')::uuid));
          v_map_bad := true;
        end if;
        if hm ->> 'map_id' <> am ->> 'map_id' then
          insert into public.stat_mismatches (match_map_id, kind, field, home_value, away_value)
          values (v_mm, 'map_score', 'map',
                  (select name from public.maps where id = (hm ->> 'map_id')::uuid),
                  (select name from public.maps where id = (am ->> 'map_id')::uuid));
          v_map_bad := true;
        end if;
        foreach f in array array['home_score', 'away_score'] loop
          if hm -> f <> am -> f then
            insert into public.stat_mismatches (match_map_id, kind, field, home_value, away_value)
            values (v_mm, 'map_score', f, hm ->> f, am ->> f);
            v_map_bad := true;
          end if;
        end loop;
      end if;
    end loop;

    delete from public.match_maps where match_id = p_match_id and map_number > v_n;

    if v_map_bad then
      update public.matches
         set status = 'disputed', home_series = null, away_series = null,
             winner_team_id = null, confirmed_at = null, result_source = null
       where id = p_match_id;
      v_status := 'disputed';
    else
      select count(*) filter (where winner_team_id = m.home_team_id), count(*) filter (where winner_team_id = m.away_team_id)
        into v_home, v_away
        from public.match_maps where match_id = p_match_id;
      update public.matches
         set status = 'confirmed', home_series = v_home, away_series = v_away,
             winner_team_id = case when v_home > v_away then m.home_team_id else m.away_team_id end,
             confirmed_at = now(), result_source = p_source
       where id = p_match_id;
      v_status := 'confirmed';
    end if;
  end if;

  perform set_config('hal.internal', v_prev_internal, true);
  perform set_config('hal.no_audit', v_prev_audit, true);
  return v_status;
end;
$$;

-- ---------------------------------------------------------------------------
-- 24-hour rule: a lone report stands, screenshots or not.
-- ---------------------------------------------------------------------------
create or replace function public.auto_confirm_reports()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  r public.report_submissions;
  v_count integer := 0;
  v_status public.match_status;
begin
  for m in
    select * from public.matches
     where status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')
       and scheduled_at < now() - interval '24 hours'
       and (select count(*) from public.report_submissions s where s.match_id = matches.id) = 1
     for update skip locked
  loop
    select * into r from public.report_submissions where match_id = m.id;
    v_status := public.apply_reports(m.id, r, r, 'single_report');
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    select null, 'system', 'update', 'matches', m.id::text,
           jsonb_build_object('status', m.status),
           jsonb_build_object('status', x.status, 'result_source', x.result_source,
                              'home_series', x.home_series, 'away_series', x.away_series,
                              'reason', '24-hour rule: only one team reported')
      from public.matches x where x.id = m.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
