-- Player Integrity history (owner, Dec 8, 2026): every reviewed flag, all seasons, so staff remember
-- who was flagged and what was decided (the tab's old "Recently reviewed" list stopped at 30).
-- One row per review: player, season, direction, stats when flagged, who reviewed it and their
-- note, and for restrictions the lift (when, by whom, placement, note).
create function public.integrity_history()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id,
             'season', s.name,
             'direction', r.direction,
             'status', r.status,
             'flagged_at', r.flagged_at,
             'maps', r.maps, 'kills', r.kills, 'deaths', r.deaths, 'map_wins', r.map_wins, 'score', r.score,
             'division', (select d.name from public.divisions d where d.id = r.division_id),
             'team', (select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag) from public.teams t where t.id = r.team_id),
             'reviewed_at', r.reviewed_at,
             'reviewed_by', (select p2.discord_username from public.profiles p2 where p2.id = r.reviewed_by),
             'review_note', r.review_note,
             'lifted_at', x.lifted_at,
             'lifted_by', (select p3.discord_username from public.profiles p3 where p3.id = x.lifted_by),
             'lift_note', x.lift_note,
             'placed_division', (select d.name from public.divisions d where d.id = x.placed_division_id),
             'player', jsonb_build_object('user_id', p.id, 'discord_username', p.discord_username,
                                          'activision_id', p.activision_id, 'avatar_url', p.avatar_url))
           order by r.reviewed_at desc)
      from public.integrity_reviews r
      join public.profiles p on p.id = r.user_id
      join public.seasons s on s.id = r.season_id
      left join lateral (
        select x2.* from public.integrity_restrictions x2 where x2.review_id = r.id order by x2.created_at desc limit 1
      ) x on true
     where r.status <> 'open'), '[]'::jsonb);
end;
$$;
revoke all on function public.integrity_history() from public, anon;
grant execute on function public.integrity_history() to authenticated;
