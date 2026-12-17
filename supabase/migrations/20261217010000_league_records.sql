-- League records (Dec 17, 2026): the /records page. One public read, all-time or one season, built on
-- regular_stat_lines() (caster + imported stats, confirmed, counted, regular season only: playoff
-- stats stay apart) and match_results_v (team results). Players hidden from the leaderboards are
-- left out here too. Returns jsonb so the page reads one call; every list has at most 5 entries.

create function public.league_records(p_season_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_out jsonb;
begin
  with
  lines as materialized (
    select l.* from public.regular_stat_lines() l
     where (p_season_id is null or l.season_id = p_season_id)
       and not public.leaderboard_is_hidden(l.player_key, l.user_id)
  ),
  -- Best K/D needs a real sample: 10 maps all-time, else the season leaderboard's bar
  -- (half the most maps anyone played, at most 5).
  bar as (
    select case when p_season_id is null then 10
                else least(5, greatest(1, ceil(coalesce(max(c), 0) / 2.0)::int)) end as min_maps
      from (select count(*) as c from lines group by player_key) x
  ),
  who as (
    -- One name, avatar and account per player (the latest one seen).
    select distinct on (player_key) player_key, user_id, name, avatar_url
      from lines
     order by player_key, scheduled_at desc
  ),
  per_map as (
    select l.player_key, l.kills, l.deaths, l.map_name, l.mode_name, l.match_id, l.scheduled_at,
           l.team_id, l.opponent_id, l.season_id, l.map_number
      from lines l
  ),
  per_match as (
    select l.player_key, l.match_id, min(l.scheduled_at) as scheduled_at, min(l.team_id::text)::uuid as team_id,
           min(l.opponent_id::text)::uuid as opponent_id, min(l.season_id::text)::uuid as season_id,
           count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths
      from lines l
     group by l.player_key, l.match_id
  ),
  per_player as (
    select l.player_key, count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths,
           count(*) filter (where l.map_won)::int as map_wins, count(distinct l.season_id)::int as seasons
      from lines l
     group by l.player_key
  ),
  per_season as (
    select l.player_key, l.season_id, count(*)::int as maps, sum(l.kills)::int as kills, sum(l.deaths)::int as deaths
      from lines l
     group by l.player_key, l.season_id
  ),
  results as (
    select r.team_id, r.season_id, r.scheduled_at, r.won, r.maps_won, r.maps_lost
      from public.match_results_v r
     where r.stage = 'regular'
       and (p_season_id is null or r.season_id = p_season_id)
  ),
  runs as (
    -- Gaps and islands: a new island starts at every loss.
    select team_id, season_id, scheduled_at, won,
           sum(case when won then 0 else 1 end) over (partition by team_id order by scheduled_at, won) as island
      from results
  ),
  streaks as (
    select team_id, season_id, count(*)::int as wins, min(scheduled_at) as started_at, max(scheduled_at) as ended_at
      from runs where won
     group by team_id, season_id, island
  ),
  team_seasons as (
    select team_id, season_id, count(*) filter (where won)::int as wins, count(*) filter (where not won)::int as losses,
           sum(maps_won)::int as maps_won, sum(maps_lost)::int as maps_lost
      from results
     group by team_id, season_id
  )
  select jsonb_build_object(
    'season_id', p_season_id,
    'min_kd_maps', (select min_maps from bar),
    'kills_map', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by m.kills desc, m.deaths, m.scheduled_at) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, m.kills, m.deaths, m.map_name, m.mode_name,
               m.match_id, m.scheduled_at, t.tag as team_tag, o.tag as opponent_tag, s.name as season_name
          from per_map m join who w using (player_key)
          left join public.teams t on t.id = m.team_id
          left join public.teams o on o.id = m.opponent_id
          left join public.seasons s on s.id = m.season_id
         order by m.kills desc, m.deaths, m.scheduled_at limit 5) x), '[]'::jsonb),
    'kills_match', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by m.kills desc, m.deaths, m.scheduled_at) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, m.kills, m.deaths, m.maps, m.match_id, m.scheduled_at,
               t.tag as team_tag, o.tag as opponent_tag, s.name as season_name
          from per_match m join who w using (player_key)
          left join public.teams t on t.id = m.team_id
          left join public.teams o on o.id = m.opponent_id
          left join public.seasons s on s.id = m.season_id
         order by m.kills desc, m.deaths, m.scheduled_at limit 5) x), '[]'::jsonb),
    'kd_match', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by m.kills::numeric / greatest(m.deaths, 1) desc, m.kills desc, m.scheduled_at) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, m.kills, m.deaths, m.maps,
               round(m.kills::numeric / greatest(m.deaths, 1), 2) as kd, m.match_id, m.scheduled_at,
               t.tag as team_tag, o.tag as opponent_tag, s.name as season_name
          from per_match m join who w using (player_key)
          left join public.teams t on t.id = m.team_id
          left join public.teams o on o.id = m.opponent_id
          left join public.seasons s on s.id = m.season_id
         where m.maps >= 2
         order by m.kills::numeric / greatest(m.deaths, 1) desc, m.kills desc, m.scheduled_at limit 5) x), '[]'::jsonb),
    'kills_season', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by p.kills desc, p.maps) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, p.kills, p.deaths, p.maps, s.name as season_name
          from per_season p join who w using (player_key)
          left join public.seasons s on s.id = p.season_id
         order by p.kills desc, p.maps limit 5) x), '[]'::jsonb),
    'kills_total', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by p.kills desc, p.maps) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, p.kills, p.deaths, p.maps, p.seasons
          from per_player p join who w using (player_key)
         order by p.kills desc, p.maps limit 5) x), '[]'::jsonb),
    'kd_total', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by p.kills::numeric / greatest(p.deaths, 1) desc, p.kills desc) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, p.kills, p.deaths, p.maps,
               round(p.kills::numeric / greatest(p.deaths, 1), 2) as kd
          from per_player p join who w using (player_key)
         where p.maps >= (select min_maps from bar)
         order by p.kills::numeric / greatest(p.deaths, 1) desc, p.kills desc limit 5) x), '[]'::jsonb),
    'map_wins', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by p.map_wins desc, p.maps) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, p.map_wins, p.maps
          from per_player p join who w using (player_key)
         where p.map_wins > 0
         order by p.map_wins desc, p.maps limit 5) x), '[]'::jsonb),
    'maps_played', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by p.maps desc, p.kills desc) as ord,
               w.player_key, w.user_id, w.name, w.avatar_url, p.maps, p.seasons
          from per_player p join who w using (player_key)
         order by p.maps desc, p.kills desc limit 5) x), '[]'::jsonb),
    'win_streak', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by st.wins desc, st.ended_at) as ord,
               st.team_id, t.name as team_name, t.tag as team_tag, t.logo_url as team_logo_url, st.wins,
               st.started_at, st.ended_at, s.name as season_name
          from streaks st
          join public.teams t on t.id = st.team_id
          left join public.seasons s on s.id = st.season_id
         where st.wins >= 2
         order by st.wins desc, st.ended_at limit 5) x), '[]'::jsonb),
    'team_season', coalesce((
      select jsonb_agg(x order by x.ord) from (
        select row_number() over (order by ts.wins::numeric / (ts.wins + ts.losses) desc, ts.wins desc, ts.maps_won - ts.maps_lost desc) as ord,
               ts.team_id, t.name as team_name, t.tag as team_tag, t.logo_url as team_logo_url,
               ts.wins, ts.losses, ts.maps_won, ts.maps_lost, s.name as season_name
          from team_seasons ts
          join public.teams t on t.id = ts.team_id
          left join public.seasons s on s.id = ts.season_id
         where ts.wins + ts.losses >= 3
         order by ts.wins::numeric / (ts.wins + ts.losses) desc, ts.wins desc, ts.maps_won - ts.maps_lost desc limit 5) x), '[]'::jsonb)
  ) into v_out;
  return v_out;
end;
$$;

revoke all on function public.league_records(uuid) from public;
grant execute on function public.league_records(uuid) to anon, authenticated, service_role;
