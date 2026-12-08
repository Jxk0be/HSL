-- Player Integrity switch per season (owner, Dec 8, 2026): Season 1 is not reviewed. The role,
-- #integrity and the tab stay, but nothing is flagged or posted while the running season has
-- seasons.integrity_enabled = false; the site shows the tab as "Coming soon". New seasons default
-- to on; Admins switch it in the Season settings form.
alter table public.seasons add column integrity_enabled boolean not null default true;
comment on column public.seasons.integrity_enabled is
  'Player Integrity flags this season (integrity_refresh / #integrity). Off for Season 1 (owner, Dec 8, 2026).';

update public.seasons set integrity_enabled = false where name = 'Season 1';

-- The one Season 1 flag made before the switch (unreviewed) goes away; its #integrity post is removed by hand.
delete from public.integrity_reviews r
 using public.seasons s
 where s.id = r.season_id and not s.integrity_enabled and r.status = 'open';

create or replace function public.integrity_refresh()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_season uuid := public.integrity_running_season();
  v_added integer;
begin
  -- Off for this season (seasons.integrity_enabled; Season 1 is off): nothing is flagged.
  if v_season is null or not (select s.integrity_enabled from public.seasons s where s.id = v_season) then
    return 0;
  end if;
  insert into public.integrity_reviews
    (season_id, user_id, team_id, division_id, direction, maps, kills, deaths, map_wins, kd_pct, win_pct_pct, score, pool_size)
  select v_season, c.user_id, c.team_id, c.division_id, c.flagged, c.maps, c.kills, c.deaths, c.map_wins,
         c.kd_pct, c.win_pct_pct, c.score, c.pool_size
    from public.integrity_candidates(v_season) c
   where c.flagged is not null
     and not public.integrity_restricted(c.user_id)
  on conflict (season_id, user_id) do nothing;
  get diagnostics v_added = row_count;
  return v_added;
end;
$$;

create or replace function public.integrity_feed_claim(p_limit integer default 10)
returns table (id uuid, direction text, flagged_at timestamptz, maps integer, kills integer, deaths integer, map_wins integer,
               kd_pct numeric, win_pct_pct numeric, score numeric, pool_size integer, division text, season text, player jsonb)
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update public.integrity_reviews r
       set discord_claimed_at = now()
     where r.id in (
       select r2.id from public.integrity_reviews r2
        where r2.status = 'open' and r2.discord_message_id is null
          and exists (select 1 from public.seasons s where s.id = r2.season_id and s.integrity_enabled)
          and (r2.discord_claimed_at is null or r2.discord_claimed_at < now() - interval '10 minutes')
        order by r2.flagged_at
        limit greatest(1, least(coalesce(p_limit, 10), 25))
        for update skip locked)
    returning r.*
  )
  select p.id, p.direction, p.flagged_at, p.maps, p.kills, p.deaths, p.map_wins, p.kd_pct, p.win_pct_pct, p.score, p.pool_size,
         (select d.name from public.divisions d where d.id = p.division_id),
         (select s.name from public.seasons s where s.id = p.season_id),
         public.integrity_player_json(p.user_id)
    from picked p;
$$;

/** Whether Player Integrity is on for the running season (the tab shows "Coming soon" when it's off). */
create function public.integrity_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_season uuid := public.integrity_running_season();
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'enabled', coalesce((select s.integrity_enabled from public.seasons s where s.id = v_season), true),
    'season', (select s.name from public.seasons s where s.id = v_season));
end;
$$;
revoke all on function public.integrity_status() from public, anon;
grant execute on function public.integrity_status() to authenticated;
