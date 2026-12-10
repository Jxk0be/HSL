-- Season 2 splits Crimson into three tiers (owner decision, Dec 10, 2026; docs/season2-divisions-plan.md).
-- Enum values can't be used in the transaction that adds them, so this file only adds them; the rules that
-- use them are in the next migration. 'crimson' stays as the legacy value Season 1 players already have.
-- Order: … diamond < crimson < crimson_1 < crimson_2 < crimson_3 < iridescent < top250.

alter type public.cod_rank add value if not exists 'crimson_1' after 'crimson';
alter type public.cod_rank add value if not exists 'crimson_2' after 'crimson_1';
alter type public.cod_rank add value if not exists 'crimson_3' after 'crimson_2';
