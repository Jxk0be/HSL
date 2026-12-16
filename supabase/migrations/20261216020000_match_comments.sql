-- Match comments (Dec 16, 2026). Anyone signed in and not banned can comment on a match page and
-- reply to other people's comments. Rules, all enforced here:
--   * Up to 3 top-level comments per person per match (deleting one of your own frees a spot; a
--     comment Staff removed still counts). Replies are unlimited, but never to your own comment.
--   * 1–1000 characters, at most 20 line breaks. No slurs or hate speech (comment_blocked_terms,
--     checked after normalizing case, accents, stylized letters, lookalike characters, symbols and
--     spaced-out letters; swearing is allowed). The site mirrors the check in lib/commentFilter.ts.
--   * Rate limits: 5 comments a minute and 60 an hour per person (all matches), and no posting the
--     same text twice on a match within 10 minutes.
--   * Authors edit and delete their own. Admin and Staff remove abusive ones with a public reason
--     (recusal via can_staff_match; Admins exempt) and can restore them; both are audited.
--   * A deleted comment stays as "[deleted]" while it has replies to show, and disappears otherwise.
-- The table has no policies: everything goes through the functions below. match_comment_activity
-- (one row per match, public read, in realtime) tells open pages to reload.
-- Not on the audit trigger on purpose: player comments aren't staff writes, and staff commenting as
-- players shouldn't fill the audit log; moderation writes its own audit rows.

-- ---------------------------------------------------------------------------------------------
-- Word filter
-- ---------------------------------------------------------------------------------------------
create table public.comment_blocked_terms (
  term text primary key check (term ~ '^[a-z]{3,40}$'),
  -- true: only a whole word (plus s/z/es), so short terms don't hit innocent words.
  -- false: anywhere in the text with spaces and symbols removed.
  whole_word boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.comment_blocked_terms enable row level security;
revoke all on public.comment_blocked_terms from anon, authenticated;
grant select on public.comment_blocked_terms to anon, authenticated;
create policy "comment_blocked_terms: public read" on public.comment_blocked_terms
  for select to anon, authenticated using (true);
comment on table public.comment_blocked_terms is
  'Slurs and hate speech refused in match comments. Public read (the site checks as you type); changed by migration only.';

insert into public.comment_blocked_terms (term, whole_word) values
  -- Anywhere (long enough not to hide inside normal words).
  ('nigger', false), ('nigga', false), ('faggot', false), ('fagot', false), ('sandnigger', false),
  ('heilhitler', false), ('siegheil', false), ('gasthejews', false), ('killalljews', false),
  ('whitepower', false), ('tranny', false), ('trannie', false),
  -- Whole words only.
  ('fag', true), ('faggy', true), ('kike', true), ('spic', true), ('spick', true), ('chink', true),
  ('gook', true), ('wetback', true), ('beaner', true), ('coon', true), ('towelhead', true),
  ('raghead', true), ('paki', true), ('dyke', true), ('retard', true), ('retarded', true),
  ('negro', true), ('golliwog', true), ('zipperhead', true), ('shemale', true);

/**
 * Words of a comment, normalized for the filter: lower case, accents and stylized letters made
 * plain, Cyrillic lookalikes read as Latin, symbol/number lookalikes inside a word read as letters
 * (n1gg3r, $pic), everything else dropped, and runs of single letters joined ("f a g" → "fag").
 * Mirrors filterTokens() in apps/web/src/lib/commentFilter.ts.
 */
create function public.comment_tokens(p_text text)
returns text[]
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text := lower(normalize(coalesce(p_text, ''), NFKD));
  v_raw text;
  v_tok text;
  v_out text[] := '{}';
  v_run text := '';
begin
  v := regexp_replace(v, '[̀-ͯ]', '', 'g');
  v := replace(replace(replace(v, 'ß', 'ss'), 'æ', 'ae'), 'œ', 'oe');
  v := translate(v, 'øłđħŧıаеорсхуіјԁɡ', 'oldhtiaeopcxyijdg');
  foreach v_raw in array regexp_split_to_array(v, '\s+') loop
    -- Punctuation around a word isn't part of it; @ and $ often stand in for a and s.
    v_tok := regexp_replace(v_raw, '^[^a-z0-9@$]+|[^a-z0-9@$]+$', '', 'g');
    v_tok := translate(v_tok, '0134578@$!|l', 'oieastbasiii');
    v_tok := regexp_replace(v_tok, '[^a-z]', '', 'g');
    continue when v_tok = '';
    if char_length(v_tok) = 1 then
      v_run := v_run || v_tok;
    else
      if v_run <> '' then v_out := v_out || v_run; v_run := ''; end if;
      v_out := v_out || v_tok;
    end if;
  end loop;
  if v_run <> '' then v_out := v_out || v_run; end if;
  return v_out;
end;
$$;
revoke all on function public.comment_tokens(text) from public, anon, authenticated;

/** A term as a pattern: folded like the text, each letter allowed to repeat (n+i+g+g+e+r+). */
create function public.comment_term_pattern(p_term text)
returns text
language sql
immutable
set search_path = ''
as $$
  select regexp_replace(regexp_replace(translate(lower(p_term), '0134578@$!|l', 'oieastbasiii'), '[^a-z]', '', 'g'),
                        '([a-z])', '\1+', 'g');
$$;
revoke all on function public.comment_term_pattern(text) from public, anon, authenticated;

/** True when the text holds a blocked term. Mirrors findBlockedTerm() on the site. */
create function public.comment_blocked(p_text text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_tokens text[] := public.comment_tokens(p_text);
  v_all text := array_to_string(v_tokens, '');
  t record;
  v_pat text;
begin
  for t in select term, whole_word from public.comment_blocked_terms loop
    v_pat := public.comment_term_pattern(t.term);
    if t.whole_word then
      if exists (select 1 from unnest(v_tokens) w where w ~ ('^' || v_pat || '(s|z|es)?$')) then
        return true;
      end if;
    elsif v_all ~ v_pat then
      return true;
    end if;
  end loop;
  return false;
end;
$$;
revoke all on function public.comment_blocked(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------------------------
create table public.match_comments (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches (id) on delete cascade,
  parent_id uuid references public.match_comments (id) on delete cascade,
  -- Null once the account is removed (shown as deleted).
  author_id uuid references public.profiles (id) on delete set null,
  body text not null check (char_length(body) <= 1000),
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted_at timestamptz,
  deleted_kind text check (deleted_kind in ('author', 'staff')),
  -- No foreign key on purpose: a second match_comments → profiles key would make embeds ambiguous.
  deleted_by uuid,
  removed_reason text check (removed_reason is null or char_length(removed_reason) <= 300),
  check ((deleted_at is null) = (deleted_kind is null))
);
create index match_comments_match_idx on public.match_comments (match_id, created_at);
create index match_comments_parent_idx on public.match_comments (parent_id);
create index match_comments_author_idx on public.match_comments (author_id, created_at);
alter table public.match_comments enable row level security;
revoke all on public.match_comments from anon, authenticated;
comment on table public.match_comments is
  'Comments on match pages. No policies: read with match_comment_thread(), write with the match comment functions.';

/** One row per match, touched on every comment change: open match pages listen to it (realtime). */
create table public.match_comment_activity (
  match_id uuid primary key references public.matches (id) on delete cascade,
  changed_at timestamptz not null default now()
);
alter table public.match_comment_activity enable row level security;
revoke all on public.match_comment_activity from anon, authenticated;
grant select on public.match_comment_activity to anon, authenticated;
create policy "match_comment_activity: public read" on public.match_comment_activity
  for select to anon, authenticated using (true);

create function public.match_comments_touch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.match_comment_activity (match_id, changed_at) values (new.match_id, now())
  on conflict (match_id) do update set changed_at = excluded.changed_at;
  return null;
end;
$$;
revoke all on function public.match_comments_touch() from public, anon, authenticated;
create trigger match_comments_touch after insert or update on public.match_comments
  for each row execute function public.match_comments_touch();

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'match_comment_activity') then
    alter publication supabase_realtime add table public.match_comment_activity;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Writes
-- ---------------------------------------------------------------------------------------------
/** The signed-in, unbanned caller (for posting and editing). */
create function public.match_comment_writer()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in to comment' using errcode = '42501';
  end if;
  if exists (select 1 from public.profiles p where p.id = v_uid and p.banned_until > now()) then
    raise exception 'You can''t comment while you''re banned' using errcode = 'P0001';
  end if;
  return v_uid;
end;
$$;
revoke all on function public.match_comment_writer() from public, anon, authenticated;

/** Trimmed body, or an error about its length, line breaks or language. */
create function public.match_comment_body(p_body text)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v text := btrim(replace(coalesce(p_body, ''), E'\r', ''));
begin
  if v = '' then
    raise exception 'Write something first' using errcode = 'P0001';
  end if;
  if char_length(v) > 1000 then
    raise exception 'Keep comments under 1000 characters' using errcode = 'P0001';
  end if;
  if char_length(v) - char_length(replace(v, E'\n', '')) > 20 then
    raise exception 'Use fewer line breaks (20 at most)' using errcode = 'P0001';
  end if;
  if public.comment_blocked(v) then
    raise exception 'Slurs and hate speech aren''t allowed here (swearing is fine). Edit your comment and try again.' using errcode = 'P0001';
  end if;
  return v;
end;
$$;
revoke all on function public.match_comment_body(text) from public, anon, authenticated;

/** Post a comment (p_parent null) or a reply. Returns the new comment's id. */
create function public.post_match_comment(p_match uuid, p_body text, p_parent uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := public.match_comment_writer();
  v_body text := public.match_comment_body(p_body);
  v_parent public.match_comments;
  v_id uuid;
begin
  if not exists (select 1 from public.matches where id = p_match) then
    raise exception 'Match not found' using errcode = 'P0002';
  end if;
  -- One post at a time per person, so the limits below can't be raced.
  perform pg_advisory_xact_lock(hashtext('match_comment:' || v_uid::text));

  if (select count(*) from public.match_comments where author_id = v_uid and created_at > now() - interval '1 minute') >= 5 then
    raise exception 'You''re commenting too fast. Wait a minute and try again.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.match_comments where author_id = v_uid and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'You''ve posted 60 comments in the last hour. Try again later.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.match_comments
              where author_id = v_uid and match_id = p_match and body = v_body and deleted_at is null
                and created_at > now() - interval '10 minutes') then
    raise exception 'You just posted that' using errcode = 'P0001';
  end if;

  if p_parent is null then
    if (select count(*) from public.match_comments
         where match_id = p_match and author_id = v_uid and parent_id is null
           and (deleted_at is null or deleted_kind = 'staff')) >= 3 then
      raise exception 'You can post up to 3 comments on a match. You can still reply to others, or delete one of yours to post again.'
        using errcode = 'P0001';
    end if;
  else
    select * into v_parent from public.match_comments where id = p_parent;
    if not found or v_parent.match_id <> p_match then
      raise exception 'That comment is gone' using errcode = 'P0002';
    end if;
    if v_parent.deleted_at is not null or v_parent.author_id is null then
      raise exception 'You can''t reply to a deleted comment' using errcode = 'P0001';
    end if;
    if v_parent.author_id = v_uid then
      raise exception 'You can''t reply to your own comment. Edit it instead.' using errcode = 'P0001';
    end if;
  end if;

  insert into public.match_comments (match_id, parent_id, author_id, body)
  values (p_match, p_parent, v_uid, v_body)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.post_match_comment(uuid, text, uuid) from public, anon;
grant execute on function public.post_match_comment(uuid, text, uuid) to authenticated;

/** The author edits their own comment (same rules as posting). */
create function public.edit_match_comment(p_id uuid, p_body text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := public.match_comment_writer();
  v_body text := public.match_comment_body(p_body);
  c public.match_comments;
begin
  select * into c from public.match_comments where id = p_id for update;
  if not found or c.deleted_at is not null then
    raise exception 'That comment is gone' using errcode = 'P0002';
  end if;
  if c.author_id is distinct from v_uid then
    raise exception 'You can only edit your own comments' using errcode = '42501';
  end if;
  if c.body <> v_body then
    update public.match_comments set body = v_body, edited_at = now() where id = p_id;
  end if;
end;
$$;
revoke all on function public.edit_match_comment(uuid, text) from public, anon;
grant execute on function public.edit_match_comment(uuid, text) to authenticated;

/** The author deletes their own comment (allowed while banned). The text is wiped. */
create function public.delete_match_comment(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  c public.match_comments;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into c from public.match_comments where id = p_id for update;
  if not found or c.deleted_at is not null then
    raise exception 'That comment is gone' using errcode = 'P0002';
  end if;
  if c.author_id is distinct from v_uid then
    raise exception 'You can only delete your own comments' using errcode = '42501';
  end if;
  update public.match_comments
     set body = '', deleted_at = now(), deleted_kind = 'author', deleted_by = v_uid
   where id = p_id;
end;
$$;
revoke all on function public.delete_match_comment(uuid) from public, anon;
grant execute on function public.delete_match_comment(uuid) to authenticated;

/** Staff: a comment to moderate (Admin or Staff, recusal on the match's teams; Admins exempt). */
create function public.match_comment_for_staff(p_id uuid)
returns public.match_comments
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.match_comments;
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  select * into c from public.match_comments where id = p_id for update;
  if not found then
    raise exception 'That comment is gone' using errcode = 'P0002';
  end if;
  if not public.can_staff_match(c.match_id) then
    raise exception 'Recused: this match involves your team' using errcode = '42501';
  end if;
  return c;
end;
$$;
revoke all on function public.match_comment_for_staff(uuid) from public, anon, authenticated;

/** Staff remove an abusive comment. The reason is public (audit log); the text is kept for review. */
create function public.admin_remove_match_comment(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.match_comments := public.match_comment_for_staff(p_id);
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if c.deleted_at is not null then
    raise exception 'That comment is already deleted' using errcode = 'P0001';
  end if;
  if char_length(v_reason) not between 3 and 300 then
    raise exception 'Give a reason (3 to 300 characters; it''s shown in the public audit log)' using errcode = 'P0001';
  end if;
  update public.match_comments
     set deleted_at = now(), deleted_kind = 'staff', deleted_by = auth.uid(), removed_reason = v_reason
   where id = c.id;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, 'comment_removed', 'match_comments', c.id::text,
          null, jsonb_build_object('match_id', c.match_id, 'author_id', c.author_id, 'reason', v_reason));
end;
$$;
revoke all on function public.admin_remove_match_comment(uuid, text) from public, anon;
grant execute on function public.admin_remove_match_comment(uuid, text) to authenticated;

/** Staff put back a comment Staff removed. */
create function public.admin_restore_match_comment(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.match_comments := public.match_comment_for_staff(p_id);
begin
  if c.deleted_kind is distinct from 'staff' then
    raise exception 'Only comments Staff removed can be restored' using errcode = 'P0001';
  end if;
  update public.match_comments
     set deleted_at = null, deleted_kind = null, deleted_by = null, removed_reason = null
   where id = c.id;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, 'comment_restored', 'match_comments', c.id::text,
          jsonb_build_object('reason', c.removed_reason), jsonb_build_object('match_id', c.match_id, 'author_id', c.author_id));
end;
$$;
revoke all on function public.admin_restore_match_comment(uuid) from public, anon;
grant execute on function public.admin_restore_match_comment(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Read
-- ---------------------------------------------------------------------------------------------
/**
 * A match's comments, oldest first: every live comment plus the deleted ones that still have a live
 * reply under them (shown as "[deleted]"); the caller also sees their own comments Staff removed.
 * Discord names only for signed-in callers; Staff (not recused) also get a removed comment's text.
 */
create function public.match_comment_thread(p_match uuid)
returns table (
  id uuid, parent_id uuid, author_id uuid, author_activision_id text, author_discord_username text,
  author_avatar_url text, author_is_player boolean, author_team_tag text, author_staff_role text,
  body text, created_at timestamptz, edited_at timestamptz, deleted boolean, removed_by_staff boolean,
  removed_reason text, removed_body text, mine boolean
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
         c.author_id is not null and c.author_id = v.uid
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

-- Readable audit lines (the reason is public, like forfeits).
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action in (''comment_removed'', ''comment_restored'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''admin'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''comment_removed'' then '' removed a comment by '' else '' restored a comment by '' end\n'
    '      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> ''author_id''), ''a player'')\n'
    '      || '' on '' || public.audit_row_label(''matches'', p_new ->> ''match_id'', null)\n'
    '      || coalesce('' ('' || (p_new ->> ''reason'') || '')'', '''')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
