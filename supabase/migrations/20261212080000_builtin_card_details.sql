-- Staff can edit a built-in calling card's name, rarity and description, not only its level. Before this
-- they were fixed in config/callingCards.ts, which now only holds the fallback until the list has loaded.

alter table public.builtin_calling_cards
  add column name text,
  add column rarity text not null default 'common'
    constraint builtin_calling_cards_rarity_check check (rarity in ('common', 'rare', 'epic', 'legendary')),
  add column description text
    constraint builtin_calling_cards_description_check check (description is null or char_length(description) <= 200);

update public.builtin_calling_cards b set name = v.name, description = v.description
from (values
  ('the-order', 'The Order', 'The hood, the glow, the crown. Reserved for the ones who run the league.'),
  ('zeroed-in', 'Zeroed In', 'Range rings and a steady reticle. Every shot counted.'),
  ('contour', 'Contour', 'Topographic lines from a map you know by heart.')
) v (id, name, description)
where b.id = v.id;

alter table public.builtin_calling_cards
  alter column name set not null,
  add constraint builtin_calling_cards_name_check check (char_length(btrim(name)) between 2 and 40);

grant update (name, rarity, description) on public.builtin_calling_cards to authenticated;

-- Audit feed: use the card's own name.
do $$
declare
  v text := pg_get_functiondef('public.audit_row_label(text, text, jsonb)'::regprocedure);
  v_new text;
begin
  v_new := replace(v, $a$v_label := 'calling card ' || initcap(replace(p_row_id, '-', ' '));$a$,
    $b$v_label := 'calling card ' || coalesce((select b.name from public.builtin_calling_cards b where b.id = p_row_id), initcap(replace(p_row_id, '-', ' ')));$b$);
  if v_new = v then raise exception 'audit_row_label: patch point not found'; end if;
  execute v_new;
end;
$$;
