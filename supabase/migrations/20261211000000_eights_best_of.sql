-- 8s: the lobby votes Best of 1 or Best of 3 before the mode (owner request, Dec 11, 2026).
--
-- * When the queue fills, the vote starts in the 'format' stage: Best of 1 or Best of 3, plus how
--   teams are made (Balanced / Random / Captains), 30 seconds (eights_vote_seconds), closing early
--   once all 8 have voted on both. Most votes wins; a tie or no votes → Best of 1.
-- * Best of 1: a second 30-second stage ('mode') opens: the mode vote as before (ties random, then a
--   random map from that mode's pool). Team votes stay open and can still change.
-- * Best of 3: no mode vote. The modes are fixed by series_slot in the CDL order Hardpoint →
--   Search & Destroy → Hijack (slots 1, 3, 2, like the playoff quarterfinals), each with a random map
--   from that mode's pool (a map isn't repeated when the pool allows). Stored in eights_matches.maps.
--   Reporting stays winner-only: the players report who won the series.
-- * If the three Bo3 modes don't all have an active map, the format stage is skipped (straight to
--   the mode vote); a Bo3 win that can no longer be built falls back to Best of 1.
-- * Rows written without vote_stage keep the old one-stage vote ('mode'), so older tests and any
--   match open during the deploy behave as before.

alter table public.eights_matches
  add column vote_stage text not null default 'mode' check (vote_stage in ('format', 'mode')),
  add column best_of smallint check (best_of in (1, 3)),
  add column maps jsonb not null default '[]'::jsonb;
comment on column public.eights_matches.maps is
  'Best of 3 lineup: [{number, mode_id, mode, map_id, map}], in play order. Empty for Best of 1 (mode_name/map_name).';

create table public.eights_format_votes (
  match_id uuid not null,
  user_id uuid not null,
  best_of smallint not null check (best_of in (1, 3)),
  created_at timestamptz not null default now(),
  primary key (match_id, user_id),
  foreign key (match_id, user_id) references public.eights_players (match_id, user_id) on delete cascade
);
alter table public.eights_format_votes enable row level security;
revoke all on public.eights_format_votes from anon, authenticated;

-- The Bo3 mode order as game_modes.series_slot numbers: Hardpoint, S&D, Hijack.
create function public.eights_bo3_slots()
returns smallint[] language sql immutable set search_path = ''
as $$ select array[1, 3, 2]::smallint[] $$;

-- The Bo3 modes in play order, only those that are active and have an active map.
create function public.eights_bo3_modes()
returns table (number integer, id uuid, name text)
language sql
stable
security definer
set search_path = ''
as $$
  select s.n::integer, gm.id, gm.name
    from unnest(public.eights_bo3_slots()) with ordinality as s(slot, n)
    join public.game_modes gm on gm.series_slot = s.slot and gm.active
   where exists (
     select 1 from public.map_modes mm join public.maps mp on mp.id = mm.map_id and mp.active
      where mm.mode_id = gm.id
   )
   order by s.n;
$$;

-- Best of 3 can be played: all three modes are there.
create function public.eights_bo3_available()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select count(*) = cardinality(public.eights_bo3_slots()) from public.eights_bo3_modes();
$$;

-- A Bo3 lineup: a random map for each mode, not repeating a map while the pool allows. Null if a
-- mode is missing.
create function public.eights_bo3_lineup()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_out jsonb := '[]'::jsonb;
  v_used uuid[] := '{}';
  v_mode record;
  v_map record;
begin
  if not public.eights_bo3_available() then
    return null;
  end if;
  for v_mode in select * from public.eights_bo3_modes() loop
    select mp.id, mp.name into v_map
      from public.map_modes mm join public.maps mp on mp.id = mm.map_id and mp.active
     where mm.mode_id = v_mode.id
     order by (mp.id = any (v_used)), random()
     limit 1;
    if not found then
      return null;
    end if;
    v_used := v_used || v_map.id;
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'number', v_mode.number, 'mode_id', v_mode.id, 'mode', v_mode.name, 'map_id', v_map.id, 'map', v_map.name));
  end loop;
  return v_out;
end;
$$;

-- Most votes wins; a tie or no votes → Best of 1.
create function public.eights_vote_format(p_match_id uuid)
returns smallint
language sql
stable
security definer
set search_path = ''
as $$
  with t as (
    select best_of, count(*) as n from public.eights_format_votes where match_id = p_match_id group by best_of
  ), top as (
    select best_of from t where n = (select max(n) from t)
  )
  select (case when (select count(*) from top) = 1 then (select best_of from top) else 1 end)::smallint;
$$;

-- All 8 have voted on everything the current stage asks for.
create or replace function public.eights_votes_complete(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select count(*) from public.eights_team_votes where match_id = p_match_id) >= 8
     and case (select vote_stage from public.eights_matches where id = p_match_id)
           when 'format' then (select count(*) from public.eights_format_votes where match_id = p_match_id) >= 8
           else (select count(*) from public.eights_votes where match_id = p_match_id) >= 8
         end;
$$;

-- Settles the current vote stage. Format stage: Best of 3 → teams + lineup (live, or drafting with
-- Captains); Best of 1 → the mode stage opens for another eights_vote_seconds(). Mode stage: the
-- winning mode (ties / no votes: random), a random map, then teams. Returns false if the match
-- isn't voting any more.
create or replace function public.eights_close_vote(p_match_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stage text;
  v_mode uuid;
  v_map uuid;
  v_method text;
  v_maps jsonb;
begin
  select vote_stage into v_stage from public.eights_matches where id = p_match_id and status = 'voting' for update;
  if not found then
    return false;
  end if;

  if v_stage = 'format' then
    if public.eights_vote_format(p_match_id) = 3 then
      v_maps := public.eights_bo3_lineup();
    end if;
    if v_maps is null then
      update public.eights_matches
         set vote_stage = 'mode', best_of = 1,
             vote_ends_at = now() + make_interval(secs => public.eights_vote_seconds())
       where id = p_match_id;
      return true;
    end if;
    v_method := public.eights_vote_method(p_match_id);
    perform public.eights_form_teams(p_match_id, v_method);
    update public.eights_matches m
       set status = case when v_method = 'captains' then 'drafting' else 'live' end,
           team_method = v_method, best_of = 3, maps = v_maps,
           mode_id = null, map_id = null, mode_name = null, map_name = null
     where m.id = p_match_id;
    return true;
  end if;

  with eligible as (select id from public.eights_vote_modes()),
  tally as (
    select e.id, count(v.user_id) as n
      from eligible e
      left join public.eights_votes v on v.match_id = p_match_id and v.mode_id = e.id
     group by e.id
  )
  select id into v_mode from tally where n = (select max(n) from tally) order by random() limit 1;

  if v_mode is not null then
    select mp.id into v_map
      from public.map_modes mm join public.maps mp on mp.id = mm.map_id and mp.active
     where mm.mode_id = v_mode
     order by random() limit 1;
  end if;

  v_method := public.eights_vote_method(p_match_id);
  perform public.eights_form_teams(p_match_id, v_method);

  update public.eights_matches m
     set status = case when v_method = 'captains' then 'drafting' else 'live' end,
         team_method = v_method,
         best_of = 1,
         mode_id = v_mode,
         map_id = v_map,
         mode_name = (select name from public.game_modes where id = v_mode),
         map_name = (select name from public.maps where id = v_map)
   where m.id = p_match_id;
  return true;
end;
$$;

-- Best of 1 or Best of 3 (format stage only). Returns { status: 'voted' | 'closed', match_status, vote_stage }.
create function public.eights_format_vote(p_user_id uuid, p_match_id uuid, p_best_of integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_stage text;
  v_ends timestamptz;
begin
  if p_best_of is null or p_best_of not in (1, 3) then
    raise exception 'Pick Best of 1 or Best of 3.' using errcode = 'P0001';
  end if;
  select status, vote_stage, vote_ends_at into v_status, v_stage, v_ends
    from public.eights_matches where id = p_match_id for update;
  if v_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_players where match_id = p_match_id and user_id = p_user_id) then
    raise exception 'Only the 8 players in this match can vote.' using errcode = 'P0001';
  end if;
  if v_status <> 'voting' or v_ends <= now() or v_stage <> 'format' then
    raise exception 'The Best of 1 / Best of 3 vote is over.' using errcode = 'P0001';
  end if;

  insert into public.eights_format_votes (match_id, user_id, best_of) values (p_match_id, p_user_id, p_best_of)
  on conflict (match_id, user_id) do update set best_of = excluded.best_of, created_at = now();

  if public.eights_votes_complete(p_match_id) then
    perform public.eights_close_vote(p_match_id);
    return (select jsonb_build_object('status', 'closed', 'match_status', status, 'vote_stage', vote_stage)
              from public.eights_matches where id = p_match_id);
  end if;
  return jsonb_build_object('status', 'voted', 'match_status', 'voting', 'vote_stage', 'format');
end;
$$;

-- Mode vote: only once Best of 1 has won (or the format stage was skipped).
create or replace function public.eights_vote(p_user_id uuid, p_match_id uuid, p_mode_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_stage text;
  v_ends timestamptz;
begin
  select status, vote_stage, vote_ends_at into v_status, v_stage, v_ends
    from public.eights_matches where id = p_match_id for update;
  if v_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_players where match_id = p_match_id and user_id = p_user_id) then
    raise exception 'Only the 8 players in this match can vote.' using errcode = 'P0001';
  end if;
  if v_status <> 'voting' or v_ends <= now() then
    raise exception 'Voting for this match is over.' using errcode = 'P0001';
  end if;
  if v_stage = 'format' then
    raise exception 'Vote Best of 1 or Best of 3 first. The mode vote opens if Best of 1 wins.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_vote_modes() where id = p_mode_id) then
    raise exception 'That mode isn''t in the 8s pool any more.' using errcode = 'P0001';
  end if;

  insert into public.eights_votes (match_id, user_id, mode_id) values (p_match_id, p_user_id, p_mode_id)
  on conflict (match_id, user_id) do update set mode_id = excluded.mode_id, created_at = now();

  if public.eights_votes_complete(p_match_id) then
    perform public.eights_close_vote(p_match_id);
    return jsonb_build_object('status', 'closed',
                              'match_status', (select status from public.eights_matches where id = p_match_id));
  end if;
  return jsonb_build_object('status', 'voted', 'match_status', 'voting');
end;
$$;

-- Joining: a full queue starts with the format vote when Best of 3 is possible.
create or replace function public.eights_join(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
  v_match uuid;
begin
  -- One queue: serialize joins so two people can't both start a match with the same players.
  perform pg_advisory_xact_lock(hashtext('eights_queue'));

  -- 8s is casual: any account with an Activision ID can play, staff-only included.
  if exists (
    select 1 from public.profiles p
     where p.id = p_user_id and p.banned_until is not null and p.banned_until > now()
  ) then
    raise exception 'You''re banned, so you can''t join 8s right now.' using errcode = 'P0001';
  end if;
  if not exists (
    select 1 from public.profiles p
     where p.id = p_user_id and p.activision_id is not null
  ) then
    raise exception 'Add your Activision ID on the site first (My profile).' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.eights_players ep join public.eights_matches m on m.id = ep.match_id
     where ep.user_id = p_user_id and m.status in ('voting', 'drafting', 'live')
  ) then
    raise exception 'You''re in an 8s match that hasn''t been reported yet. Report it first.' using errcode = 'P0001';
  end if;

  -- People who queued and walked away drop off after 2 hours.
  delete from public.eights_queue where joined_at < now() - interval '2 hours';

  insert into public.eights_queue (user_id) values (p_user_id) on conflict (user_id) do nothing;
  if not found then
    return jsonb_build_object('status', 'already', 'count', (select count(*) from public.eights_queue));
  end if;

  select count(*) into v_count from public.eights_queue;
  if v_count < 8 then
    return jsonb_build_object('status', 'queued', 'count', v_count);
  end if;

  insert into public.eights_matches (status, vote_ends_at, vote_stage)
  values ('voting', now() + make_interval(secs => public.eights_vote_seconds()),
          case when public.eights_bo3_available() then 'format' else 'mode' end)
  returning id into v_match;

  insert into public.eights_players (match_id, user_id)
  select v_match, user_id from public.eights_queue order by joined_at, user_id limit 8;

  delete from public.eights_queue q using public.eights_players ep
   where ep.match_id = v_match and ep.user_id = q.user_id;

  -- No mode has a map yet: skip the vote (Balanced teams, the players pick the mode).
  if not exists (select 1 from public.eights_vote_modes()) then
    perform public.eights_close_vote(v_match);
  end if;

  return jsonb_build_object('status', 'started', 'count', (select count(*) from public.eights_queue), 'match_id', v_match);
end;
$$;

-- Public /8s state: adds the format (best_of, vote_stage, the Bo3 maps) and the Bo3 mode order.
create or replace function public.eights_public_state()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with viewer as (select (select auth.uid()) is not null as signed_in),
  names as (
    select p.id,
           case when (select signed_in from viewer)
                then coalesce(p.discord_username, p.activision_id, 'Player')
                else coalesce(p.activision_id, 'Player') end as name
      from public.profiles p
  ),
  side as (
    select ep.match_id, ep.team,
           jsonb_agg(n.name order by n.name) as players,
           round(avg(coalesce(ep.rating_before, r.rating, public.eights_start_rating())))::integer as rating,
           round(avg(ep.rating_change))::integer as change
      from public.eights_players ep
      join names n on n.id = ep.user_id
      left join public.eights_ratings r on r.user_id = ep.user_id
     where ep.team is not null
     group by ep.match_id, ep.team
  ),
  pool as (
    select ep.match_id,
           jsonb_agg(jsonb_build_object('name', n.name, 'rating', coalesce(r.rating, public.eights_start_rating()))
                     order by coalesce(r.rating, public.eights_start_rating()) desc, n.name) as players
      from public.eights_players ep
      join names n on n.id = ep.user_id
      left join public.eights_ratings r on r.user_id = ep.user_id
     where ep.team is null
     group by ep.match_id
  )
  select jsonb_build_object(
    'queue_count', (select count(*) from public.eights_queue q where q.joined_at > now() - interval '2 hours'),
    'queue', case when (select signed_in from viewer) then coalesce((
        select jsonb_agg(n.name order by q.joined_at)
          from public.eights_queue q join names n on n.id = q.user_id
         where q.joined_at > now() - interval '2 hours'), '[]'::jsonb)
      else '[]'::jsonb end,
    'min_games', public.eights_min_games(),
    'bo3_modes', coalesce((select jsonb_agg(b.name order by b.number) from public.eights_bo3_modes() b), '[]'::jsonb),
    'live', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'number', m.number, 'status', m.status, 'mode', m.mode_name, 'map', m.map_name,
               'best_of', m.best_of, 'vote_stage', m.vote_stage,
               'maps', (select coalesce(jsonb_agg(jsonb_build_object('number', x->'number', 'mode', x->'mode', 'map', x->'map')
                                                 order by (x->>'number')::int), '[]'::jsonb)
                          from jsonb_array_elements(m.maps) x),
               'vote_ends_at', m.vote_ends_at, 'created_at', m.created_at, 'team_method', m.team_method,
               'picking', case when m.status = 'drafting' then public.eights_pick_team(m.pick_number) end,
               'pick_ends_at', m.pick_ends_at,
               'captain_a', (select name from names where id = m.captain_a),
               'captain_b', (select name from names where id = m.captain_b),
               'pool', coalesce(pl.players, '[]'::jsonb),
               'rating_a', a.rating, 'rating_b', b.rating,
               'team_a', coalesce(a.players, '[]'::jsonb), 'team_b', coalesce(b.players, '[]'::jsonb))
             order by m.created_at)
        from public.eights_matches m
        left join side a on a.match_id = m.id and a.team = 'a'
        left join side b on b.match_id = m.id and b.team = 'b'
        left join pool pl on pl.match_id = m.id
       where m.status in ('voting', 'drafting', 'live')), '[]'::jsonb),
    'recent', coalesce((
      select jsonb_agg(r order by r->>'resolved_at' desc)
        from (
          select jsonb_build_object(
                   'id', m.id, 'number', m.number, 'mode', m.mode_name, 'map', m.map_name, 'winner', m.winner,
                   'best_of', m.best_of,
                   'maps', (select coalesce(jsonb_agg(jsonb_build_object('number', x->'number', 'mode', x->'mode', 'map', x->'map')
                                                     order by (x->>'number')::int), '[]'::jsonb)
                              from jsonb_array_elements(m.maps) x),
                   'team_method', m.team_method,
                   'resolved_at', coalesce(m.resolved_at, m.created_at),
                   'rating_a', a.rating, 'rating_b', b.rating, 'change_a', a.change, 'change_b', b.change,
                   'team_a', coalesce(a.players, '[]'::jsonb), 'team_b', coalesce(b.players, '[]'::jsonb)) as r
            from public.eights_matches m
            left join side a on a.match_id = m.id and a.team = 'a'
            left join side b on b.match_id = m.id and b.team = 'b'
           where m.status = 'confirmed'
           order by coalesce(m.resolved_at, m.created_at) desc
           limit 10) t), '[]'::jsonb),
    'leaderboard', coalesce((
      select jsonb_agg(jsonb_build_object('user_id', l.user_id, 'name', n.name, 'wins', l.wins, 'losses', l.losses,
                                          'played', l.played, 'win_pct', l.win_pct, 'rating', l.rating,
                                          'ranked', l.ranked)
             order by l.ord)
        from public.eights_leaderboard(100)
             with ordinality as l(user_id, name, discord_id, wins, losses, played, win_pct, rating, ranked, ord)
        join names n on n.id = l.user_id), '[]'::jsonb)
  );
$$;

-- Grants: service role only (the bot), except the public state.
do $grants$
declare
  f text;
begin
  foreach f in array array[
    'public.eights_bo3_slots()', 'public.eights_bo3_modes()', 'public.eights_bo3_available()',
    'public.eights_bo3_lineup()', 'public.eights_vote_format(uuid)', 'public.eights_votes_complete(uuid)',
    'public.eights_close_vote(uuid)', 'public.eights_format_vote(uuid, uuid, integer)',
    'public.eights_vote(uuid, uuid, uuid)', 'public.eights_join(uuid)'
  ] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end
$grants$;
revoke execute on function public.eights_public_state() from public;
grant execute on function public.eights_public_state() to anon, authenticated;
