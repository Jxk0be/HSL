-- A recruiting post can carry one image, a flyer (owner, Dec 25, 2026).
--  * Optional: the captain, co-captains and manager add, replace or remove it. No approval first.
--  * Staff who aren't on the team can remove it and leave the post up, which is on the public audit log.
--  * Files: team-logos bucket, {team_id}/flyer-<timestamp>.webp, so the bucket's policies already cover them.
--    Only the path is stored, so a post can never point at another site.
--  * When a post closes the bot deletes the file (recruit_changed); recruit_deleted now carries it too.

alter table public.team_recruit_posts add column flyer_path text;
comment on column public.team_recruit_posts.flyer_path is 'File in the team-logos bucket. Written only by recruit_set_flyer, cleared by the bot once the post is closed.';

-- Sets the flyer, or removes it with a null path. Returns the file no longer used, for the caller to delete.
create function public.recruit_set_flyer(p_post_id uuid, p_path text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_post public.team_recruit_posts;
  v_captain boolean;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into v_post from public.team_recruit_posts where id = p_post_id for update;
  if v_post.id is null then
    raise exception 'Post not found' using errcode = 'P0002';
  end if;
  v_captain := public.is_captain_of_for(v_uid, v_post.team_id);
  if not v_captain then
    if p_path is not null or not public.is_admin() then
      raise exception 'Only the captain, a co-captain or the manager can add a flyer' using errcode = '42501';
    end if;
    if not public.can_staff_team(v_post.team_id) then
      raise exception 'Recused: you are on this team' using errcode = '42501';
    end if;
  end if;
  if not v_post.active then
    raise exception 'This post is no longer up.' using errcode = 'P0001';
  end if;
  if p_path is not distinct from v_post.flyer_path then
    return null;
  end if;
  if p_path is not null and (
    p_path !~ ('^' || v_post.team_id || '/flyer-[0-9]+\.(webp|jpg)$')
    or not exists (select 1 from storage.objects o where o.bucket_id = 'team-logos' and o.name = p_path)
  ) then
    raise exception 'Upload the flyer first.' using errcode = 'P0001';
  end if;

  update public.team_recruit_posts set flyer_path = p_path where id = v_post.id;
  if not v_captain then
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
    select v_uid, case when public.is_owner() then 'owner' else 'admin' end, 'flyer_removed', 'teams', t.id::text,
           jsonb_build_object('team', t.name, 'tag', t.tag)
      from public.teams t where t.id = v_post.team_id;
  end if;
  perform public.enqueue_notification('recruit_changed', jsonb_build_object('post_id', v_post.id));
  return v_post.flyer_path;
end;
$$;
revoke all on function public.recruit_set_flyer(uuid, text) from public, anon;
grant execute on function public.recruit_set_flyer(uuid, text) to authenticated;

-- The team was deleted: the bot also deletes the flyer.
create or replace function public.team_recruit_posts_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.discord_message_id is not null or old.flyer_path is not null then
    perform public.enqueue_notification('recruit_deleted', jsonb_build_object(
      'channel_id', old.discord_channel_id, 'message_id', old.discord_message_id, 'flyer_path', old.flyer_path));
  end if;
  return null;
end;
$$;

-- Adds the flyer, and the team's banner for posts without one.
drop function public.recruit_board();
create function public.recruit_board()
returns table (
  post_id uuid,
  team_id uuid,
  team_name text,
  team_tag text,
  logo_url text,
  team_status public.team_status,
  looking_for text,
  roles text[],
  availability text,
  note text,
  updated_at timestamptz,
  open int,
  starters_open int,
  subs_open int,
  division_name text,
  above_division boolean,
  flyer_path text,
  banner_url text
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, t.id, t.name, t.tag, t.logo_url, t.status,
         p.looking_for, p.roles, p.availability, p.note, p.updated_at,
         sp.open, sp.starters_open, sp.subs_open,
         (select d.name from public.divisions d
           where d.id = t.division_id
             and (select count(*) from public.divisions o where o.season_id = t.season_id) >= 2),
         public.division_rank_problem(t.id, (select auth.uid())) is not null,
         p.flyer_path, t.banner_url
    from public.team_recruit_posts p
    join public.teams t on t.id = p.team_id
    join public.seasons s on s.id = p.season_id
    cross join lateral public.team_open_spots(t.id) sp
   where p.active
     and t.status <> 'removed'
     and s.status in ('signups', 'regular', 'playoffs')
     and (s.roster_lock_at is null or now() < s.roster_lock_at)
   order by p.updated_at desc;
$$;
revoke execute on function public.recruit_board() from public;
grant execute on function public.recruit_board() to anon, authenticated;

do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action = ''flyer_removed'' then\n'
    '      public.role_label(coalesce(p_actor_role, ''admin'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || '' removed the recruiting flyer of '' || coalesce(p_new ->> ''team'', ''a team'') || '' ['' || coalesce(p_new ->> ''tag'', ''?'') || '']''\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
