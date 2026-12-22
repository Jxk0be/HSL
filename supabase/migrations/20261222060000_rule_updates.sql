-- Rule changes go to #announcements with @everyone (rules 14.1-14.2). The site build publishes
-- /rule-changes.json (the rulebook's "Recent changes"); the scheduler reads it every pass and
-- claims entries it hasn't posted. One row; service role only.
--   seen       ids of entries already announced (date + rule numbers)
--   rule_hash  hash of the rule text, to notice a rule that changed without an entry
create table public.discord_rule_updates (
  id smallint primary key default 1 check (id = 1),
  seen text[] not null,
  rule_hash text not null,
  updated_at timestamptz not null default now()
);
alter table public.discord_rule_updates enable row level security;
revoke all on public.discord_rule_updates from anon, authenticated;

-- The rulebook as it is today counts as announced, so going live posts nothing old.
insert into public.discord_rule_updates (seen, rule_hash) values (array[
  'Dec 16, 2026|3.14,3.2,3.4,4.4',
  'Dec 14, 2026|5.6',
  'Dec 14, 2026|4.2,4.3',
  'Dec 14, 2026|6.1,6.8',
  'Dec 12, 2026|3.10',
  'Dec 11, 2026|6.4',
  'Dec 10, 2026|5.3,5.8,8.2',
  'Dec 10, 2026|3.10,4.3,5.2,5.3,5.8,6.1,6.6,6.8,8.2',
  'Dec 8, 2026|11.6,13.1',
  'Dec 5, 2026|3.9',
  'Dec 5, 2026|13.3,13.4',
  'Dec 4, 2026|2.1,2.6',
  'Dec 3, 2026|Rulebook adopted.'
], '04f418854cf89d11852709ad5c3b9a30acdb81dd5e8963d2b1903bd7a6e1854a');

-- Marks the given entries and rule text as seen and returns what was new:
-- { new: [ids], text_changed }. The row lock keeps overlapping runs from posting twice.
create function public.rule_updates_claim(p_ids text[], p_hash text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.discord_rule_updates;
  v_new text[];
begin
  select * into r from public.discord_rule_updates where id = 1 for update;
  select coalesce(array_agg(x), '{}') into v_new
    from (select distinct x from unnest(p_ids) x where x is not null and x <> all (r.seen)) q;
  if cardinality(v_new) > 0 or r.rule_hash is distinct from p_hash then
    update public.discord_rule_updates
       set seen = r.seen || v_new, rule_hash = p_hash, updated_at = now()
     where id = 1;
  end if;
  return jsonb_build_object('new', to_jsonb(v_new), 'text_changed', r.rule_hash is distinct from p_hash);
end;
$$;

-- Puts entries back when Discord refused the post, so the next pass tries again.
create function public.rule_updates_release(p_ids text[])
returns void
language sql
security definer
set search_path = ''
as $$
  update public.discord_rule_updates
     set seen = array(select x from unnest(seen) x where x <> all (p_ids)), updated_at = now()
   where id = 1;
$$;

revoke all on function public.rule_updates_claim(text[], text), public.rule_updates_release(text[]) from public, anon, authenticated;
grant execute on function public.rule_updates_claim(text[], text), public.rule_updates_release(text[]) to service_role;
