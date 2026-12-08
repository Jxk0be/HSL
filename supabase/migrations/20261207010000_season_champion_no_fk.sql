-- Hotfix (Dec 7, 2026): the foreign key seasons.champion_team_id → teams gave PostgREST a second
-- path between teams and seasons, so every `teams → seasons` embed (the Teams page, the bot's role
-- sync, …) failed with PGRST201 "more than one relationship". Keep the column, drop the key.
-- admin_end_season only ever stores the season's own champion; a deleted team leaves a dangling id,
-- which readers treat as "no team".
alter table public.seasons drop constraint seasons_champion_team_id_fkey;
notify pgrst, 'reload schema';
