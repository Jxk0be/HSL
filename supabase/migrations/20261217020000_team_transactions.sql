-- Transactions: a public feed of roster moves on approved teams (site /transactions and the
-- #transactions Discord channel). Kinds:
--   approved  a team is approved for its season (user = the captain)
--   joined    someone joins an approved team as a starter or sub (role)
--   manager   someone becomes an approved team's manager (joined as manager, or switched to it)
--   left      a player leaves an approved team on their own
--   released  a captain or Staff takes a player off an approved team (by_staff = Staff did it)
--   captain   an approved team has a new captain (prev_user = the old one)
--   departed  only from the backfill below: an earlier drop where we can't tell who did it
-- Rows come from after-triggers on teams and team_members that never raise (a failure is a
-- warning, so a roster move can't break because of the feed). Emergency subs, CSV import claims,
-- the import itself and team deletion are left out. Derived data: no audit trigger.
create table public.team_transactions (
  id bigint generated always as identity primary key,
  season_id uuid not null references public.seasons (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,
  kind text not null check (kind in ('approved', 'joined', 'manager', 'left', 'released', 'captain', 'departed')),
  user_id uuid references public.profiles (id) on delete set null,
  prev_user_id uuid references public.profiles (id) on delete set null,
  role public.member_role,
  by_staff boolean not null default false,
  created_at timestamptz not null default now(),
  discord_posted_at timestamptz
);
create index team_transactions_season_idx on public.team_transactions (season_id, id desc);
create index team_transactions_team_idx on public.team_transactions (team_id, id desc);
create index team_transactions_unposted_idx on public.team_transactions (id) where discord_posted_at is null;
alter table public.team_transactions enable row level security;
revoke all on public.team_transactions from anon, authenticated;

-- Staff acting on a team they aren't on (Admin, Staff or Integrity Director; never the bot).
create function public.transaction_by_staff(p_team_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null
     and (public.is_admin() or public.is_integrity())
     and not exists (
       select 1 from public.team_members tm
        where tm.team_id = p_team_id and tm.user_id = (select auth.uid())
          and tm.left_at is null and not tm.is_emergency
     );
$$;
revoke all on function public.transaction_by_staff(uuid) from public, anon, authenticated;

create function public.transaction_quiet()
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(current_setting('hal.import', true), '') = 'on'
      or coalesce(current_setting('hal.import_claim', true), '') = 'on'
      or coalesce(current_setting('hal.team_delete', true), '') = 'on';
$$;
revoke all on function public.transaction_quiet() from public, anon, authenticated;

create function public.team_members_transaction()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_team record;
  v_actor uuid := (select auth.uid());
  v_kind text;
  v_role public.member_role;
begin
  begin
    if new.is_emergency or public.transaction_quiet() then
      return null;
    end if;
    select t.id, t.season_id, t.status into v_team from public.teams t where t.id = new.team_id;
    if v_team.id is null or v_team.status <> 'approved' then
      return null;
    end if;

    if tg_op = 'INSERT' then
      if new.left_at is not null then
        return null;
      end if;
      v_kind := case when new.role = 'manager' then 'manager' else 'joined' end;
      v_role := new.role;
    elsif old.left_at is null and new.left_at is not null then
      v_kind := case when v_actor = new.user_id then 'left' else 'released' end;
      v_role := old.role;
    elsif new.left_at is null and old.role <> 'manager' and new.role = 'manager' then
      v_kind := 'manager';
      v_role := new.role;
    else
      return null;
    end if;

    insert into public.team_transactions (season_id, team_id, kind, user_id, role, by_staff)
    values (v_team.season_id, v_team.id, v_kind, new.user_id, v_role,
            v_kind <> 'left' and public.transaction_by_staff(v_team.id));
  exception when others then
    raise warning 'team_members_transaction: %', sqlerrm;
  end;
  return null;
end;
$$;
revoke all on function public.team_members_transaction() from public, anon, authenticated;

-- "zz_" so it runs after the other after-triggers on the same table.
create trigger zz_team_members_transaction
  after insert or update of left_at, role on public.team_members
  for each row execute function public.team_members_transaction();

create function public.teams_transaction()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  begin
    if public.transaction_quiet() or new.status <> 'approved' then
      return null;
    end if;
    if old.status is distinct from 'approved' then
      insert into public.team_transactions (season_id, team_id, kind, user_id, by_staff)
      values (new.season_id, new.id, 'approved', new.captain_id, public.transaction_by_staff(new.id));
    elsif new.captain_id is distinct from old.captain_id and new.captain_id is not null then
      insert into public.team_transactions (season_id, team_id, kind, user_id, prev_user_id, by_staff)
      values (new.season_id, new.id, 'captain', new.captain_id, old.captain_id, public.transaction_by_staff(new.id));
    end if;
  exception when others then
    raise warning 'teams_transaction: %', sqlerrm;
  end;
  return null;
end;
$$;
revoke all on function public.teams_transaction() from public, anon, authenticated;

create trigger zz_teams_transaction
  after update of status, captain_id on public.teams
  for each row execute function public.teams_transaction();

-- Public feed, newest first. Activision IDs only (never Discord names or ids), like the other
-- public lists. p_before pages: pass the smallest id you have.
create function public.team_transactions_feed(
  p_season_id uuid default null,
  p_team_id uuid default null,
  p_limit integer default 50,
  p_before bigint default null
)
returns table (
  id bigint,
  kind text,
  created_at timestamptz,
  season_id uuid,
  season_name text,
  team_id uuid,
  team_name text,
  team_tag text,
  team_logo_url text,
  user_id uuid,
  user_name text,
  user_avatar_url text,
  prev_user_id uuid,
  prev_user_name text,
  role public.member_role,
  by_staff boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select x.id, x.kind, x.created_at, x.season_id, s.name, t.id, t.name, t.tag, t.logo_url,
         x.user_id, u.activision_id, u.avatar_url,
         x.prev_user_id, pu.activision_id,
         x.role, x.by_staff
    from public.team_transactions x
    join public.teams t on t.id = x.team_id
    join public.seasons s on s.id = x.season_id
    left join public.profiles u on u.id = x.user_id
    left join public.profiles pu on pu.id = x.prev_user_id
   where (p_season_id is null or x.season_id = p_season_id)
     and (p_team_id is null or x.team_id = p_team_id)
     and (p_before is null or x.id < p_before)
   order by x.id desc
   limit greatest(1, least(coalesce(p_limit, 50), 100));
$$;
revoke all on function public.team_transactions_feed(uuid, uuid, integer, bigint) from public;
grant execute on function public.team_transactions_feed(uuid, uuid, integer, bigint) to anon, authenticated;

-- #transactions: the scheduler claims what's new (stamped before sending; released on failure).
-- Rows older than a day are stamped without posting, so setting the channel later doesn't dump a
-- backlog. Approvals carry the roster.
create function public.transactions_feed_claim(p_limit integer default 20)
returns table (
  id bigint,
  kind text,
  created_at timestamptz,
  season_name text,
  team_id uuid,
  team_name text,
  team_tag text,
  team_logo_url text,
  user_id uuid,
  user_name text,
  user_discord_id text,
  prev_user_name text,
  prev_discord_id text,
  role public.member_role,
  by_staff boolean,
  roster jsonb
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_ids bigint[];
begin
  perform pg_advisory_xact_lock(hashtext('transactions_feed_claim'));
  update public.team_transactions o
     set discord_posted_at = now()
   where o.discord_posted_at is null and o.created_at < now() - interval '1 day';

  select array_agg(q.id) into v_ids
    from (select x.id from public.team_transactions x
           where x.discord_posted_at is null
           order by x.id
           limit greatest(1, least(coalesce(p_limit, 20), 50))) q;
  if v_ids is null then
    return;
  end if;
  update public.team_transactions x set discord_posted_at = now() where x.id = any (v_ids);

  return query
  select x.id, x.kind, x.created_at, s.name, t.id, t.name, t.tag, t.logo_url,
         x.user_id, coalesce(u.activision_id, u.discord_username), u.discord_id,
         coalesce(pu.activision_id, pu.discord_username), pu.discord_id,
         x.role, x.by_staff,
         case when x.kind = 'approved' then (
           select coalesce(jsonb_agg(jsonb_build_object(
                    'name', coalesce(p.activision_id, p.discord_username, 'Player'),
                    'discord_id', p.discord_id,
                    'role', tm.role,
                    'captain', tm.user_id = t.captain_id)
                  order by (tm.user_id = t.captain_id) desc, tm.role, tm.joined_at), '[]'::jsonb)
             from public.team_members tm
             join public.profiles p on p.id = tm.user_id
            where tm.team_id = t.id and tm.left_at is null and not tm.is_emergency)
         end
    from public.team_transactions x
    join public.teams t on t.id = x.team_id
    join public.seasons s on s.id = x.season_id
    left join public.profiles u on u.id = x.user_id
    left join public.profiles pu on pu.id = x.prev_user_id
   where x.id = any (v_ids)
   order by x.id;
end;
$$;
revoke all on function public.transactions_feed_claim(integer) from public, anon, authenticated;
grant execute on function public.transactions_feed_claim(integer) to service_role;

create function public.transactions_feed_release(p_ids bigint[])
returns void
language sql
security definer
set search_path = ''
as $$
  update public.team_transactions set discord_posted_at = null where id = any (p_ids);
$$;
revoke all on function public.transactions_feed_release(bigint[]) from public, anon, authenticated;
grant execute on function public.transactions_feed_release(bigint[]) to service_role;

-- Backfill: earlier joins and drops on approved teams, already marked posted (no Discord flood).
-- Skips the captain's own join at team creation and the CSV import's roster.
insert into public.team_transactions (season_id, team_id, kind, user_id, role, created_at, discord_posted_at)
select t.season_id, t.id, case when tm.role = 'manager' then 'manager' else 'joined' end, tm.user_id, tm.role, tm.joined_at, now()
  from public.team_members tm
  join public.teams t on t.id = tm.team_id
 where t.status = 'approved' and not tm.is_emergency
   and tm.joined_at > t.created_at + interval '1 minute'
   and (t.imported_at is null or tm.joined_at > t.imported_at + interval '1 minute')
union all
select t.season_id, t.id, 'departed', tm.user_id, tm.role, tm.left_at, now()
  from public.team_members tm
  join public.teams t on t.id = tm.team_id
 where t.status = 'approved' and not tm.is_emergency and tm.left_at is not null
 order by 6;
