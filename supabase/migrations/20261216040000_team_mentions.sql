-- @mentions of teams in match comments: "@TAG" names a team of the match's season (case ignored)
-- and tells its active roster. A team tag wins over a player with the same short name (that
-- player can still be mentioned by full Activision ID). Purely additive: no match behavior changes.

/** The teams a text @mentions by tag, among the season's teams that aren't removed; at most 5. */
create function public.comment_team_mentions(p_body text, p_season uuid)
returns table (team_id uuid, handle text)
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
  )
  select tm.id, t.tok
    from toks t
    join public.teams tm on tm.season_id = p_season and lower(tm.tag) = t.tok and tm.status <> 'removed'
   order by t.n
   limit 5;
$$;
revoke all on function public.comment_team_mentions(text, uuid) from public, anon, authenticated;

create table public.match_comment_team_mentions (
  comment_id uuid not null references public.match_comments (id) on delete cascade,
  team_id uuid not null references public.teams (id) on delete cascade,
  -- As typed, lower case ("snt"), for drawing the link.
  handle text not null,
  primary key (comment_id, team_id)
);
create index match_comment_team_mentions_team_idx on public.match_comment_team_mentions (team_id);
alter table public.match_comment_team_mentions enable row level security;
revoke all on public.match_comment_team_mentions from anon, authenticated;

/**
 * After a comment is posted, edited, deleted or restored: keep its mentions and notices in step.
 * New: the parent's author gets a reply notice; each mentioned person a mention notice; each
 * mentioned team's roster a team mention notice (nobody gets two). Edit: newly mentioned people
 * and rosters are told. Deleted or removed: its mentions and notices go. Restored: mentions come
 * back without new notices.
 */
create or replace function public.match_comments_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_parent_author uuid;
  v_season uuid;
  v_actor text;
  v_link text;
  v_snippet text;
  v_avatar text;
begin
  if new.deleted_at is not null or new.author_id is null then
    delete from public.match_comment_mentions where comment_id = new.id;
    delete from public.match_comment_team_mentions where comment_id = new.id;
    delete from public.notifications where ref_key in ('comment:' || new.id || ':reply', 'comment:' || new.id || ':mention');
    return null;
  end if;

  select m.season_id into v_season from public.matches m where m.id = new.match_id;
  delete from public.match_comment_team_mentions where comment_id = new.id;
  insert into public.match_comment_team_mentions (comment_id, team_id, handle)
  select new.id, t.team_id, t.handle from public.comment_team_mentions(new.body, v_season) t;

  -- A tag means the team, so a player whose short name is that tag isn't mentioned by it.
  delete from public.match_comment_mentions where comment_id = new.id;
  insert into public.match_comment_mentions (comment_id, user_id, handle)
  select new.id, m.user_id, m.handle from public.comment_mentions(new.body, new.author_id) m
   where m.handle not in (select tm.handle from public.match_comment_team_mentions tm where tm.comment_id = new.id);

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

  -- Team rosters (the same key, so someone mentioned by name and by team hears once).
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  select distinct on (x.uid) x.uid, 'comment_mention', 'comment:' || new.id || ':mention',
         v_actor || ' mentioned ' || t.tag || ' in a comment', v_snippet, v_link, coalesce(t.logo_url, v_avatar)
    from public.match_comment_team_mentions tm
    join public.teams t on t.id = tm.team_id
    cross join lateral public.notice_team_members(tm.team_id) as x(uid)
   where tm.comment_id = new.id
     and x.uid <> new.author_id
     and x.uid is distinct from v_parent_author
   order by x.uid
  on conflict (user_id, ref_key) do nothing;
  return null;
end;
$$;

-- The thread's mentions now hold teams too: [{id, handle, kind: player|team, is_player}].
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
         case when live then coalesce((select jsonb_agg(jsonb_build_object('id', mm.user_id, 'handle', mm.handle, 'kind', 'player', 'is_player', mp.is_player))
                                         from public.match_comment_mentions mm
                                         join public.profiles mp on mp.id = mm.user_id
                                        where mm.comment_id = c.id), '[]'::jsonb)
                          || coalesce((select jsonb_agg(jsonb_build_object('id', tm.team_id, 'handle', tm.handle, 'kind', 'team', 'is_player', false))
                                         from public.match_comment_team_mentions tm
                                        where tm.comment_id = c.id), '[]'::jsonb)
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
