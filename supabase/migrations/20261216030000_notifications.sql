-- Site notifications and @mentions (Dec 16, 2026). The bell in the site header lists:
--   * comment_reply    someone replied to your match comment
--   * comment_mention  someone @mentioned you in a match comment
--   * match_reminder   your team plays within 24 hours / within the hour (the roster and approved
--                      emergency subs; the Discord bot keeps its own team-channel reminders)
--   * playoff_seeded   your team made the playoffs (seed, quarterfinal opponent, the night)
--   * playoff_match    your team reached a semifinal or the final
--   * champion         your team won the season
-- Comment notices come from a trigger on match_comments. Everything about matches comes from a
-- scheduled job (hsl-notifications, every 5 minutes): nothing hangs off the matches table, so
-- results never depend on it. Each notice has a ref_key, unique per person, so a job pass or an
-- edit never repeats one. Old notices are pruned after 90 days.
-- Mentions: "@name" (the Activision ID without its number) when only one player has that name,
-- or "@name#1234567" for the full ID. Up to 5 people per comment, never yourself. Activision IDs
-- are public, so a mention never shows a Discord name to signed-out readers.

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('comment_reply', 'comment_mention', 'match_reminder', 'playoff_seeded', 'playoff_match', 'champion')),
  -- What makes it unique for this person (one per comment, match reminder, season...).
  ref_key text not null,
  title text not null check (char_length(title) <= 200),
  body text check (body is null or char_length(body) <= 300),
  link text check (link is null or link ~ '^/'),
  image_url text,
  -- When the thing happens (a match start), shown in the viewer's time.
  event_at timestamptz,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  unique (user_id, ref_key)
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);
create index notifications_ref_idx on public.notifications (ref_key);
alter table public.notifications enable row level security;
revoke all on public.notifications from anon, authenticated;
grant select on public.notifications to authenticated;
create policy "notifications: own read" on public.notifications
  for select to authenticated using (user_id = (select auth.uid()));
comment on table public.notifications is
  'Site notifications (the header bell). Own rows only; written by triggers and notifications_tick(); read state through mark_notifications_read().';

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'notifications') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end;
$$;

/** Mark some (or all, p_ids null) of your notifications read. Returns how many changed. */
create function public.mark_notifications_read(p_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  update public.notifications set read_at = now()
   where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke all on function public.mark_notifications_read(uuid[]) from public, anon;
grant execute on function public.mark_notifications_read(uuid[]) to authenticated;

/** Short display name for notices: the Activision ID without its number, else the Discord name. */
create function public.notice_name(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(nullif(split_part(p.activision_id, '#', 1), ''), p.discord_username, 'Someone')
    from public.profiles p where p.id = p_user;
$$;
revoke all on function public.notice_name(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Mentions
-- ---------------------------------------------------------------------------------------------
/**
 * The people a text @mentions: "@name#1234567" (full Activision ID) or "@name" when exactly one
 * player has that name; never p_author; at most 5. Mirrors mentionTokens() in lib/matchComments.ts.
 */
create function public.comment_mentions(p_body text, p_author uuid)
returns table (user_id uuid, handle text)
language sql
stable
security definer
set search_path = ''
as $$
  with toks as (
    select t.tok, min(t.n) as n
      from (select lower(rtrim(m[1], '.-')) as tok, row_number() over () as n
              from regexp_matches(coalesce(p_body, ''), '@([^\s@,;:!?()<>"''\[\]{}]+)', 'g') as m) t
     where t.tok <> ''
     group by t.tok
  ),
  hits as (
    select t.tok, t.n,
           coalesce((select p.id from public.profiles p where lower(p.activision_id) = t.tok limit 1),
                    (select (array_agg(p.id))[1] from public.profiles p
                      where lower(split_part(p.activision_id, '#', 1)) = t.tok
                     having count(*) = 1)) as uid
      from toks t
  )
  select distinct on (h.uid) h.uid, h.tok
    from hits h
   where h.uid is not null and h.uid is distinct from p_author
   order by h.uid, h.n
   limit 5;
$$;
revoke all on function public.comment_mentions(text, uuid) from public, anon, authenticated;

create table public.match_comment_mentions (
  comment_id uuid not null references public.match_comments (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- As typed, lower case ("cowboy27" or "cowboy27#8440967"), for drawing the link.
  handle text not null,
  primary key (comment_id, user_id)
);
create index match_comment_mentions_user_idx on public.match_comment_mentions (user_id);
alter table public.match_comment_mentions enable row level security;
revoke all on public.match_comment_mentions from anon, authenticated;

/**
 * After a comment is posted, edited, deleted or restored: keep its mentions and notices in step.
 * New: the parent's author gets a reply notice, each mentioned person a mention notice (not both).
 * Edit: newly mentioned people are told. Deleted or removed: its mentions and notices go.
 * Restored: mentions come back without new notices.
 */
create function public.match_comments_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent_author uuid;
  v_actor text;
  v_link text;
  v_snippet text;
  v_avatar text;
begin
  if new.deleted_at is not null or new.author_id is null then
    delete from public.match_comment_mentions where comment_id = new.id;
    delete from public.notifications where ref_key in ('comment:' || new.id || ':reply', 'comment:' || new.id || ':mention');
    return null;
  end if;

  delete from public.match_comment_mentions where comment_id = new.id;
  insert into public.match_comment_mentions (comment_id, user_id, handle)
  select new.id, m.user_id, m.handle from public.comment_mentions(new.body, new.author_id) m;

  -- A restore puts the mentions back quietly.
  if tg_op = 'UPDATE' and old.deleted_at is not null then
    return null;
  end if;

  v_actor := public.notice_name(new.author_id);
  v_link := '/matches/' || new.match_id || '#comment-' || new.id;
  v_snippet := case when char_length(new.body) > 140 then left(new.body, 139) || '…' else new.body end;
  select p.avatar_url into v_avatar from public.profiles p where p.id = new.author_id;
  select c.author_id into v_parent_author from public.match_comments c where c.id = new.parent_id;

  if tg_op = 'INSERT' and v_parent_author is not null and v_parent_author <> new.author_id then
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
    values (v_parent_author, 'comment_reply', 'comment:' || new.id || ':reply',
            v_actor || ' replied to your comment', v_snippet, v_link, v_avatar)
    on conflict (user_id, ref_key) do nothing;
  end if;

  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  select m.user_id, 'comment_mention', 'comment:' || new.id || ':mention',
         v_actor || ' mentioned you in a comment', v_snippet, v_link, v_avatar
    from public.match_comment_mentions m
   where m.comment_id = new.id
     and m.user_id is distinct from v_parent_author
  on conflict (user_id, ref_key) do nothing;
  return null;
end;
$$;
revoke all on function public.match_comments_notify() from public, anon, authenticated;
create trigger match_comments_notify after insert or update of body, deleted_at on public.match_comments
  for each row execute function public.match_comments_notify();

-- The thread now says who each comment mentions (live comments only).
drop function public.match_comment_thread(uuid);
create function public.match_comment_thread(p_match uuid)
returns table (
  id uuid, parent_id uuid, author_id uuid, author_activision_id text, author_discord_username text,
  author_avatar_url text, author_is_player boolean, author_team_tag text, author_staff_role text,
  body text, created_at timestamptz, edited_at timestamptz, deleted boolean, removed_by_staff boolean,
  removed_reason text, removed_body text, mine boolean, mentions jsonb
)
language sql
stable
security definer
set search_path = ''
as $$
  with recursive shown as (
    select c.id, c.parent_id
      from public.match_comments c
     where c.match_id = p_match
       and ((c.deleted_at is null and c.author_id is not null)
            or (c.deleted_kind = 'staff' and c.author_id = auth.uid()))
    union
    select p.id, p.parent_id from public.match_comments p join shown s on p.id = s.parent_id
  ),
  viewer as (
    select auth.uid() as uid,
           (auth.uid() is not null and public.can_staff_match(p_match)) as staff
  )
  select c.id, c.parent_id,
         case when live then c.author_id end,
         case when live then p.activision_id end,
         case when live and v.uid is not null then p.discord_username end,
         case when live then p.avatar_url end,
         case when live then p.is_player else false end,
         case when live then (select t.tag from public.team_members tm join public.teams t on t.id = tm.team_id
                               where tm.user_id = c.author_id and tm.season_id = m.season_id and tm.left_at is null
                               order by tm.joined_at desc limit 1) end,
         case when live then (select r.role::text from public.staff_roles r where r.user_id = c.author_id
                               order by case r.role::text when 'owner' then 1 when 'admin' then 2 when 'integrity' then 3 else 4 end
                               limit 1) end,
         case when live then c.body end,
         c.created_at,
         case when live then c.edited_at end,
         not live,
         c.deleted_kind = 'staff',
         case when c.deleted_kind = 'staff' and (v.staff or c.author_id = v.uid) then c.removed_reason end,
         case when c.deleted_kind = 'staff' and v.staff then c.body end,
         c.author_id is not null and c.author_id = v.uid,
         case when live then coalesce((select jsonb_agg(jsonb_build_object('id', mm.user_id, 'handle', mm.handle, 'is_player', mp.is_player))
                                         from public.match_comment_mentions mm
                                         join public.profiles mp on mp.id = mm.user_id
                                        where mm.comment_id = c.id), '[]'::jsonb)
              else '[]'::jsonb end
    from public.match_comments c
    join public.matches m on m.id = c.match_id
    cross join viewer v
    cross join lateral (select c.deleted_at is null and c.author_id is not null as live) l
    left join public.profiles p on p.id = c.author_id
   where c.id in (select s.id from shown s)
   order by c.created_at, c.id;
$$;
revoke all on function public.match_comment_thread(uuid) from public;
grant execute on function public.match_comment_thread(uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Match reminders and playoff notices (the scheduled job)
-- ---------------------------------------------------------------------------------------------
/** Active, non-emergency roster of a team. */
create function public.notice_team_members(p_team uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select tm.user_id from public.team_members tm
   where tm.team_id = p_team and tm.left_at is null and not tm.is_emergency;
$$;
revoke all on function public.notice_team_members(uuid) from public, anon, authenticated;

/** One pass: match reminders, playoff notices, pruning. Returns how many notices were added. */
create function public.notifications_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer := 0;
  v_rows integer;
  r record;
  b record;
  i integer;
  v_kind text;
  v_champ uuid;
begin
  -- Reminders: matches with an agreed time in the next 24 hours; "within the hour" from 65 minutes.
  -- The time is part of the key, so a moved match is reminded again.
  for r in
    select m.id, m.scheduled_at, m.home_team_id, m.away_team_id, h.tag as htag, a.tag as atag,
           h.logo_url as hlogo, a.logo_url as alogo
      from public.matches m
      join public.teams h on h.id = m.home_team_id
      join public.teams a on a.id = m.away_team_id
     where m.status in ('scheduled', 'checkin_open') and not m.time_tbd
       and m.scheduled_at > now() and m.scheduled_at <= now() + interval '24 hours'
  loop
    v_kind := case when r.scheduled_at <= now() + interval '65 minutes' then '1h' else '24h' end;
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select u.uid, 'match_reminder',
           format('match:%s:%s:%s', r.id, v_kind, extract(epoch from r.scheduled_at)::bigint),
           case v_kind when '1h' then 'Starting soon: ' else 'Match coming up: ' end || r.htag || ' vs ' || r.atag,
           case v_kind when '1h' then 'Check-in opens 15 minutes before the start.' else 'Your team plays within 24 hours.' end,
           '/matches/' || r.id,
           case when u.team = r.home_team_id then r.hlogo else r.alogo end,
           r.scheduled_at
      from (select x.uid, r.home_team_id as team from public.notice_team_members(r.home_team_id) as x(uid)
            union
            select x.uid, r.away_team_id from public.notice_team_members(r.away_team_id) as x(uid)
            union
            select rr.user_id, rr.team_id from public.roster_requests rr
             where rr.match_id = r.id and rr.type = 'emergency_sub' and rr.status = 'approved') u
    on conflict (user_id, ref_key) do nothing;
    get diagnostics v_rows = row_count;
    v_n := v_n + v_rows;
  end loop;

  -- Playoffs of the running season.
  for b in
    select pb.season_id, pb.seeds, pb.deadlines, s.name as season_name
      from public.playoff_brackets pb
      join public.seasons s on s.id = pb.season_id
     where s.status in ('regular', 'playoffs')
  loop
    -- Seeded: seed i plays seed 9 - i in the quarterfinals.
    for i in 1..8 loop
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
      select x.uid, 'playoff_seeded', 'playoffs:' || b.season_id || ':seeded',
             'You''re in the playoffs',
             format('%s is seed %s. Quarterfinal vs %s.', t.tag, i, o.tag),
             '/playoffs', t.logo_url, (b.deadlines ->> 'start')::timestamptz
        from public.teams t
        join public.teams o on o.id = b.seeds[9 - i]
        cross join lateral public.notice_team_members(t.id) as x(uid)
       where t.id = b.seeds[i]
      on conflict (user_id, ref_key) do nothing;
      get diagnostics v_rows = row_count;
      v_n := v_n + v_rows;
    end loop;

    -- Through to a semifinal or the final.
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
    select x.uid, 'playoff_match', 'pmatch:' || m.id,
           case when m.bracket_slot = 'F' then 'Final: ' else 'Semifinal: ' end || h.tag || ' vs ' || a.tag,
           format('Your team advanced. Best of %s.', m.best_of),
           '/matches/' || m.id,
           case when side.team = m.home_team_id then h.logo_url else a.logo_url end,
           case when m.time_tbd then null else m.scheduled_at end
      from public.matches m
      join public.teams h on h.id = m.home_team_id
      join public.teams a on a.id = m.away_team_id
      cross join lateral (values (m.home_team_id), (m.away_team_id)) as side(team)
      cross join lateral public.notice_team_members(side.team) as x(uid)
     where m.season_id = b.season_id and m.stage = 'playoff' and m.bracket_slot in ('SF1', 'SF2', 'F')
       and m.status <> 'cancelled'
    on conflict (user_id, ref_key) do nothing;
    get diagnostics v_rows = row_count;
    v_n := v_n + v_rows;

    v_champ := public.season_champion(b.season_id);
    if v_champ is not null then
      insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
      select x.uid, 'champion', 'champion:' || b.season_id, 'Champions!',
             format('%s won %s. Congratulations.', t.name, b.season_name), '/playoffs', t.logo_url
        from public.teams t
        cross join lateral public.notice_team_members(t.id) as x(uid)
       where t.id = v_champ
      on conflict (user_id, ref_key) do nothing;
      get diagnostics v_rows = row_count;
      v_n := v_n + v_rows;
    end if;
  end loop;

  delete from public.notifications where created_at < now() - interval '90 days';
  return v_n;
end;
$$;
revoke all on function public.notifications_tick() from public, anon, authenticated;

select cron.schedule('hsl-notifications', '*/5 * * * *', $cron$set statement_timeout = '20s'; select public.notifications_tick()$cron$);
