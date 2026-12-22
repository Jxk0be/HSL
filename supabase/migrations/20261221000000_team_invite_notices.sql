-- Team invites reach the player right away: a notice in the site's bell, and the Discord DM as soon
-- as the invite is saved (discord-sync 'invite_sent') instead of on the bot's next 5-minute pass.
-- The outbox row stays as the retry; the bot claims each DM in bot_events, so it's sent once.

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind in (
  'comment_reply', 'comment_mention', 'match_reminder', 'playoff_seeded', 'playoff_match', 'champion',
  'match_time_proposed', 'match_time_declined', 'match_time_set', 'team_application', 'team_invite'));
-- notice_dm_kind() leaves team_invite out on purpose: invites have their own DM with Accept / Decline.

create unique index bot_events_invite_once_idx
  on public.bot_events (kind)
  where match_id is null and kind like 'invite:%';

/** The bell notice for a pending invite. */
create function public.notice_team_invite(p_invite_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  select i.user_id, 'team_invite', 'invite:' || i.id,
         t.name || ' invited you to join',
         public.notice_name(i.invited_by) || ' wants you on the team'
           || case when i.role is null then '' else ' as a ' || i.role::text end
           || '. Accept or decline on your profile.',
         '/profile', t.logo_url
    from public.team_invites i
    join public.teams t on t.id = i.team_id
   where i.id = p_invite_id and i.status = 'pending'
  on conflict (user_id, ref_key) do nothing;
$$;
revoke all on function public.notice_team_invite(uuid) from public, anon, authenticated;

create or replace function public.team_invites_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' and new.status = 'pending' then
    perform public.enqueue_notification('team_invite_sent', jsonb_build_object('invite_id', new.id));
  elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status <> 'pending' then
    perform public.enqueue_notification('team_invite_closed', jsonb_build_object('invite_id', new.id, 'status', new.status));
  end if;

  -- The bell and the instant DM are extras: an error here must never stop an invite or an answer.
  begin
    if tg_op = 'INSERT' and new.status = 'pending' then
      perform public.notice_team_invite(new.id);
      perform public.discord_sync_enqueue('invite_sent', jsonb_build_object('invite_id', new.id));
    elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status in ('accepted', 'declined') then
      update public.notifications set read_at = now()
       where user_id = new.user_id and ref_key = 'invite:' || new.id and read_at is null;
    elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status <> 'pending' then
      -- Withdrawn or expired: there's nothing left to answer.
      delete from public.notifications where user_id = new.user_id and ref_key = 'invite:' || new.id;
    end if;
  exception when others then
    raise warning 'team_invites_notify: %', sqlerrm;
  end;
  return new;
end;
$$;
revoke execute on function public.team_invites_notify() from public, anon, authenticated;

-- Invites still waiting for an answer get their notice now (their DMs are already handled).
select public.notice_team_invite(i.id)
  from public.team_invites i
  join public.teams t on t.id = i.team_id and t.status <> 'removed'
  join public.seasons s on s.id = t.season_id and s.status in ('signups', 'regular', 'playoffs')
 where i.status = 'pending' and i.expires_at > now();
