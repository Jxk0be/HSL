-- Team managers (owner decision, Dec 16, 2026): a roster spot for someone who runs the team but isn't
-- one of its players. Enum value only: it can't be used in the transaction that adds it, so the rules
-- live in the next migration (team_managers).
alter type public.member_role add value if not exists 'manager';
