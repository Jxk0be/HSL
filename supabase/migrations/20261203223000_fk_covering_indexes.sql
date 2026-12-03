-- Covering indexes for the foreign keys the performance advisor flagged (unindexed_foreign_keys).
create index if not exists eights_matches_map_idx on public.eights_matches (map_id);
create index if not exists eights_matches_mode_idx on public.eights_matches (mode_id);
create index if not exists eights_matches_resolved_by_idx on public.eights_matches (resolved_by);
create index if not exists profiles_rank_exception_by_idx on public.profiles (rank_exception_by);
create index if not exists team_recruit_posts_created_by_idx on public.team_recruit_posts (created_by);
