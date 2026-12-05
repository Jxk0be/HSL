-- 8s leaderboard: one confirmed game is enough to be ranked (owner decision, Dec 5, 2026; was 5).
create or replace function public.eights_min_games()
returns integer language sql immutable set search_path = '' as $$ select 1 $$;
