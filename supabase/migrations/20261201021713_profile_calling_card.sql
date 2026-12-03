-- Calling cards (owner, Nov 30 2026): a player equips one of the site's calling cards (designs in
-- apps/web/src/components/cards/CallingCard.vue, list in config/callingCards.ts) and it shows on
-- their public player page. Null = none. Keep the check list in step with callingCards.ts.
alter table public.profiles
  add column calling_card text
  constraint profiles_calling_card_check check (calling_card is null or calling_card in (
    'the-order', 'night-shift', 'grid-lock', 'ashfall', 'redline',
    'signal-lost', 'backdoor', 'zeroed-in', 'contour', 'hex-plate'));

-- Column privileges: profiles hides private columns, so new ones need explicit grants.
grant select (calling_card) on public.profiles to anon, authenticated;
grant update (calling_card) on public.profiles to authenticated;
