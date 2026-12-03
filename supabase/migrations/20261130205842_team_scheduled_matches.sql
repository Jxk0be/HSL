-- Team-scheduled matches (owner, Nov 30 2026). Replaces fixed match nights for the regular season.
--  * The schedule only fixes each week's pairings. A team-scheduled match has time_tbd = true and a
--    deadline, play_by (Sunday 7:00 PM ET of its league week, season setting play_by_time); until
--    the teams agree, scheduled_at holds the deadline as a placeholder.
--  * Monday 12:00 AM ET the bot opens a shared channel per matchup. A captain or co-captain proposes
--    a time (/schedule or the match page), the other team's captain or co-captain accepts. A new
--    proposal replaces one still waiting. Times: at least 1 hour away, inside the match's league
--    week, by the deadline, and at least 2 hours from either team's other agreed matches.
--  * No time agreed by the deadline: if only one team proposed a time by 24 hours before the
--    deadline, the other team forfeits; otherwise both do (double forfeit: a 0-3 loss for each,
--    and each counts toward the 2-forfeit limit in 12.2).
--  * Fixed-time matches (play_by null: preseason, admin-set playoff times) work as before.

-- ---- Schema ---------------------------------------------------------------------------------
alter table public.seasons
  add column team_scheduling boolean not null default true,
  add column play_by_time time not null default '19:00';

alter table public.matches
  add column time_tbd boolean not null default false,
  add column play_by timestamptz,
  add column double_forfeit boolean not null default false;
alter table public.matches
  add constraint matches_time_tbd_check check (not time_tbd or play_by is not null),
  add constraint matches_double_forfeit_check check (not double_forfeit or (status = 'forfeit' and forfeit_team_id is null));
create index matches_play_by_idx on public.matches (play_by) where time_tbd;

create table public.match_time_proposals (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,      -- the proposing team
  proposed_by uuid not null references public.profiles (id) on delete cascade,
  proposed_at timestamptz not null,
  status public.reschedule_status not null default 'pending',
  responded_by uuid references public.profiles (id) on delete set null,
  responded_at timestamptz,
  discord_channel_id text,
  discord_message_id text,
  created_at timestamptz not null default now()
);
create unique index match_time_proposals_one_pending on public.match_time_proposals (match_id) where status = 'pending';
create index match_time_proposals_match_idx on public.match_time_proposals (match_id);
create index match_time_proposals_team_idx on public.match_time_proposals (team_id);
create index match_time_proposals_proposed_by_idx on public.match_time_proposals (proposed_by);
create index match_time_proposals_responded_by_idx on public.match_time_proposals (responded_by);

alter table public.match_time_proposals enable row level security;
revoke insert, update, delete, truncate on public.match_time_proposals from anon, authenticated;
create policy "match time proposals are public" on public.match_time_proposals
  for select to anon, authenticated using (true);

-- ---- Week helpers ------------------------------------------------------------------------------
/** Monday 12:00 AM (league time) of a league week; week 1 is the week of seasons.starts_on. */
create or replace function public.league_week_start(p_season_id uuid, p_week integer)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select ((date_trunc('week', s.starts_on::timestamp)::date + (p_week - 1) * 7)::timestamp) at time zone s.timezone
    from public.seasons s
   where s.id = p_season_id and s.starts_on is not null;
$$;

/** The deadline for a team-scheduled match: Sunday of its league week at seasons.play_by_time. */
create or replace function public.league_play_by(p_season_id uuid, p_week integer)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
  select ((date_trunc('week', s.starts_on::timestamp)::date + (p_week - 1) * 7 + 6) + s.play_by_time) at time zone s.timezone
    from public.seasons s
   where s.id = p_season_id and s.starts_on is not null;
$$;

/** Why a team-scheduled match can't be set to p_at (null when it can). */
create or replace function public.match_time_problem(p_match_id uuid, p_at timestamptz, p_min_lead interval default interval '1 hour')
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_tz text;
  v_start timestamptz;
  v_clash record;
begin
  select * into m from public.matches where id = p_match_id;
  if not found then
    return 'Match not found.';
  end if;
  select coalesce(timezone, 'America/New_York') into v_tz from public.seasons where id = m.season_id;
  if m.play_by is null then
    return 'This match has a fixed time. Ask the other team with a reschedule request instead.';
  end if;
  if m.status <> 'scheduled' then
    return 'This match has started or finished, so its time can''t change.';
  end if;
  if not m.time_tbd and m.scheduled_at < now() + interval '1 hour' then
    return 'The match starts within an hour, so its time can''t change now.';
  end if;
  if p_at < now() + p_min_lead then
    return case when p_min_lead >= interval '1 hour' then 'Pick a time at least 1 hour from now.'
                else 'That time has passed or is too close now. Propose a new one.' end;
  end if;
  v_start := public.league_week_start(m.season_id, m.week);
  if v_start is not null and p_at < v_start then
    return format('This is a week %s match. Pick a time from %s ET on.', m.week,
                  to_char(v_start at time zone v_tz, 'Dy Mon FMDD'));
  end if;
  if p_at > m.play_by then
    return format('The match has to start by %s ET.', to_char(m.play_by at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  -- Each team needs 2 hours between its own matches.
  select x.scheduled_at, h.tag as home_tag, a.tag as away_tag into v_clash
    from public.matches x
    join public.teams h on h.id = x.home_team_id
    join public.teams a on a.id = x.away_team_id
   where x.id <> m.id
     and x.status <> 'cancelled'
     and not x.time_tbd
     and (x.home_team_id in (m.home_team_id, m.away_team_id) or x.away_team_id in (m.home_team_id, m.away_team_id))
     and x.scheduled_at > p_at - interval '2 hours'
     and x.scheduled_at < p_at + interval '2 hours'
   order by x.scheduled_at
   limit 1;
  if found then
    return format('That''s within 2 hours of %s vs %s at %s ET. Leave at least 2 hours between a team''s matches.',
                  v_clash.home_tag, v_clash.away_tag, to_char(v_clash.scheduled_at at time zone v_tz, 'Dy Mon FMDD, FMHH12:MI AM'));
  end if;
  return null;
end;
$$;

-- ---- Proposals -------------------------------------------------------------------------------
create or replace function public.match_propose_time_as(p_actor uuid, p_match_id uuid, p_at timestamptz)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_team uuid;
  v_problem text;
  v_old uuid[];
  v_x uuid;
  v_id uuid;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  v_team := case
    when public.is_captain_of_for(p_actor, m.home_team_id) then m.home_team_id
    when public.is_captain_of_for(p_actor, m.away_team_id) then m.away_team_id
  end;
  if v_team is null then
    raise exception 'Only the captains and co-captains of these two teams can propose a time' using errcode = '42501';
  end if;
  p_at := date_trunc('minute', p_at);
  if not m.time_tbd and m.scheduled_at = p_at then
    raise exception 'That''s already the match time.' using errcode = 'P0001';
  end if;
  v_problem := public.match_time_problem(p_match_id, p_at);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;

  -- A new time replaces one still waiting: your own is withdrawn, the other team's counts as declined.
  with u as (
    update public.match_time_proposals
       set status = case when team_id = v_team then 'cancelled' else 'declined' end::public.reschedule_status,
           responded_by = p_actor, responded_at = now()
     where match_id = p_match_id and status = 'pending'
    returning id
  )
  select array_agg(id) into v_old from u;
  foreach v_x in array coalesce(v_old, '{}') loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'quiet', true));
  end loop;

  insert into public.match_time_proposals (match_id, team_id, proposed_by, proposed_at)
  values (p_match_id, v_team, p_actor, p_at)
  returning id into v_id;
  perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'proposed', 'proposal_id', v_id));
  return v_id;
end;
$$;

create or replace function public.match_respond_time_as(p_actor uuid, p_proposal_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.match_time_proposals;
  m public.matches;
  v_other uuid;
  v_problem text;
begin
  select * into p from public.match_time_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'Proposal not found' using errcode = 'P0002';
  end if;
  select * into m from public.matches where id = p.match_id for update;
  v_other := case when p.team_id = m.home_team_id then m.away_team_id else m.home_team_id end;
  if not public.is_captain_of_for(p_actor, v_other) then
    if public.is_captain_of_for(p_actor, p.team_id) then
      raise exception 'The other team''s captain or co-captain has to answer. You can withdraw your proposal instead.' using errcode = '42501';
    end if;
    raise exception 'Only the other team''s captain or co-captain can answer' using errcode = '42501';
  end if;
  if p.status <> 'pending' then
    raise exception 'This proposal was already answered or withdrawn.' using errcode = 'P0001';
  end if;

  if p_accept then
    -- One accept at a time, so a team can't end up with two matches inside 2 hours.
    perform pg_advisory_xact_lock(hashtext('bil.match_time'));
    v_problem := public.match_time_problem(m.id, p.proposed_at, interval '15 minutes');
    if v_problem is not null then
      raise exception '% Decline this one and propose another.', v_problem using errcode = 'P0001';
    end if;
    update public.matches set scheduled_at = p.proposed_at, time_tbd = false where id = m.id;
  end if;

  update public.match_time_proposals
     set status = case when p_accept then 'accepted' else 'declined' end::public.reschedule_status,
         responded_by = p_actor, responded_at = now()
   where id = p_proposal_id;
  perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', p_proposal_id));
end;
$$;

create or replace function public.match_cancel_time_as(p_actor uuid, p_proposal_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.match_time_proposals;
begin
  select * into p from public.match_time_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'Proposal not found' using errcode = 'P0002';
  end if;
  if not public.is_captain_of_for(p_actor, p.team_id) then
    raise exception 'Only the team that proposed the time can withdraw it' using errcode = '42501';
  end if;
  if p.status <> 'pending' then
    raise exception 'This proposal was already answered or withdrawn.' using errcode = 'P0001';
  end if;
  update public.match_time_proposals set status = 'cancelled', responded_by = p_actor, responded_at = now() where id = p_proposal_id;
  perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', p_proposal_id, 'quiet', true));
end;
$$;

create or replace function public.match_propose_time(p_match_id uuid, p_at timestamptz)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  return public.match_propose_time_as((select auth.uid()), p_match_id, p_at);
end;
$$;

create or replace function public.match_respond_time(p_proposal_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform public.match_respond_time_as((select auth.uid()), p_proposal_id, p_accept);
end;
$$;

create or replace function public.match_cancel_time(p_proposal_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  perform public.match_cancel_time_as((select auth.uid()), p_proposal_id);
end;
$$;

/** A captain's team-scheduled matches that can still get or change a time (the /schedule autocomplete). */
create or replace function public.schedulable_matches_for(p_actor uuid)
returns table (match_id uuid, week smallint, stage public.match_stage, play_by timestamptz, scheduled_at timestamptz,
               time_tbd boolean, team_id uuid, opponent_tag text, opponent_name text, discord_match_channel_id text)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, m.week, m.stage, m.play_by, m.scheduled_at, m.time_tbd, t.id,
         o.tag, o.name, m.discord_match_channel_id
    from public.teams t
    join public.matches m on t.id in (m.home_team_id, m.away_team_id)
    join public.teams o on o.id = case when m.home_team_id = t.id then m.away_team_id else m.home_team_id end
   where public.is_captain_of_for(p_actor, t.id)
     and m.play_by is not null
     and m.status = 'scheduled'
     and m.play_by > now()
     and (m.time_tbd or m.scheduled_at > now() + interval '1 hour')
   order by m.play_by, m.id
   limit 25;
$$;

-- ---- Deadlines -------------------------------------------------------------------------------
/**
 * pg_cron (every 5 minutes): expires proposals whose time is too close to accept, then forfeits
 * team-scheduled matches with no agreed time once their deadline passes. A team "tried" if it
 * proposed any time at least 24 hours before the deadline; if only one team tried, the other
 * forfeits, otherwise both do.
 */
create or replace function public.enforce_match_deadlines()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  m public.matches;
  v_ids uuid[];
  v_x uuid;
  v_home boolean;
  v_away boolean;
  v_loser uuid;
  v_n integer := 0;
begin
  with u as (
    update public.match_time_proposals
       set status = 'expired', responded_at = now()
     where status = 'pending' and proposed_at < now() + interval '15 minutes'
    returning id
  )
  select array_agg(id) into v_ids from u;
  foreach v_x in array coalesce(v_ids, '{}') loop
    perform public.enqueue_notification('match_time_proposal', jsonb_build_object('event', 'answered', 'proposal_id', v_x, 'quiet', true));
  end loop;

  for m in
    select * from public.matches
     where time_tbd and status = 'scheduled' and play_by <= now()
     for update skip locked
  loop
    v_home := exists (select 1 from public.match_time_proposals p
                       where p.match_id = m.id and p.team_id = m.home_team_id and p.created_at <= m.play_by - interval '24 hours');
    v_away := exists (select 1 from public.match_time_proposals p
                       where p.match_id = m.id and p.team_id = m.away_team_id and p.created_at <= m.play_by - interval '24 hours');
    v_loser := case when v_home and not v_away then m.away_team_id
                    when v_away and not v_home then m.home_team_id end;

    perform set_config('hal.no_audit', 'on', true);
    perform set_config('hal.internal', 'on', true);
    update public.matches
       set status = 'forfeit', forfeit_team_id = v_loser, double_forfeit = v_loser is null,
           winner_team_id = case when v_loser is null then null
                                 when v_loser = m.home_team_id then m.away_team_id else m.home_team_id end,
           home_series = null, away_series = null, confirmed_at = now(), result_source = 'forfeit'
     where id = m.id;
    if m.stage <> 'preseason' then
      update public.teams set forfeit_count = forfeit_count + 1
       where id in (m.home_team_id, m.away_team_id) and (v_loser is null or id = v_loser);
    end if;
    perform set_config('hal.internal', '', true);
    perform set_config('hal.no_audit', '', true);

    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (null, 'system', 'update', 'matches', m.id::text,
            jsonb_build_object('status', m.status),
            jsonb_build_object('status', 'forfeit', 'forfeit_team_id', v_loser, 'double_forfeit', v_loser is null,
                               'reason', case when v_loser is null
                                              then 'No match time agreed by the deadline: both teams forfeit (rule 6.6)'
                                              else 'No match time agreed by the deadline: the team that never proposed a time forfeits (rule 6.6)' end));
    perform public.enqueue_notification('match_unplayed', jsonb_build_object('match_id', m.id));
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;

-- ---- Guards ----------------------------------------------------------------------------------
/** No check-in or report on a team-scheduled match until the teams have agreed on its time. */
create or replace function public.match_time_agreed_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.matches m where m.id = new.match_id and m.time_tbd) then
    raise exception 'The two teams haven''t agreed on a time for this match yet' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger checkins_time_agreed before insert on public.checkins
  for each row execute function public.match_time_agreed_guard();
create trigger report_submissions_time_agreed before insert on public.report_submissions
  for each row execute function public.match_time_agreed_guard();

/** Team-scheduled matches move by proposing a new time, not with reschedule requests. */
create or replace function public.reschedule_team_scheduled_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.matches m where m.id = new.match_id and m.play_by is not null) then
    raise exception 'The two teams set this match''s time. Propose a new time with /schedule or on the match page.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
create trigger reschedule_requests_team_scheduled before insert on public.reschedule_requests
  for each row execute function public.reschedule_team_scheduled_guard();

/** Staff setting a time by hand on a team-scheduled match: the time is now agreed. */
create or replace function public.matches_time_set()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.time_tbd and new.time_tbd and new.scheduled_at is distinct from old.scheduled_at then
    new.time_tbd := false;
  end if;
  return new;
end;
$$;
create trigger matches_time_set before update of scheduled_at on public.matches
  for each row execute function public.matches_time_set();

-- ---- Schedule creation -----------------------------------------------------------------------
create or replace function public.create_matches(p_season_id uuid, p_matches jsonb, p_replace boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_count int := 0;
  v_m jsonb;
  v_keys jsonb;
  v_blocked int;
  v_play_by timestamptz;
begin
  if not public.is_admin() then
    raise exception 'Only league staff can create the schedule' using errcode = '42501';
  end if;
  if not exists (select 1 from public.seasons where id = p_season_id) then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  if jsonb_typeof(p_matches) <> 'array' or jsonb_array_length(p_matches) = 0 then
    raise exception 'No matches to save' using errcode = 'P0001';
  end if;

  -- The (division, stage, round) groups being written.
  select coalesce(jsonb_agg(distinct jsonb_build_object(
           'division_id', m ->> 'division_id',
           'stage', coalesce(m ->> 'stage', 'regular'),
           'playoff_round', m ->> 'playoff_round')), '[]'::jsonb)
    into v_keys
    from jsonb_array_elements(p_matches) m;

  -- Existing matches in those groups.
  select count(*) into v_blocked
    from public.matches x
    join jsonb_array_elements(v_keys) k
      on x.division_id is not distinct from (k ->> 'division_id')::uuid
     and x.stage::text = k ->> 'stage'
     and x.playoff_round is not distinct from (k ->> 'playoff_round')::smallint
   where x.season_id = p_season_id
     and (not p_replace or x.status not in ('scheduled', 'cancelled'));
  if v_blocked > 0 then
    if p_replace then
      raise exception 'Some of these matches have already started or finished, so the schedule can''t be replaced'
        using errcode = 'P0001';
    end if;
    raise exception 'A schedule already exists for this division. Use Replace to overwrite it.' using errcode = 'P0001';
  end if;

  if p_replace then
    delete from public.matches x
     using jsonb_array_elements(v_keys) k
     where x.season_id = p_season_id
       and x.division_id is not distinct from (k ->> 'division_id')::uuid
       and x.stage::text = k ->> 'stage'
       and x.playoff_round is not distinct from (k ->> 'playoff_round')::smallint;
  end if;

  for v_m in select * from jsonb_array_elements(p_matches) loop
    if not exists (
      select 1 from public.teams t
       where t.id in ((v_m ->> 'home_team_id')::uuid, (v_m ->> 'away_team_id')::uuid)
         and t.season_id = p_season_id and t.status = 'approved'
      having count(*) = 2
    ) then
      raise exception 'Every match needs two different approved teams from this season' using errcode = 'P0001';
    end if;
    -- Team-scheduled: no time yet; the deadline stands in for it until the teams agree.
    v_play_by := (v_m ->> 'play_by')::timestamptz;
    insert into public.matches (season_id, division_id, week, stage, playoff_round, home_team_id, away_team_id,
                                default_at, scheduled_at, time_tbd, play_by)
    values (
      p_season_id,
      (v_m ->> 'division_id')::uuid,
      (v_m ->> 'week')::smallint,
      coalesce(v_m ->> 'stage', 'regular')::public.match_stage,
      (v_m ->> 'playoff_round')::smallint,
      (v_m ->> 'home_team_id')::uuid,
      (v_m ->> 'away_team_id')::uuid,
      coalesce(v_play_by, (v_m ->> 'default_at')::timestamptz),
      coalesce(v_play_by, (v_m ->> 'default_at')::timestamptz),
      v_play_by is not null,
      v_play_by
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$function$;

-- ---- Double forfeits in results and admin tools ------------------------------------------------
create or replace view public.match_results_v with (security_invoker = true) as
 select m.id as match_id,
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
    case
      when m.status = 'forfeit'::public.match_status then (not m.double_forfeit and m.forfeit_team_id <> s.team_id)
      else m.winner_team_id = s.team_id
    end as won,
    case
      when m.status = 'forfeit'::public.match_status then
        case when m.double_forfeit or m.forfeit_team_id = s.team_id then 0 else 3 end
      when s.is_home then coalesce(m.home_series::integer, 0)
      else coalesce(m.away_series::integer, 0)
    end as maps_won,
    case
      when m.status = 'forfeit'::public.match_status then
        case when m.double_forfeit or m.forfeit_team_id = s.team_id then 3 else 0 end
      when s.is_home then coalesce(m.away_series::integer, 0)
      else coalesce(m.home_series::integer, 0)
    end as maps_lost,
    coalesce((select case when s.is_home then mm.home_score - mm.away_score else mm.away_score - mm.home_score end
                from public.match_maps mm
               where mm.match_id = m.id and mm.home_score is not null and mm.away_score is not null
               order by mm.map_number desc
               limit 1), 0) as deciding_diff
   from public.matches m
   cross join lateral (values (m.home_team_id, m.away_team_id, true), (m.away_team_id, m.home_team_id, false)) s(team_id, opponent_id, is_home)
  where (m.status = 'confirmed'::public.match_status and m.winner_team_id is not null)
     or (m.status = 'forfeit'::public.match_status and (m.forfeit_team_id is not null or m.double_forfeit));

/** Undo a match's forfeit counts (single or double). */
create or replace function public.undo_forfeit_counts(m public.matches)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if m.stage = 'preseason' or m.status <> 'forfeit' then
    return;
  end if;
  update public.teams set forfeit_count = greatest(forfeit_count - 1, 0)
   where (m.double_forfeit and id in (m.home_team_id, m.away_team_id))
      or (not m.double_forfeit and id = m.forfeit_team_id);
end;
$$;

create or replace function public.admin_forfeit(p_match_id uuid, p_forfeit_team_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  m public.matches;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  if p_forfeit_team_id not in (m.home_team_id, m.away_team_id) then
    raise exception 'Choose one of the two teams' using errcode = 'P0001';
  end if;
  perform public.undo_forfeit_counts(m);
  if m.stage <> 'preseason' then
    update public.teams set forfeit_count = forfeit_count + 1 where id = p_forfeit_team_id;
  end if;
  update public.matches
     set status = 'forfeit', forfeit_team_id = p_forfeit_team_id, double_forfeit = false, time_tbd = false,
         winner_team_id = case when p_forfeit_team_id = m.home_team_id then m.away_team_id else m.home_team_id end,
         home_series = null, away_series = null, confirmed_at = now(), result_source = 'forfeit'
   where id = p_match_id;
end;
$function$;

create or replace function public.admin_clear_result(p_match_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  m public.matches;
begin
  select * into m from public.matches where id = p_match_id for update;
  if not found then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(p_match_id) then
    raise exception 'Recused: your team is involved in this match' using errcode = '42501';
  end if;
  perform public.undo_forfeit_counts(m);
  update public.matches
     set status = case when scheduled_at > now() then 'scheduled'::public.match_status else 'awaiting_reports'::public.match_status end,
         home_series = null, away_series = null, winner_team_id = null, forfeit_team_id = null, double_forfeit = false,
         confirmed_at = null, result_source = null
   where id = p_match_id;
  delete from public.match_maps where match_id = p_match_id;
  delete from public.report_submissions where match_id = p_match_id;
end;
$function$;

do $$
declare
  v text;
  v_new text;
begin
  -- admin_set_result over a forfeit: undo its forfeit counts and clear the double flag.
  v := pg_get_functiondef('public.admin_set_result'::regproc);
  v_new := replace(v, E'  if v_n < 3 or v_n > 5 then\n',
                      E'  perform public.undo_forfeit_counts(m);\n  if v_n < 3 or v_n > 5 then\n');
  v_new := replace(v_new, 'forfeit_team_id = null, confirmed_at = now(), result_source = ''admin''',
                          'forfeit_team_id = null, double_forfeit = false, time_tbd = false, confirmed_at = now(), result_source = ''admin''');
  if v_new = v or v_new not like '%undo_forfeit_counts%' or v_new not like '%double_forfeit = false%' then
    raise exception 'admin_set_result patch did not apply';
  end if;
  execute v_new;
end $$;

-- ---- Grants ----------------------------------------------------------------------------------
revoke all on function public.league_week_start(uuid, integer) from public, anon, authenticated;
revoke all on function public.league_play_by(uuid, integer) from public, anon, authenticated;
revoke all on function public.match_time_problem(uuid, timestamptz, interval) from public, anon, authenticated;
revoke all on function public.match_propose_time_as(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function public.match_respond_time_as(uuid, uuid, boolean) from public, anon, authenticated;
revoke all on function public.match_cancel_time_as(uuid, uuid) from public, anon, authenticated;
revoke all on function public.schedulable_matches_for(uuid) from public, anon, authenticated;
revoke all on function public.enforce_match_deadlines() from public, anon, authenticated;
revoke all on function public.match_time_agreed_guard() from public, anon, authenticated;
revoke all on function public.reschedule_team_scheduled_guard() from public, anon, authenticated;
revoke all on function public.matches_time_set() from public, anon, authenticated;
revoke all on function public.undo_forfeit_counts(public.matches) from public, anon, authenticated;
grant execute on function public.league_week_start(uuid, integer) to authenticated, service_role;
grant execute on function public.league_play_by(uuid, integer) to authenticated, service_role;
grant execute on function public.match_time_problem(uuid, timestamptz, interval) to service_role;
grant execute on function public.match_propose_time_as(uuid, uuid, timestamptz) to service_role;
grant execute on function public.match_respond_time_as(uuid, uuid, boolean) to service_role;
grant execute on function public.match_cancel_time_as(uuid, uuid) to service_role;
grant execute on function public.schedulable_matches_for(uuid) to service_role;
grant execute on function public.enforce_match_deadlines() to service_role;

revoke all on function public.match_propose_time(uuid, timestamptz) from public, anon;
revoke all on function public.match_respond_time(uuid, boolean) from public, anon;
revoke all on function public.match_cancel_time(uuid) from public, anon;
grant execute on function public.match_propose_time(uuid, timestamptz) to authenticated;
grant execute on function public.match_respond_time(uuid, boolean) to authenticated;
grant execute on function public.match_cancel_time(uuid) to authenticated;

select cron.schedule('bil-match-deadlines', '*/5 * * * *', 'select public.enforce_match_deadlines()');
