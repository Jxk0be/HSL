-- Calling cards got levels after players had already picked theirs. Once, now: everyone wearing a card
-- above their level gets Contour (level 1) instead, and the site tells them with a banner they can dismiss.
-- Later level changes still leave the card a player has on alone (profiles_calling_card_valid).

-- One row = one banner still to show. The player deletes it by dismissing the banner.
create table public.calling_card_resets (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  card_name text not null,
  min_level smallint not null,
  created_at timestamptz not null default now()
);
alter table public.calling_card_resets enable row level security;
revoke all on public.calling_card_resets from anon, authenticated;
grant select, delete on public.calling_card_resets to authenticated;
create policy "calling_card_resets: own read" on public.calling_card_resets for select to authenticated
  using (user_id = (select auth.uid()));
create policy "calling_card_resets: own dismiss" on public.calling_card_resets for delete to authenticated
  using (user_id = (select auth.uid()));

do $$
begin
  -- A card change means nothing to Discord.
  perform set_config('hal.quiet_sync', 'on', true);

  with cards as (
    select id::text as id, name, min_level from public.calling_cards
    union all
    select id, name, min_level from public.builtin_calling_cards
  )
  insert into public.calling_card_resets (user_id, card_name, min_level)
  select p.id, c.name, c.min_level
  from public.profiles p
  join cards c on c.id = p.calling_card
  left join public.player_progress pp on pp.user_id = p.id
  where c.min_level > coalesce(pp.level, 1);

  update public.profiles p set calling_card = 'contour'
  from public.calling_card_resets r where r.user_id = p.id;

  perform set_config('hal.quiet_sync', '', true);
end;
$$;
