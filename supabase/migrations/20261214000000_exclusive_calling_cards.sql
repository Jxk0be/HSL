-- Exclusive calling cards: only the players Staff choose (Control center → Calling cards) can equip one.
-- Levels don't apply to them. The first is the prize for winning the Season 1 playoff pick'em.

alter table public.calling_cards add column exclusive boolean not null default false;
comment on column public.calling_cards.exclusive is 'Only players in calling_card_holders can equip it; min_level is ignored.';

-- user_id points at auth.users, not profiles: a second path between exposed tables would make
-- PostgREST embeds ambiguous (see season_champion_no_fk).
create table public.calling_card_holders (
  id uuid primary key default gen_random_uuid(),
  card_id uuid not null references public.calling_cards (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  granted_by uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint calling_card_holders_once unique (card_id, user_id)
);
create index calling_card_holders_user_idx on public.calling_card_holders (user_id);
create index calling_card_holders_granted_by_idx on public.calling_card_holders (granted_by);

alter table public.calling_card_holders enable row level security;
revoke all on public.calling_card_holders from anon, authenticated;
grant select, delete on public.calling_card_holders to authenticated;
grant insert (card_id, user_id) on public.calling_card_holders to authenticated;
create policy "calling_card_holders: own and admins read" on public.calling_card_holders for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
create policy "calling_card_holders: admins give" on public.calling_card_holders for insert to authenticated
  with check ((select public.is_admin()));
create policy "calling_card_holders: admins take back" on public.calling_card_holders for delete to authenticated
  using ((select public.is_admin()));
create trigger audit_staff_change after insert or update or delete on public.calling_card_holders
  for each row execute function public.audit_staff_change();

-- Taking an exclusive card back also takes it off the player (a derived write: not audited per profile).
create function public.calling_card_holders_unequip()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_internal text := coalesce(current_setting('hal.internal', true), '');
  v_quiet text := coalesce(current_setting('hal.quiet_sync', true), '');
  v_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  if not exists (select 1 from public.calling_cards c where c.id = old.card_id and c.exclusive) then
    return old;
  end if;
  perform set_config('hal.internal', 'on', true), set_config('hal.quiet_sync', 'on', true), set_config('hal.no_audit', 'on', true);
  update public.profiles set calling_card = null where id = old.user_id and calling_card = old.card_id::text;
  perform set_config('hal.internal', v_internal, true), set_config('hal.quiet_sync', v_quiet, true), set_config('hal.no_audit', v_audit, true);
  return old;
end;
$$;
revoke execute on function public.calling_card_holders_unequip() from public, anon, authenticated;
create trigger calling_card_holders_unequip after delete on public.calling_card_holders
  for each row execute function public.calling_card_holders_unequip();

-- As before (calling_card_levels), plus exclusive cards.
create or replace function public.profiles_calling_card_valid()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_needs integer := 1;
  v_level integer;
  v_exclusive boolean;
begin
  if new.calling_card is null or (tg_op = 'UPDATE' and new.calling_card is not distinct from old.calling_card) then
    return new;
  end if;
  if new.calling_card ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select c.min_level, c.exclusive into v_needs, v_exclusive from public.calling_cards c where c.id = new.calling_card::uuid and c.active;
    if not found then
      raise exception 'That calling card is not available any more. Pick another one.' using errcode = 'P0001';
    end if;
    if v_exclusive then
      if not exists (select 1 from public.calling_card_holders h where h.card_id = new.calling_card::uuid and h.user_id = new.id) then
        raise exception 'That calling card is exclusive. Only players it was given to can use it.' using errcode = 'P0001';
      end if;
      return new;
    end if;
  else
    -- Anything that isn't a card has no row here and is refused by profiles_calling_card_check.
    select b.min_level into v_needs from public.builtin_calling_cards b where b.id = new.calling_card;
  end if;
  if v_needs > 1 then
    select pp.level into v_level from public.player_progress pp where pp.user_id = new.id;
    v_level := coalesce(v_level, 1);
    if v_level < v_needs then
      raise exception 'That calling card needs level %. You''re level %.', v_needs, v_level using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

-- Audit feed: "calling card Season 1 Oracle for jake".
do $$
declare
  v text := pg_get_functiondef('public.audit_row_label(text, text, jsonb)'::regprocedure);
  v_new text;
begin
  v_new := replace(v, $a$    when 'builtin_calling_cards' then$a$,
    $b$    when 'calling_card_holders' then
      v_label := format('calling card %s for %s',
        coalesce((select c.name from public.calling_cards c where c.id = public.try_uuid(p_data ->> 'card_id')), '(deleted)'),
        coalesce((select p.discord_username from public.profiles p where p.id = public.try_uuid(p_data ->> 'user_id')), 'a player'));
    when 'builtin_calling_cards' then$b$);
  if v_new = v then raise exception 'audit_row_label: patch point not found'; end if;
  execute v_new;
end;
$$;

-- The Season 1 pick'em prize. The art is a placeholder (scripts/render-pickem-card.py); Staff can replace it
-- with Edit → Replace image.
insert into public.calling_cards (id, name, rarity, description, image_url, image_small_url, exclusive)
values (
  '5e1f0001-0c1e-4a11-9b0c-0000000000a1', 'Season 1 Oracle', 'legendary',
  'One of one. Given to whoever called the Season 1 playoffs best in the HSL pick''em.',
  'https://scyhqkkyuvtdojxyffzj.supabase.co/storage/v1/object/public/calling-cards/5e1f0001-0c1e-4a11-9b0c-0000000000a1/card-1.webp',
  'https://scyhqkkyuvtdojxyffzj.supabase.co/storage/v1/object/public/calling-cards/5e1f0001-0c1e-4a11-9b0c-0000000000a1/card-1-sm.webp',
  true
);
