-- Uploaded calling cards (Dec 5, 2026).
-- Admins (is_admin(): Admin + Staff) upload raster calling cards in the Control center. Each card is
-- a row in calling_cards with two WebP files in the public calling-cards bucket at
-- {card_id}/card-<ts>.webp (1920×512) and {card_id}/card-<ts>-sm.webp (960×256), both 15:4 like
-- the built-in SVG cards. Players equip them through the same profiles.calling_card column: the
-- value is either a built-in id (config/callingCards.ts) or an uploaded card's uuid.
--   * Deactivated cards drop out of the picker; players who already have one keep it.
--   * Deleting a card clears it from every profile.
--   * Every staff write on calling_cards is audit-logged (audit_staff_change).

-- ---- Table --------------------------------------------------------------------------------
create table public.calling_cards (
  id uuid primary key default gen_random_uuid(),
  name text not null
    constraint calling_cards_name_check check (char_length(btrim(name)) between 2 and 40),
  rarity text not null default 'common'
    constraint calling_cards_rarity_check check (rarity in ('common', 'rare', 'epic', 'legendary')),
  description text
    constraint calling_cards_description_check check (description is null or char_length(description) <= 200),
  -- Only files in this project's calling-cards bucket (the site's CSP already allows the host).
  image_url text not null
    constraint calling_cards_image_url_check check (image_url ~ '^https://[^/]+/storage/v1/object/public/calling-cards/'),
  image_small_url text not null
    constraint calling_cards_image_small_url_check check (image_small_url ~ '^https://[^/]+/storage/v1/object/public/calling-cards/'),
  active boolean not null default true,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.calling_cards is
  'Admin-uploaded calling cards (15:4 WebP, large + small). profiles.calling_card holds a built-in id or one of these ids.';

create unique index calling_cards_name_key on public.calling_cards (lower(btrim(name)));
create index calling_cards_created_by_idx on public.calling_cards (created_by);

-- created_by / created_at are stamped by the server and never change.
create function public.calling_cards_stamp()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.name := btrim(new.name);
  new.description := nullif(btrim(coalesce(new.description, '')), '');
  if tg_op = 'INSERT' then
    new.created_by := (select auth.uid());
    new.created_at := now();
  else
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

create trigger calling_cards_stamp before insert or update on public.calling_cards
  for each row execute function public.calling_cards_stamp();

create trigger audit_staff_change after insert or update or delete on public.calling_cards
  for each row execute function public.audit_staff_change();

-- ---- RLS: public read, admin writes ---------------------------------------------------------
alter table public.calling_cards enable row level security;

revoke all on public.calling_cards from anon, authenticated;
grant select on public.calling_cards to anon, authenticated;
grant insert, update, delete on public.calling_cards to authenticated;

-- Anon has no EXECUTE on the helpers, so the read policy is plain.
create policy "calling_cards: anyone reads"
  on public.calling_cards for select to anon, authenticated
  using (true);

create policy "calling_cards: admins add"
  on public.calling_cards for insert to authenticated
  with check ((select public.is_admin()));

create policy "calling_cards: admins edit"
  on public.calling_cards for update to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

create policy "calling_cards: admins delete"
  on public.calling_cards for delete to authenticated
  using ((select public.is_admin()));

-- ---- profiles.calling_card: built-in ids or an uploaded card's id ------------------------------
alter table public.profiles drop constraint profiles_calling_card_check;
alter table public.profiles
  add constraint profiles_calling_card_check check (
    calling_card is null
    or calling_card in (
      'the-order', 'redline', 'grid-lock', 'zeroed-in', 'signal-lost',
      'ashfall', 'backdoor', 'contour', 'hex-plate', 'night-shift'
    )
    or calling_card ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  );

-- An uploaded card can only be equipped while it exists and is active. A player who already has
-- one keeps it if it is deactivated later (the value doesn't change, so this doesn't fire).
create function public.profiles_calling_card_valid()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.calling_card is null
     or new.calling_card !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.calling_card is not distinct from old.calling_card then
    return new;
  end if;
  if not exists (
    select 1 from public.calling_cards c where c.id = new.calling_card::uuid and c.active
  ) then
    raise exception 'That calling card is not available any more. Pick another one.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger profiles_calling_card_valid before insert or update of calling_card on public.profiles
  for each row execute function public.profiles_calling_card_valid();

-- Deleting a card unequips it everywhere (a derived write: not audited per profile).
create function public.calling_cards_unequip()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform set_config('hal.internal', 'on', true);
  update public.profiles set calling_card = null where calling_card = old.id::text;
  perform set_config('hal.internal', '', true);
  return old;
end;
$$;

revoke execute on function public.calling_cards_unequip() from public, anon, authenticated;

create trigger calling_cards_unequip after delete on public.calling_cards
  for each row execute function public.calling_cards_unequip();

-- ---- Storage: public bucket, admin-only writes ---------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('calling-cards', 'calling-cards', true, 2 * 1024 * 1024, array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

-- Public bucket: files are served by URL; no select policy, so listing stays closed.
create policy "calling-cards: admin uploads"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'calling-cards'
    and (select public.is_admin())
    and public.try_uuid((storage.foldername(name))[1]) is not null
  );

create policy "calling-cards: admin replaces"
  on storage.objects for update to authenticated
  using (bucket_id = 'calling-cards' and (select public.is_admin()));

create policy "calling-cards: admin deletes"
  on storage.objects for delete to authenticated
  using (bucket_id = 'calling-cards' and (select public.is_admin()));

-- ---- Audit feed label: "Staff jake added calling card Ashen Crown" -----------------------------
do $$
declare
  v text := pg_get_functiondef('public.audit_row_label(text, text, jsonb)'::regprocedure);
  v_new text;
begin
  v_new := replace(v, E'    when ''penalties'' then',
    E'    when ''calling_cards'' then\n      v_label := ''calling card '' || coalesce(p_data ->> ''name'', left(coalesce(p_row_id, ''''), 8));\n    when ''penalties'' then');
  if v_new = v then
    raise exception 'audit_row_label: patch point not found';
  end if;
  execute v_new;
end;
$$;
