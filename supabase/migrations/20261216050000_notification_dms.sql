-- Discord DMs for site notifications: replies, @mentions of you (not of your team) and playoff news
-- (seeded, semifinal/final, champions). Match reminders aren't DMed: the bot already pings the team
-- channels. Each scheduler pass (discord-scheduler, notice_dms.ts) claims a batch and sends one DM
-- per person bundling what's new; a notice read on the site before the pass is never DMed.
-- Players turn it off on My Profile (profiles.discord_dms).

alter table public.profiles add column discord_dms boolean not null default true;
grant select (discord_dms) on public.profiles to authenticated;
grant update (discord_dms) on public.profiles to authenticated;

-- Set when the DM went out, or when it was decided not to send one (read, not a DM kind, turned
-- off, no Discord account, closed DMs).
alter table public.notifications add column dm_at timestamptz;
-- Nothing from before this migration is DMed (no surprise burst when it goes live).
update public.notifications set dm_at = now() where dm_at is null;
create index notifications_dm_pending_idx on public.notifications (created_at) where dm_at is null;

/** Whether a notice is one we DM: replies, your own mentions (not a team's), playoff news. */
create function public.notice_dm_kind(p_kind text, p_ref_key text, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_kind in ('comment_reply', 'playoff_seeded', 'playoff_match', 'champion') then true
    when p_kind = 'comment_mention' then exists (
      select 1 from public.match_comment_mentions m
       where m.user_id = p_user
         and m.comment_id::text = split_part(p_ref_key, ':', 2))
    else false
  end;
$$;
revoke all on function public.notice_dm_kind(text, text, uuid) from public, anon, authenticated;

/**
 * Claim notices to DM (service role). Notices at least p_min_age old and not yet handled are
 * settled here: read ones, other kinds, people who turned DMs off or have no Discord id are marked
 * handled with nothing sent; the rest come back grouped per person (at most p_people) and are
 * marked handled now, so overlapping passes never DM twice (notice_dm_release() undoes a failure).
 */
create function public.notice_dm_claim(p_people int default 25, p_min_age interval default interval '2 minutes')
returns table (user_id uuid, discord_id text, notices jsonb)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
begin
  perform pg_advisory_xact_lock(hashtext('notice_dm_claim'));

  update public.notifications n set dm_at = now()
    from public.profiles p
   where n.dm_at is null and p.id = n.user_id and n.created_at <= now() - p_min_age
     and (n.read_at is not null or not p.discord_dms or p.discord_id is null
          or not public.notice_dm_kind(n.kind, n.ref_key, n.user_id));

  return query
  with due as (
    select n.user_id, min(n.created_at) as first_at
      from public.notifications n
     where n.dm_at is null and n.created_at <= now() - p_min_age
     group by n.user_id
     order by min(n.created_at)
     limit greatest(p_people, 0)
  ),
  claimed as (
    update public.notifications n set dm_at = now()
      from due d
     where n.user_id = d.user_id and n.dm_at is null and n.created_at <= now() - p_min_age
    returning n.*
  )
  select c.user_id, p.discord_id,
         jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'title', c.title, 'body', c.body,
                                      'link', c.link, 'event_at', c.event_at, 'created_at', c.created_at)
                   order by c.created_at)
    from claimed c
    join public.profiles p on p.id = c.user_id
   group by c.user_id, p.discord_id;
end;
$$;
revoke all on function public.notice_dm_claim(int, interval) from public, anon, authenticated;
grant execute on function public.notice_dm_claim(int, interval) to service_role;

/** Put claimed notices back (a DM failed for a reason worth retrying). */
create function public.notice_dm_release(p_ids uuid[])
returns void
language sql
security definer
set search_path = ''
as $$
  update public.notifications set dm_at = null where id = any(p_ids) and read_at is null;
$$;
revoke all on function public.notice_dm_release(uuid[]) from public, anon, authenticated;
grant execute on function public.notice_dm_release(uuid[]) to service_role;
