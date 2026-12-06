-- The one-pending index is partial, so it doesn't cover the user_id foreign key (profile deletes).
create index imported_player_claims_user_idx on public.imported_player_claims (user_id);
