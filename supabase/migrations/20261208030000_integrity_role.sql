-- Player Integrity (Dec 8, 2026), part 1: the Integrity Director role.
-- A new staff_roles value. Its own migration because a new enum value can't be used in the
-- transaction that adds it (part 2, integrity_reviews, uses it).
alter type public.staff_role add value if not exists 'integrity' after 'admin';
