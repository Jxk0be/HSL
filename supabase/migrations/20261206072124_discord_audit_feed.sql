-- #audit-log: the bot posts every manual staff action (Admin, Staff, Caster; never the bot's own
-- 'system' rows) with the same readable line as the public audit log. The scheduler reads the rows
-- after a cursor each pass (audit_feed_pending), posts them in batches and moves the cursor
-- (audit_feed_advance). The cursor starts at the newest row now, so history isn't re-posted.
create table public.discord_audit_feed (
  id smallint primary key default 1 check (id = 1),
  last_id bigint not null,
  updated_at timestamptz not null default now()
);
alter table public.discord_audit_feed enable row level security;
revoke all on public.discord_audit_feed from anon, authenticated;
insert into public.discord_audit_feed (last_id) select coalesce(max(id), 0) from public.audit_log;

create function public.audit_feed_pending(p_limit integer default 50)
returns table (id bigint, created_at timestamptz, actor_role text, action text, table_name text, summary text)
language sql
stable
security definer
set search_path = ''
as $$
  select a.id, a.created_at, a.actor_role, a.action, a.table_name,
         public.audit_summary(a.actor_role, p.discord_username, a.action, a.table_name, a.row_id, a.old_data, a.new_data)
    from public.audit_log a
    left join public.profiles p on p.id = a.actor_id
   where a.id > (select f.last_id from public.discord_audit_feed f where f.id = 1)
     and a.actor_role is distinct from 'system'
   order by a.id
   limit greatest(1, least(coalesce(p_limit, 50), 200));
$$;
revoke all on function public.audit_feed_pending(integer) from public, anon, authenticated;
grant execute on function public.audit_feed_pending(integer) to service_role;

create function public.audit_feed_advance(p_last_id bigint)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.discord_audit_feed
     set last_id = greatest(last_id, p_last_id), updated_at = now()
   where id = 1;
$$;
revoke all on function public.audit_feed_advance(bigint) from public, anon, authenticated;
grant execute on function public.audit_feed_advance(bigint) to service_role;
