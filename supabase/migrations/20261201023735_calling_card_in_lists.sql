-- Calling cards everywhere a player is listed (owner, Dec 1 2026): the directory, free agent board,
-- season leaderboard and invite search also return the player's equipped calling_card (public:
-- profiles.calling_card is already readable by anon). Adding a result column needs drop + create,
-- so each function is rebuilt from its current definition and its grants are restored as they were.
do $$
declare
  v text;
  v_new text;
begin
  -- player_directory: anon + authenticated
  v := pg_get_functiondef('public.player_directory'::regproc);
  v_new := replace(v, 'joined_at timestamp with time zone, total_count bigint)', 'joined_at timestamp with time zone, total_count bigint, calling_card text)');
  v_new := replace(v_new, E'tm.joined_at\n      from public.profiles p', E'tm.joined_at, p.calling_card\n      from public.profiles p');
  v_new := replace(v_new, 'r.joined_at, count(*) over ()', 'r.joined_at, count(*) over (), r.calling_card');
  if v_new = v or v_new not like '%total_count bigint, calling_card text)%' or v_new not like '%tm.joined_at, p.calling_card%' or v_new not like '%count(*) over (), r.calling_card%' then
    raise exception 'player_directory patch did not apply';
  end if;
  drop function public.player_directory(text, uuid, integer, integer);
  execute v_new;
  revoke all on function public.player_directory(text, uuid, integer, integer) from public;
  grant execute on function public.player_directory(text, uuid, integer, integer) to anon, authenticated, service_role;

  -- free_agent_board: anon + authenticated
  v := pg_get_functiondef('public.free_agent_board'::regproc);
  v_new := replace(v, 'posted_at timestamp with time zone, total_count bigint)', 'posted_at timestamp with time zone, total_count bigint, calling_card text)');
  v_new := replace(v_new, E'fa.updated_at as posted_at,\n           p.created_at', E'fa.updated_at as posted_at,\n           p.created_at, p.calling_card');
  v_new := replace(v_new, 'r.post_id, r.posted_at, count(*) over ()', 'r.post_id, r.posted_at, count(*) over (), r.calling_card');
  if v_new = v or v_new not like '%p.created_at, p.calling_card%' or v_new not like '%count(*) over (), r.calling_card%' or v_new not like '%total_count bigint, calling_card text)%' then
    raise exception 'free_agent_board patch did not apply';
  end if;
  drop function public.free_agent_board(text, public.platform, text, integer, integer);
  execute v_new;
  revoke all on function public.free_agent_board(text, public.platform, text, integer, integer) from public;
  grant execute on function public.free_agent_board(text, public.platform, text, integer, integer) to anon, authenticated, service_role;

  -- season_leaderboard: anon + authenticated
  v := pg_get_functiondef('public.season_leaderboard'::regproc);
  v_new := replace(v, 'incomplete boolean, incomplete_reason text)', 'incomplete boolean, incomplete_reason text, calling_card text)');
  v_new := replace(v_new, E'         end\n    from players pl', E'         end,\n         p.calling_card\n    from players pl');
  if v_new = v or v_new not like '%incomplete_reason text, calling_card text)%' or v_new not like '%end,%p.calling_card%from players pl%' then
    raise exception 'season_leaderboard patch did not apply';
  end if;
  drop function public.season_leaderboard(uuid);
  execute v_new;
  revoke all on function public.season_leaderboard(uuid) from public;
  grant execute on function public.season_leaderboard(uuid) to anon, authenticated, service_role;

  -- invitable_players: signed-in only
  v := pg_get_functiondef('public.invitable_players'::regproc);
  v_new := replace(v, 'listed boolean)', 'listed boolean, calling_card text)');
  v_new := replace(v_new, E'p.platform, p.is_free_agent\n', E'p.platform, p.is_free_agent, p.calling_card\n');
  if v_new = v or v_new not like '%listed boolean, calling_card text)%' or v_new not like '%p.is_free_agent, p.calling_card%' then
    raise exception 'invitable_players patch did not apply';
  end if;
  drop function public.invitable_players(text, integer);
  execute v_new;
  revoke all on function public.invitable_players(text, integer) from public, anon;
  grant execute on function public.invitable_players(text, integer) to authenticated, service_role;
end $$;
