-- Retire seven built-in calling cards (owner decision, Dec 8, 2026). Only The Order, Zeroed In and
-- Contour stay. Players who had a retired card get a random card instead: one of the remaining
-- built-ins or any active uploaded card. Uploaded cards are untouched.

update public.profiles p
set calling_card = pick.id
from (
  select p2.id as profile_id,
         (select c.id
            from (
              select x.id from unnest(array['the-order', 'zeroed-in', 'contour']) as x(id)
              union all
              select cc.id::text from public.calling_cards cc where cc.active
            ) c
           where p2.id is not null -- correlate so every player gets their own random pick
           order by random()
           limit 1) as id
    from public.profiles p2
   where p2.calling_card in ('redline', 'grid-lock', 'signal-lost', 'ashfall', 'backdoor', 'hex-plate', 'night-shift')
) pick
where p.id = pick.profile_id;

alter table public.profiles drop constraint profiles_calling_card_check;
alter table public.profiles
  add constraint profiles_calling_card_check check (
    calling_card is null
    or calling_card in ('the-order', 'zeroed-in', 'contour')
    or calling_card ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  );
