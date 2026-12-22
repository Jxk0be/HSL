-- champion_roles had foreign keys to both teams and seasons, which PostgREST reads as a second (many-to-many)
-- relationship between them: every teams → seasons embed failed. The team is kept without a foreign key on
-- purpose; discord-sync deletes rows whose team is no longer a champion.
alter table public.champion_roles drop constraint champion_roles_team_id_fkey;
comment on column public.champion_roles.team_id is 'No foreign key on purpose: with season_id''s it would make teams → seasons embeds ambiguous.';
notify pgrst, 'reload schema';
