-- Player Integrity: players can be flagged from 4 counted maps in the season (owner, Dec 8, 2026; was 6).
create or replace function public.integrity_min_maps()
returns integer
language sql
immutable
set search_path = ''
as $$ select 4 $$;
