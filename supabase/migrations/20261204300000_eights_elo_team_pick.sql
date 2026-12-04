-- 8s rework: an Elo rating per player, a win % leaderboard, and a vote on how teams are made.
--
-- * Reporting stays winner-only (eights_report: 2 agreeing reports per team confirm, any
--   disagreement → disputed). No kills or deaths.
-- * Elo: every player starts at 1000. A team's rating is the average of its 4 players. After a
--   confirmed match each player moves by round(K × (result − expected)), expected from the two team
--   averages; K = 48 for a player's first 10 rated games, 32 after, so teammates past their first 10
--   games get the same change. Only confirmed matches count (canceled ones never do). Ratings are a
--   replay of confirmed matches in the order they were first confirmed (eights_matches.rated_at):
--   a new confirm is applied on top; when staff overturn or cancel a rated match (eights_resolve),
--   every rating is recomputed from history, so later matches stay right too.
-- * Leaderboard: by win %, with W–L and Elo; 5 confirmed games to be ranked (the rest are returned
--   with ranked = false for a "Not ranked yet" list).
-- * Team pick: when the queue fills, players have no team yet. In the same 2-minute vote as the mode
--   they vote Balanced (the split with the closest Elo totals of all 35), Random or Captains. Most
--   votes wins; ties or no votes → Balanced. Captains: the two highest-rated players (random among
--   ties) captain; the lower-rated one picks first (Team A), snake order A B B A A (the last player
--   goes to B), 30 seconds a pick; when time runs out pg_cron picks the highest-rated player left.

-- Ratings --------------------------------------------------------------------------------------
create table public.eights_ratings (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  rating integer not null default 1000,
  games integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.eights_ratings enable row level security;
revoke all on public.eights_ratings from anon, authenticated;

-- Players have no team until the team-pick vote (or the draft) sets it.
alter table public.eights_players
  alter column team drop not null,
  add column rating_before integer,
  add column rating_change integer;

alter table public.eights_matches drop constraint eights_matches_status_check;
alter table public.eights_matches
  add constraint eights_matches_status_check
    check (status in ('voting', 'drafting', 'live', 'confirmed', 'disputed', 'cancelled')),
  add column team_method text check (team_method in ('balanced', 'random', 'captains')),
  add column captain_a uuid references public.profiles (id) on delete set null,
  add column captain_b uuid references public.profiles (id) on delete set null,
  add column pick_number integer not null default 0 check (pick_number between 0 and 6),
  add column pick_ends_at timestamptz,
  add column rated_at timestamptz,
  add column teams_moved_at timestamptz;
create index eights_matches_captain_a_idx on public.eights_matches (captain_a);
create index eights_matches_captain_b_idx on public.eights_matches (captain_b);

create table public.eights_team_votes (
  match_id uuid not null,
  user_id uuid not null,
  method text not null check (method in ('balanced', 'random', 'captains')),
  created_at timestamptz not null default now(),
  primary key (match_id, user_id),
  foreign key (match_id, user_id) references public.eights_players (match_id, user_id) on delete cascade
);
alter table public.eights_team_votes enable row level security;
revoke all on public.eights_team_votes from anon, authenticated;

-- Constants and pure math ------------------------------------------------------------------------
create function public.eights_start_rating() returns integer language sql immutable set search_path = '' as $$ select 1000 $$;
create function public.eights_min_games() returns integer language sql immutable set search_path = '' as $$ select 5 $$;
create function public.eights_pick_seconds() returns integer language sql immutable set search_path = '' as $$ select 30 $$;

-- K factor by games already rated: new players move faster for their first 10.
create function public.eights_k(p_games integer)
returns integer language sql immutable set search_path = ''
as $$ select case when coalesce(p_games, 0) < 10 then 48 else 32 end $$;

-- Expected score of a team rated p_team against p_opp.
create function public.eights_expected(p_team numeric, p_opp numeric)
returns numeric language sql immutable set search_path = ''
as $$ select 1 / (1 + power(10::numeric, (p_opp - p_team) / 400)) $$;

-- Which team makes draft pick n (0-based): snake A B B A A B.
create function public.eights_pick_team(p_pick integer)
returns text language sql immutable set search_path = ''
as $$ select (array['a', 'b', 'b', 'a', 'a', 'b'])[p_pick + 1] $$;

-- The most even 4v4 split of 8 ratings: a bitmask (bit i = p_ratings[i + 1] on the first team).
-- Player 1 is always on the first team, so the 35 masks are each split once; ties are random.
create function public.eights_best_split(p_ratings integer[])
returns integer
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_mask integer;
  v_best integer[] := '{}';
  v_best_diff integer;
  v_diff integer;
  v_sum integer;
  v_total integer := 0;
  v_count integer;
  i integer;
begin
  if cardinality(p_ratings) <> 8 then
    raise exception 'A balanced split needs 8 ratings.' using errcode = 'P0001';
  end if;
  for i in 1..8 loop
    v_total := v_total + p_ratings[i];
  end loop;
  for v_mask in 0..255 loop
    continue when (v_mask & 1) = 0;
    v_sum := 0;
    v_count := 0;
    for i in 0..7 loop
      if (v_mask >> i) & 1 = 1 then
        v_sum := v_sum + p_ratings[i + 1];
        v_count := v_count + 1;
      end if;
    end loop;
    continue when v_count <> 4;
    v_diff := abs(2 * v_sum - v_total);
    if v_best_diff is null or v_diff < v_best_diff then
      v_best_diff := v_diff;
      v_best := array[v_mask];
    elsif v_diff = v_best_diff then
      v_best := v_best || v_mask;
    end if;
  end loop;
  return v_best[1 + floor(random() * cardinality(v_best))::integer];
end;
$$;

-- Ratings ---------------------------------------------------------------------------------------
-- Applies one confirmed match on top of the current ratings (callers keep the replay order).
create function public.eights_apply_rating(p_match_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_winner text;
  v_avg_a numeric;
  v_avg_b numeric;
  v_exp_a numeric;
begin
  perform pg_advisory_xact_lock(hashtext('eights_ratings'));
  select winner into v_winner from public.eights_matches where id = p_match_id and status = 'confirmed';
  if v_winner is null then
    return;
  end if;
  insert into public.eights_ratings (user_id, rating)
  select ep.user_id, public.eights_start_rating()
    from public.eights_players ep
   where ep.match_id = p_match_id and ep.team is not null
  on conflict (user_id) do nothing;

  select avg(r.rating) filter (where ep.team = 'a'), avg(r.rating) filter (where ep.team = 'b')
    into v_avg_a, v_avg_b
    from public.eights_players ep
    join public.eights_ratings r on r.user_id = ep.user_id
   where ep.match_id = p_match_id;
  if v_avg_a is null or v_avg_b is null then
    return;
  end if;
  v_exp_a := public.eights_expected(v_avg_a, v_avg_b);

  update public.eights_players ep
     set rating_before = r.rating,
         rating_change = round(public.eights_k(r.games)
                               * ((case when ep.team = v_winner then 1 else 0 end)
                                  - (case when ep.team = 'a' then v_exp_a else 1 - v_exp_a end)))::integer
    from public.eights_ratings r
   where r.user_id = ep.user_id and ep.match_id = p_match_id and ep.team is not null;

  update public.eights_ratings r
     set rating = r.rating + ep.rating_change, games = r.games + 1, updated_at = now()
    from public.eights_players ep
   where ep.match_id = p_match_id and ep.user_id = r.user_id and ep.rating_change is not null;
end;
$$;

-- Rebuilds every rating from the confirmed matches, in the order they were first confirmed.
create function public.eights_recompute_ratings()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtext('eights_ratings'));
  delete from public.eights_ratings where true;
  update public.eights_players set rating_before = null, rating_change = null
   where rating_before is not null or rating_change is not null;
  for v_id in
    select id from public.eights_matches where status = 'confirmed' order by rated_at nulls last, number
  loop
    perform public.eights_apply_rating(v_id);
  end loop;
end;
$$;

-- A match keeps its place in the rating order from the first time it was confirmed.
create function public.eights_matches_rated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'confirmed' and new.rated_at is null then
    new.rated_at := now();
  end if;
  return new;
end;
$$;

create function public.eights_matches_rating()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.status = 'confirmed' then
      perform public.eights_apply_rating(new.id);
    end if;
  elsif old.rated_at is null and new.status = 'confirmed' then
    -- First confirm: it's the newest in the order, so it goes on top.
    perform public.eights_apply_rating(new.id);
  elsif old.rated_at is not null
        and (old.status is distinct from new.status or old.winner is distinct from new.winner) then
    -- Overturned, canceled or confirmed again: replay everything.
    perform public.eights_recompute_ratings();
  end if;
  return null;
end;
$$;

create trigger eights_matches_rated_at before insert or update of status on public.eights_matches
  for each row execute function public.eights_matches_rated_at();
create trigger eights_matches_rating after insert or update of status, winner on public.eights_matches
  for each row execute function public.eights_matches_rating();

-- Team pick -------------------------------------------------------------------------------------
-- Most votes wins; a tie or no votes → balanced.
create function public.eights_vote_method(p_match_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  with t as (
    select method, count(*) as n from public.eights_team_votes where match_id = p_match_id group by method
  ), top as (
    select method from t where n = (select max(n) from t)
  )
  select case when (select count(*) from top) = 1 then (select method from top) else 'balanced' end;
$$;

-- Sets the teams (balanced / random) or the two captains (captains: the draft starts).
create function public.eights_form_teams(p_match_id uuid, p_method text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_ratings integer[];
  v_mask integer;
  v_flip boolean := random() < 0.5;
  i integer;
begin
  if p_method = 'balanced' then
    select array_agg(ep.user_id order by ep.user_id),
           array_agg(coalesce(r.rating, public.eights_start_rating()) order by ep.user_id)
      into v_ids, v_ratings
      from public.eights_players ep
      left join public.eights_ratings r on r.user_id = ep.user_id
     where ep.match_id = p_match_id;
    v_mask := public.eights_best_split(v_ratings);
    for i in 1..8 loop
      update public.eights_players
         set team = case when (((v_mask >> (i - 1)) & 1) = 1) <> v_flip then 'a' else 'b' end
       where match_id = p_match_id and user_id = v_ids[i];
    end loop;
  elsif p_method = 'random' then
    with shuffled as (
      select user_id, row_number() over (order by random()) as n
        from public.eights_players where match_id = p_match_id
    )
    update public.eights_players ep
       set team = case when s.n <= 4 then 'a' else 'b' end
      from shuffled s
     where ep.match_id = p_match_id and ep.user_id = s.user_id;
  elsif p_method = 'captains' then
    -- [1] = highest rated, [2] = next; the lower-rated captain picks first (Team A).
    select array_agg(user_id order by rating desc, rnd)
      into v_ids
      from (
        select ep.user_id, coalesce(r.rating, public.eights_start_rating()) as rating, random() as rnd
          from public.eights_players ep
          left join public.eights_ratings r on r.user_id = ep.user_id
         where ep.match_id = p_match_id
         order by 2 desc, 3
         limit 2
      ) c;
    update public.eights_players set team = 'a' where match_id = p_match_id and user_id = v_ids[2];
    update public.eights_players set team = 'b' where match_id = p_match_id and user_id = v_ids[1];
    update public.eights_matches
       set captain_a = v_ids[2], captain_b = v_ids[1], pick_number = 0,
           pick_ends_at = now() + make_interval(secs => public.eights_pick_seconds())
     where id = p_match_id;
  else
    raise exception 'Unknown team method %.', p_method using errcode = 'P0001';
  end if;
end;
$$;

-- Settles the vote: team method and teams, winning mode (ties / no votes: random) and a random map.
-- Captains → 'drafting'; otherwise 'live'. Returns false if the match isn't voting any more.
create or replace function public.eights_close_vote(p_match_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mode uuid;
  v_map uuid;
  v_method text;
begin
  perform 1 from public.eights_matches where id = p_match_id and status = 'voting' for update;
  if not found then
    return false;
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
         mode_id = v_mode,
         map_id = v_map,
         mode_name = (select name from public.game_modes where id = v_mode),
         map_name = (select name from public.maps where id = v_map)
   where m.id = p_match_id;
  return true;
end;
$$;

-- Both votes are in from all 8 players.
create function public.eights_votes_complete(p_match_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select count(*) from public.eights_votes where match_id = p_match_id) >= 8
     and (select count(*) from public.eights_team_votes where match_id = p_match_id) >= 8;
$$;

-- Mode vote. Returns { status: 'voted' | 'closed', match_status }.
create or replace function public.eights_vote(p_user_id uuid, p_match_id uuid, p_mode_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_ends timestamptz;
begin
  select status, vote_ends_at into v_status, v_ends from public.eights_matches where id = p_match_id for update;
  if v_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_players where match_id = p_match_id and user_id = p_user_id) then
    raise exception 'Only the 8 players in this match can vote.' using errcode = 'P0001';
  end if;
  if v_status <> 'voting' or v_ends <= now() then
    raise exception 'Voting for this match is over.' using errcode = 'P0001';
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

-- Team-pick vote. Returns { status: 'voted' | 'closed', match_status }.
create function public.eights_team_vote(p_user_id uuid, p_match_id uuid, p_method text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_ends timestamptz;
begin
  if p_method is null or p_method not in ('balanced', 'random', 'captains') then
    raise exception 'Pick Balanced, Random or Captains.' using errcode = 'P0001';
  end if;
  select status, vote_ends_at into v_status, v_ends from public.eights_matches where id = p_match_id for update;
  if v_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_players where match_id = p_match_id and user_id = p_user_id) then
    raise exception 'Only the 8 players in this match can vote.' using errcode = 'P0001';
  end if;
  if v_status <> 'voting' or v_ends <= now() then
    raise exception 'Voting for this match is over.' using errcode = 'P0001';
  end if;

  insert into public.eights_team_votes (match_id, user_id, method) values (p_match_id, p_user_id, p_method)
  on conflict (match_id, user_id) do update set method = excluded.method, created_at = now();

  if public.eights_votes_complete(p_match_id) then
    perform public.eights_close_vote(p_match_id);
    return jsonb_build_object('status', 'closed',
                              'match_status', (select status from public.eights_matches where id = p_match_id));
  end if;
  return jsonb_build_object('status', 'voted', 'match_status', 'voting');
end;
$$;

-- Draft --------------------------------------------------------------------------------------------
-- Puts a player on the team whose pick it is (the caller holds the match row lock). With one
-- player left they go to the last team in the order and the match is live.
-- Returns { status: 'picked' | 'done', team, next? }.
create function public.eights_draft_assign(p_match_id uuid, p_player_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pick integer;
  v_team text;
  v_left integer;
begin
  select pick_number into v_pick from public.eights_matches where id = p_match_id;
  v_team := public.eights_pick_team(v_pick);
  update public.eights_players set team = v_team
   where match_id = p_match_id and user_id = p_player_id and team is null;
  if not found then
    raise exception 'That player isn''t available to pick.' using errcode = 'P0001';
  end if;
  v_pick := v_pick + 1;
  select count(*) into v_left from public.eights_players where match_id = p_match_id and team is null;
  if v_left = 1 then
    update public.eights_players set team = public.eights_pick_team(v_pick)
     where match_id = p_match_id and team is null;
    v_pick := v_pick + 1;
    v_left := 0;
  end if;
  if v_left = 0 then
    update public.eights_matches set pick_number = v_pick, pick_ends_at = null, status = 'live' where id = p_match_id;
    return jsonb_build_object('status', 'done', 'team', v_team);
  end if;
  update public.eights_matches
     set pick_number = v_pick, pick_ends_at = now() + make_interval(secs => public.eights_pick_seconds())
   where id = p_match_id;
  return jsonb_build_object('status', 'picked', 'team', v_team, 'next', public.eights_pick_team(v_pick));
end;
$$;

-- A captain picks (button press). Only the captain whose turn it is, before the pick times out.
create function public.eights_pick(p_user_id uuid, p_match_id uuid, p_player_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_match public.eights_matches;
  v_team text;
begin
  select * into v_match from public.eights_matches where id = p_match_id for update;
  if v_match.id is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if v_match.status <> 'drafting' then
    raise exception 'The draft for this match is over.' using errcode = 'P0001';
  end if;
  v_team := public.eights_pick_team(v_match.pick_number);
  if p_user_id is distinct from (case v_team when 'a' then v_match.captain_a else v_match.captain_b end) then
    raise exception 'It''s not your pick. Only the captain whose turn it is can pick.' using errcode = 'P0001';
  end if;
  if v_match.pick_ends_at <= now() then
    raise exception 'Time''s up for this pick, so the highest-rated player left is picked for you.' using errcode = 'P0001';
  end if;
  return public.eights_draft_assign(p_match_id, p_player_id);
end;
$$;

-- Time ran out: the highest-rated player left (random among ties) is picked.
create function public.eights_auto_pick(p_match_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_player uuid;
begin
  perform 1 from public.eights_matches where id = p_match_id and status = 'drafting' and pick_ends_at <= now() for update;
  if not found then
    return null;
  end if;
  select ep.user_id into v_player
    from public.eights_players ep
    left join public.eights_ratings r on r.user_id = ep.user_id
   where ep.match_id = p_match_id and ep.team is null
   order by coalesce(r.rating, public.eights_start_rating()) desc, random()
   limit 1;
  return public.eights_draft_assign(p_match_id, v_player);
end;
$$;

-- Closes votes and draft picks whose time is up. Returns the matches that changed.
create function public.eights_advance_due()
returns uuid[]
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[] := '{}';
  v_id uuid;
begin
  for v_id in select id from public.eights_matches where status = 'voting' and vote_ends_at <= now() loop
    if public.eights_close_vote(v_id) then
      v_ids := v_ids || v_id;
    end if;
  end loop;
  for v_id in select id from public.eights_matches where status = 'drafting' and pick_ends_at <= now() loop
    if public.eights_auto_pick(v_id) is not null then
      v_ids := v_ids || v_id;
    end if;
  end loop;
  return v_ids;
end;
$$;

-- pg_cron, every 15 seconds: close votes and timed-out picks, then ask the bot to redraw them.
create or replace function public.eights_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids uuid[];
  v_url text;
  v_secret text;
begin
  v_ids := public.eights_advance_due();
  if cardinality(v_ids) = 0 then
    return;
  end if;
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'discord_sync_url' limit 1;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'discord_sync_secret' limit 1;
  if v_url is null or v_secret is null then
    return;
  end if;
  perform net.http_post(
    url := v_url,
    body := jsonb_build_object('action', 'eights_changed', 'match_ids', to_jsonb(v_ids)),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-hal-sync-secret', v_secret),
    timeout_milliseconds := 10000
  );
end;
$$;

-- Existing flows ---------------------------------------------------------------------------------
-- Players join with no team; the vote sets it.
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

  insert into public.eights_matches (status, vote_ends_at)
  values ('voting', now() + interval '2 minutes')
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

-- Winner-only reporting, unchanged apart from the vote/draft messages.
create or replace function public.eights_report(p_user_id uuid, p_match_id uuid, p_winner text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_status text;
  v_a integer;
  v_b integer;
  v_winners integer;
  v_winner text;
begin
  if p_winner is null or p_winner not in ('a', 'b') then
    raise exception 'Pick Team A or Team B.' using errcode = 'P0001';
  end if;
  select status into v_status from public.eights_matches where id = p_match_id for update;
  if v_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_players where match_id = p_match_id and user_id = p_user_id) then
    raise exception 'Only the 8 players in this match can report it.' using errcode = 'P0001';
  end if;
  if v_status = 'voting' then
    raise exception 'The vote on teams and mode is still open. Report once you''ve played.' using errcode = 'P0001';
  end if;
  if v_status = 'drafting' then
    raise exception 'The captains are still drafting. Report once you''ve played.' using errcode = 'P0001';
  end if;
  if v_status = 'disputed' then
    raise exception 'The reports didn''t match, so an admin is deciding this one.' using errcode = 'P0001';
  end if;
  if v_status <> 'live' then
    raise exception 'This match is already settled.' using errcode = 'P0001';
  end if;

  insert into public.eights_reports (match_id, user_id, winner) values (p_match_id, p_user_id, p_winner)
  on conflict (match_id, user_id) do update set winner = excluded.winner, updated_at = now();

  select count(*) filter (where ep.team = 'a'), count(*) filter (where ep.team = 'b'),
         count(distinct r.winner), min(r.winner)
    into v_a, v_b, v_winners, v_winner
    from public.eights_reports r
    join public.eights_players ep on ep.match_id = r.match_id and ep.user_id = r.user_id
   where r.match_id = p_match_id;

  if v_winners > 1 then
    update public.eights_matches set status = 'disputed' where id = p_match_id;
    return jsonb_build_object('status', 'disputed', 'a_reports', v_a, 'b_reports', v_b);
  end if;
  if v_a >= 2 and v_b >= 2 then
    update public.eights_matches set status = 'confirmed', winner = v_winner, resolved_at = now() where id = p_match_id;
    return jsonb_build_object('status', 'confirmed', 'winner', v_winner, 'a_reports', v_a, 'b_reports', v_b);
  end if;
  return jsonb_build_object('status', 'saved', 'a_reports', v_a, 'b_reports', v_b);
end;
$$;

-- A cancel can also be requested during the draft.
create or replace function public.eights_request_cancel(p_user_id uuid, p_match_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_needed constant integer := 5;
  v_status text;
  v_count integer;
begin
  select status into v_status from public.eights_matches where id = p_match_id for update;
  if v_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.eights_players where match_id = p_match_id and user_id = p_user_id) then
    raise exception 'Only the 8 players in this match can request a cancel.' using errcode = 'P0001';
  end if;
  if v_status not in ('voting', 'drafting', 'live') then
    raise exception 'This match is already settled, so it can''t be canceled.' using errcode = 'P0001';
  end if;

  delete from public.eights_cancel_requests where match_id = p_match_id and user_id = p_user_id;
  if found then
    select count(*) into v_count from public.eights_cancel_requests where match_id = p_match_id;
    return jsonb_build_object('status', 'withdrawn', 'count', v_count, 'needed', v_needed);
  end if;

  insert into public.eights_cancel_requests (match_id, user_id) values (p_match_id, p_user_id);
  select count(*) into v_count from public.eights_cancel_requests where match_id = p_match_id;
  if v_count >= v_needed then
    update public.eights_matches
       set status = 'cancelled', winner = null, resolved_at = now(), resolved_by = null, pick_ends_at = null
     where id = p_match_id;
    return jsonb_build_object('status', 'cancelled', 'count', v_count, 'needed', v_needed);
  end if;
  return jsonb_build_object('status', 'requested', 'count', v_count, 'needed', v_needed);
end;
$$;

-- Staff settle or overturn a match. Ratings follow through the eights_matches_rating trigger
-- (an overturn or cancel of a rated match replays every rating). A winner needs teams.
create or replace function public.eights_resolve(p_actor uuid, p_match_id uuid, p_winner text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_number integer;
  v_old_status text;
  v_old_winner text;
begin
  if not public.is_admin_for(p_actor) then
    raise exception 'Only admins can settle 8s matches.' using errcode = 'P0001';
  end if;
  if p_winner is not null and p_winner not in ('a', 'b') then
    raise exception 'Pick Team A or Team B.' using errcode = 'P0001';
  end if;
  select status, winner into v_old_status, v_old_winner from public.eights_matches where id = p_match_id for update;
  if v_old_status is null then
    raise exception 'That 8s match doesn''t exist.' using errcode = 'P0001';
  end if;
  if p_winner is not null and v_old_status in ('voting', 'drafting') then
    raise exception 'The teams aren''t set yet, so this match can only be canceled.' using errcode = 'P0001';
  end if;
  update public.eights_matches
     set status = case when p_winner is null then 'cancelled' else 'confirmed' end,
         winner = p_winner, resolved_at = now(), resolved_by = p_actor, pick_ends_at = null
   where id = p_match_id
  returning number into v_number;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (p_actor, 'admin', case when p_winner is null then 'cancelled' else 'settled' end,
          'eights_matches', p_match_id::text,
          jsonb_build_object('status', v_old_status, 'winner', v_old_winner),
          jsonb_build_object(
            'name', format('8s match #%s', v_number)
                    || case p_winner when 'a' then ' (Team A won)' when 'b' then ' (Team B won)' else '' end));
end;
$$;

-- Leaderboard: confirmed matches, ranked by win % (then Elo, then games) once a player has
-- eights_min_games() games; the rest follow with ranked = false.
drop function public.eights_leaderboard(integer);
create function public.eights_leaderboard(p_limit integer default 15)
returns table (user_id uuid, name text, discord_id text, wins bigint, losses bigint, played bigint,
               win_pct numeric, rating integer, ranked boolean)
language sql
stable
security definer
set search_path = ''
as $$
  with lines as (
    select p.id, coalesce(p.activision_id, p.discord_username, 'Player') as name, p.discord_id,
           count(*) filter (where ep.team = m.winner) as wins,
           count(*) filter (where ep.team <> m.winner) as losses,
           count(*) as played
      from public.eights_players ep
      join public.eights_matches m on m.id = ep.match_id and m.status = 'confirmed'
      join public.profiles p on p.id = ep.user_id
     where ep.team is not null
     group by p.id
  )
  select l.id, l.name, l.discord_id, l.wins, l.losses, l.played,
         round(100.0 * l.wins / l.played, 1),
         coalesce(r.rating, public.eights_start_rating()),
         l.played >= public.eights_min_games()
    from lines l
    left join public.eights_ratings r on r.user_id = l.id
   order by 9 desc,
            case when l.played >= public.eights_min_games() then round(100.0 * l.wins / l.played, 1) end desc nulls last,
            8 desc, 6 desc, 2
   limit least(greatest(coalesce(p_limit, 15), 1), 100);
$$;

-- Public /8s state: adds the team method, the draft, team Elo and the new leaderboard.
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
    'live', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', m.id, 'number', m.number, 'status', m.status, 'mode', m.mode_name, 'map', m.map_name,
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

-- Grants: service role only, except the public state.
do $grants$
declare
  f text;
begin
  foreach f in array array[
    'public.eights_start_rating()', 'public.eights_min_games()', 'public.eights_pick_seconds()',
    'public.eights_k(integer)', 'public.eights_expected(numeric, numeric)', 'public.eights_pick_team(integer)',
    'public.eights_best_split(integer[])', 'public.eights_apply_rating(uuid)', 'public.eights_recompute_ratings()',
    'public.eights_matches_rated_at()', 'public.eights_matches_rating()', 'public.eights_vote_method(uuid)',
    'public.eights_form_teams(uuid, text)', 'public.eights_close_vote(uuid)', 'public.eights_votes_complete(uuid)',
    'public.eights_vote(uuid, uuid, uuid)', 'public.eights_team_vote(uuid, uuid, text)',
    'public.eights_draft_assign(uuid, uuid)', 'public.eights_pick(uuid, uuid, uuid)', 'public.eights_auto_pick(uuid)',
    'public.eights_advance_due()', 'public.eights_tick()', 'public.eights_join(uuid)',
    'public.eights_report(uuid, uuid, text)', 'public.eights_request_cancel(uuid, uuid)',
    'public.eights_resolve(uuid, uuid, text)', 'public.eights_leaderboard(integer)'
  ] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end
$grants$;
revoke execute on function public.eights_public_state() from public;
grant execute on function public.eights_public_state() to anon, authenticated;
