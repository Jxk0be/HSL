-- Calling card levels (docs/achievements-levels-plan.md, step 6). Every card needs a level, 1 to 50. All
-- start at 1, so nothing changes until Staff set them.

alter table public.calling_cards
  add column min_level smallint not null default 1 constraint calling_cards_min_level_check check (min_level between 1 and 50);

-- The same setting for the built-in designs (config/callingCards.ts). Rows are only added or removed by a
-- migration, together with profiles_calling_card_check. The key is called id so the audit trigger finds it.
create table public.builtin_calling_cards (
  id text primary key,
  min_level smallint not null default 1 constraint builtin_calling_cards_min_level_check check (min_level between 1 and 50)
);
insert into public.builtin_calling_cards (id) values ('the-order'), ('zeroed-in'), ('contour');

alter table public.builtin_calling_cards enable row level security;
revoke all on public.builtin_calling_cards from anon, authenticated;
grant select on public.builtin_calling_cards to anon, authenticated;
grant update (min_level) on public.builtin_calling_cards to authenticated;
create policy "builtin_calling_cards: anyone reads" on public.builtin_calling_cards for select to anon, authenticated using (true);
create policy "builtin_calling_cards: admins edit" on public.builtin_calling_cards for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create trigger audit_staff_change after insert or update or delete on public.builtin_calling_cards
  for each row execute function public.audit_staff_change();

-- Checked only when the card changes: a player keeps the one they have on when its level goes up, their own
-- level drops or it is retired. Taking a card off always works. Both refusals are written for players (P0001).
create or replace function public.profiles_calling_card_valid()
returns trigger language plpgsql set search_path = '' as $$
declare
  v_needs integer := 1;
  v_level integer;
begin
  if new.calling_card is null or (tg_op = 'UPDATE' and new.calling_card is not distinct from old.calling_card) then
    return new;
  end if;
  if new.calling_card ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    select c.min_level into v_needs from public.calling_cards c where c.id = new.calling_card::uuid and c.active;
    if not found then
      raise exception 'That calling card is not available any more. Pick another one.' using errcode = 'P0001';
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

-- Audit feed: name the card. An update only records what changed, so look the name up.
do $$
declare
  v text := pg_get_functiondef('public.audit_row_label(text, text, jsonb)'::regprocedure);
  v_new text;
begin
  v_new := replace(v, $a$v_label := 'calling card ' || coalesce(p_data ->> 'name', left(coalesce(p_row_id, ''), 8));$a$,
    $b$v_label := 'calling card ' || coalesce(p_data ->> 'name', (select c.name from public.calling_cards c where c.id = v_id), left(coalesce(p_row_id, ''), 8));
    when 'builtin_calling_cards' then
      v_label := 'calling card ' || initcap(replace(p_row_id, '-', ' '));$b$);
  if v_new = v then raise exception 'audit_row_label: patch point not found'; end if;
  execute v_new;
end;
$$;
