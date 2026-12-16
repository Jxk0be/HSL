-- Likes and dislikes on match comments. Nobody is notified. One vote per person per comment
-- (like, dislike or none); not on your own comment or a deleted one; signed in and not banned.
-- The thread returns the counts and the viewer's vote; the site lists the 3 most liked top-level
-- comments first, then the rest newest first. Purely additive: no match behavior changes.

create table public.match_comment_votes (
  comment_id uuid not null references public.match_comments (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  value smallint not null check (value in (1, -1)),
  voted_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
create index match_comment_votes_user_idx on public.match_comment_votes (user_id, voted_at);
alter table public.match_comment_votes enable row level security;
revoke all on public.match_comment_votes from anon, authenticated;

/**
 * Like (1), dislike (-1) or clear (0) your vote on a comment. Returns the new counts. 60 vote
 * changes a minute per person, so open pages aren't flooded with reloads.
 */
create function public.vote_match_comment(p_comment uuid, p_value int)
returns table (likes int, dislikes int, my_vote int)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid uuid := public.match_comment_writer();
  v_c public.match_comments;
begin
  if p_value is null or p_value not in (-1, 0, 1) then
    raise exception 'A vote is a like or a dislike' using errcode = 'P0001';
  end if;
  select * into v_c from public.match_comments c where c.id = p_comment;
  if v_c.id is null or v_c.deleted_at is not null or v_c.author_id is null then
    raise exception 'That comment is gone' using errcode = 'P0001';
  end if;
  if v_c.author_id = v_uid then
    raise exception 'You can''t vote on your own comment' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtext('comment_vote:' || v_uid));
  if (select count(*) from public.match_comment_votes v where v.user_id = v_uid and v.voted_at > now() - interval '1 minute') >= 60 then
    raise exception 'You''re voting too fast. Try again in a minute.' using errcode = 'P0001';
  end if;

  if p_value = 0 then
    delete from public.match_comment_votes v where v.comment_id = p_comment and v.user_id = v_uid;
  else
    insert into public.match_comment_votes (comment_id, user_id, value) values (p_comment, v_uid, p_value)
    on conflict (comment_id, user_id) do update set value = excluded.value, voted_at = now()
     where public.match_comment_votes.value <> excluded.value;
  end if;

  -- Open pages reload the thread (match_comment_activity is in realtime).
  insert into public.match_comment_activity (match_id, changed_at) values (v_c.match_id, now())
  on conflict (match_id) do update set changed_at = excluded.changed_at;

  return query
  select count(*) filter (where v.value = 1)::int, count(*) filter (where v.value = -1)::int,
         coalesce(max(v.value) filter (where v.user_id = v_uid), 0)::int
    from public.match_comment_votes v where v.comment_id = p_comment;
end;
$$;
revoke all on function public.vote_match_comment(uuid, int) from public, anon;
grant execute on function public.vote_match_comment(uuid, int) to authenticated;

-- The thread now carries likes, dislikes and the viewer's vote (live comments only).
drop function public.match_comment_thread(uuid);
create function public.match_comment_thread(p_match uuid)
returns table (
  id uuid, parent_id uuid, author_id uuid, author_activision_id text, author_discord_username text,
  author_avatar_url text, author_is_player boolean, author_team_tag text, author_staff_role text,
  body text, created_at timestamptz, edited_at timestamptz, deleted boolean, removed_by_staff boolean,
  removed_reason text, removed_body text, mine boolean, mentions jsonb,
  likes int, dislikes int, my_vote int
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
              else '[]'::jsonb end,
         case when live then coalesce(vt.likes, 0) else 0 end,
         case when live then coalesce(vt.dislikes, 0) else 0 end,
         case when live then coalesce(vt.mine, 0) else 0 end
    from public.match_comments c
    join public.matches m on m.id = c.match_id
    cross join viewer v
    cross join lateral (select c.deleted_at is null and c.author_id is not null as live) l
    left join public.profiles p on p.id = c.author_id
    left join lateral (select count(*) filter (where cv.value = 1)::int as likes,
                              count(*) filter (where cv.value = -1)::int as dislikes,
                              coalesce(max(cv.value) filter (where cv.user_id = v.uid), 0)::int as mine
                         from public.match_comment_votes cv where cv.comment_id = c.id) vt on true
   where c.id in (select s.id from shown s)
   order by c.created_at, c.id;
$$;
revoke all on function public.match_comment_thread(uuid) from public;
grant execute on function public.match_comment_thread(uuid) to anon, authenticated;
