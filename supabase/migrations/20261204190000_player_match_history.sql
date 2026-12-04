-- Step 9: a registered player's matches with caster stats (player page "Recent matches"),
-- confirmed and non-preseason only, newest first. Replaces the old player_map_stats query.
create function public.player_match_history(p_user_id uuid)
returns table (match_id uuid, scheduled_at timestamptz, opponent text, won boolean, kills integer, deaths integer, maps integer)
language sql
stable
security definer
set search_path = ''
as $$
  select l.match_id, max(l.scheduled_at), max(t.name), bool_or(l.match_won),
         sum(l.kills)::int, sum(l.deaths)::int, count(*)::int
    from public.stat_lines() l
    left join public.teams t on t.id = l.opponent_id
   where l.user_id = p_user_id
   group by l.match_id
   order by 2 desc;
$$;
revoke all on function public.player_match_history(uuid) from public;
grant execute on function public.player_match_history(uuid) to anon, authenticated;
