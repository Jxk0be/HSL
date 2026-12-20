-- Team applications (owner, Dec 20, 2026): from Season 2 on, the captain or the manager of a pending team with
-- 4+ players fills out one application for the team (written answers, each player's rank confirmed, proof of rank
-- for players the league has no stats for). Staff read it on Team approvals and can't approve without it.
--  * One application a team, owned by whoever started it; the other one can take it over with blank answers.
--  * Answers and proofs are private: the writer, Admin and Staff who aren't on the team. Nothing here is on the
--    audit trigger; the review functions write their own public rows without the answers or the note.
--  * A manager's rank no longer counts toward the team's division, except as its emergency sub.

-- ---------------------------------------------------------------------------------------------------------------
-- Season switch: off for every season that exists and isn't a draft, on for new ones.
alter table public.seasons add column team_applications_required boolean not null default true;
update public.seasons set team_applications_required = false where status <> 'draft';
comment on column public.seasons.team_applications_required is
  'Teams need a submitted application before Staff can approve them (off for Season 1 and older seasons).';

create table public.team_applications (
  team_id uuid primary key references public.teams (id) on delete cascade,
  writer_id uuid references public.profiles (id) on delete set null,
  writer_role text not null check (writer_role in ('captain', 'manager')),
  status text not null default 'draft' check (status in ('draft', 'submitted', 'changes')),
  answers jsonb not null default '{}'::jsonb,
  quiz jsonb not null default '{}'::jsonb,
  signals jsonb not null default '{}'::jsonb,
  -- Each player's rank as the writer confirmed it: {user_id: rank}.
  confirmed_ranks jsonb not null default '{}'::jsonb,
  review_note text,
  reviewed_by uuid,
  reviewed_at timestamptz,
  nudges int not null default 0,
  discord_channel_id text,
  discord_message_id text,
  discord_answers_message_id text,
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  updated_at timestamptz not null default now()
);
create index team_applications_writer_idx on public.team_applications (writer_id);

create table public.team_rank_proofs (
  team_id uuid not null references public.teams (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('current_cod', 'last_cod', 'cmg', 'console_kings')),
  url text check (url is null or (url ~ '^https://[^[:space:]]+$' and char_length(url) <= 300)),
  path text not null,
  added_at timestamptz not null default now(),
  primary key (team_id, user_id),
  check (kind in ('current_cod', 'last_cod') or url is not null)
);
create index team_rank_proofs_user_idx on public.team_rank_proofs (user_id);

-- Private: read and written only through the functions below.
alter table public.team_applications enable row level security;
alter table public.team_rank_proofs enable row level security;
revoke all on public.team_applications, public.team_rank_proofs from anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- Helpers (internal)

-- 'captain', 'manager' or null: who may write this team's application.
create function public.application_role(p_team uuid, p_user uuid)
returns text
language sql
stable security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from public.teams t where t.id = p_team and t.captain_id = p_user) then 'captain'
    when exists (select 1 from public.team_members tm where tm.team_id = p_team and tm.user_id = p_user
                   and tm.role = 'manager' and tm.left_at is null and not tm.is_emergency) then 'manager'
  end;
$$;
revoke all on function public.application_role(uuid, uuid) from public, anon, authenticated;

create function public.team_player_count(p_team uuid)
returns int
language sql
stable security definer
set search_path = ''
as $$
  select count(*)::int from public.team_members tm
   where tm.team_id = p_team and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager';
$$;
revoke all on function public.team_player_count(uuid) from public, anon, authenticated;

-- Submitted, and its writer still runs the team.
create function public.application_ready(p_team uuid)
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.team_applications a
     where a.team_id = p_team and a.status = 'submitted' and public.application_role(p_team, a.writer_id) is not null);
$$;
revoke all on function public.application_ready(uuid) from public, anon, authenticated;

-- The current players (no manager, no emergency subs) with their rank, whether the league has stats for them, and
-- the proof on file. Someone with at least one counted map in any season needs no proof.
create function public.application_players(p_team uuid)
returns jsonb
language sql
stable security definer
set search_path = ''
as $$
  with roster as (
    select p.id, p.activision_id, p.discord_username, p.avatar_url, p.cod_rank, tm.role, t.captain_id
      from public.team_members tm
      join public.teams t on t.id = tm.team_id
      join public.profiles p on p.id = tm.user_id
     where tm.team_id = p_team and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager'
  ),
  known as (
    select distinct l.user_id from public.stat_lines() l where l.user_id in (select r.id from roster r)
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', r.id,
           'name', coalesce(r.activision_id, r.discord_username, 'Player'),
           'avatar_url', r.avatar_url,
           'role', r.role,
           'is_captain', coalesce(r.id = r.captain_id, false),
           'rank', r.cod_rank,
           'confirmed_rank', a.confirmed_ranks ->> r.id::text,
           'needs_proof', k.user_id is null,
           'proof', case when pr.user_id is not null then
             jsonb_build_object('kind', pr.kind, 'url', pr.url, 'path', pr.path) end)
         order by coalesce(r.id = r.captain_id, false) desc, r.role, r.activision_id), '[]'::jsonb)
    from roster r
    left join known k on k.user_id = r.id
    left join public.team_rank_proofs pr on pr.team_id = p_team and pr.user_id = r.id
    left join public.team_applications a on a.team_id = p_team;
$$;
revoke all on function public.application_players(uuid) from public, anon, authenticated;

-- How many of the three rules questions are right (rules 7.2, 7.3 and 12.2). The key lives here, not on the site.
create function public.application_quiz_score(p_quiz jsonb)
returns int
language sql
immutable
set search_path = ''
as $$
  select (coalesce(p_quiz ->> 'checkin', '') = '4_players')::int
       + (coalesce(p_quiz ->> 'late', '') = 'series')::int
       + (coalesce(p_quiz ->> 'forfeits', '') = 'removed')::int;
$$;
revoke all on function public.application_quiz_score(jsonb) from public, anon, authenticated;

-- The questions a team's application must answer; the division one only when the season has 2+ divisions.
create function public.application_questions(p_team uuid)
returns text[]
language sql
stable security definer
set search_path = ''
as $$
  select array['why', 'no_reply', 'conduct', 'close_loss', 'roster_loss', 'wrong']
         || case when (select count(*) from public.divisions d join public.teams t on t.season_id = d.season_id
                        where t.id = p_team) >= 2 then array['division'] else '{}'::text[] end;
$$;
revoke all on function public.application_questions(uuid) from public, anon, authenticated;

-- Locks the caller's own open application, or says why not.
create function public.application_for_update(p_team uuid)
returns public.team_applications
language plpgsql
security definer
set search_path = ''
as $$
declare
  a public.team_applications;
begin
  select * into a from public.team_applications where team_id = p_team for update;
  if a.team_id is null then
    raise exception 'Start the application first' using errcode = 'P0001';
  end if;
  if (select auth.uid()) is null or a.writer_id is distinct from (select auth.uid())
     or public.application_role(p_team, (select auth.uid())) is null then
    raise exception 'Someone else is filling out this application' using errcode = 'P0001';
  end if;
  if a.status = 'submitted' then
    raise exception 'This application is already submitted' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.teams t where t.id = p_team and t.status = 'pending') then
    raise exception 'This team isn''t waiting for approval' using errcode = 'P0001';
  end if;
  return a;
end;
$$;
revoke all on function public.application_for_update(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- The captain or manager

-- The caller's team and its application, or null when there's nothing to fill out. Only the writer gets the answers.
create function public.my_team_application()
returns jsonb
language plpgsql
stable security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  t record;
  a public.team_applications;
  v_mine boolean;
  v_valid boolean;
begin
  select tm.team_id, x.name, x.tag, x.status, x.requested_division_id, x.division_id, s.name as season
    into t
    from public.team_members tm
    join public.teams x on x.id = tm.team_id
    join public.seasons s on s.id = x.season_id
   where tm.user_id = v_uid and tm.left_at is null and not tm.is_emergency
     and s.status in ('signups', 'regular') and s.team_applications_required
     and x.status = 'pending'
   limit 1;
  if t.team_id is null or public.application_role(t.team_id, v_uid) is null then
    return null;
  end if;
  select * into a from public.team_applications where team_id = t.team_id;
  -- A writer who left or handed over: the application starts again.
  v_valid := a.team_id is not null and public.application_role(t.team_id, a.writer_id) is not null;
  v_mine := v_valid and a.writer_id = v_uid;
  return jsonb_build_object(
    'team_id', t.team_id, 'team_name', t.name, 'tag', t.tag, 'season', t.season,
    'players_needed', greatest(0, 4 - public.team_player_count(t.team_id)),
    'status', case when v_valid then a.status else 'none' end,
    'writer', case when v_valid then (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = a.writer_id) end,
    'mine', v_mine,
    'questions', to_jsonb(public.application_questions(t.team_id)),
    'division', (select d.name from public.divisions d where d.id = coalesce(t.division_id, t.requested_division_id)),
    'submitted_at', case when v_valid then a.submitted_at end,
    'review_note', case when v_mine and a.status = 'changes' then a.review_note end,
    'answers', case when v_mine then a.answers else '{}'::jsonb end,
    'quiz', case when v_mine then a.quiz else '{}'::jsonb end,
    'signals', case when v_mine then a.signals else '{}'::jsonb end,
    'players', public.application_players(t.team_id));
end;
$$;
revoke all on function public.my_team_application() from public, anon;
grant execute on function public.my_team_application() to authenticated;

-- Start it, or take it over from the other one (p_take_over): the answers start blank, the proofs stay.
create function public.start_team_application(p_team_id uuid, p_take_over boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_role text;
  t public.teams;
  a public.team_applications;
begin
  v_role := public.application_role(p_team_id, v_uid);
  if v_uid is null or v_role is null then
    raise exception 'Only the team''s captain or manager can fill out its application' using errcode = '42501';
  end if;
  -- Locking the team keeps two people from starting at once.
  select * into t from public.teams where id = p_team_id for update;
  if t.status <> 'pending' or not exists (
    select 1 from public.seasons s where s.id = t.season_id and s.team_applications_required and s.status in ('signups', 'regular')
  ) then
    raise exception 'This team doesn''t need an application' using errcode = 'P0001';
  end if;
  if public.team_player_count(t.id) < 4 then
    raise exception 'Your team needs 4 players first. A manager doesn''t count.' using errcode = 'P0001';
  end if;
  select * into a from public.team_applications where team_id = t.id for update;
  if a.team_id is not null and public.application_role(t.id, a.writer_id) is not null then
    if a.writer_id = v_uid then
      return;
    end if;
    if a.status = 'submitted' then
      raise exception 'This application is already submitted' using errcode = 'P0001';
    end if;
    if not coalesce(p_take_over, false) then
      raise exception 'Someone else on your team is filling this out' using errcode = 'P0001';
    end if;
  end if;
  insert into public.team_applications (team_id, writer_id, writer_role) values (t.id, v_uid, v_role)
  on conflict (team_id) do update
    set writer_id = v_uid, writer_role = v_role, status = 'draft', answers = '{}', quiz = '{}', signals = '{}',
        confirmed_ranks = '{}', review_note = null, reviewed_by = null, reviewed_at = null, nudges = 0,
        started_at = now(), submitted_at = null, updated_at = now();
end;
$$;
revoke all on function public.start_team_application(uuid, boolean) from public, anon;
grant execute on function public.start_team_application(uuid, boolean) to authenticated;

create function public.save_team_application(p_team_id uuid, p_answers jsonb, p_quiz jsonb default '{}'::jsonb, p_signals jsonb default '{}'::jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  k text;
  v text;
begin
  perform public.application_for_update(p_team_id);
  if jsonb_typeof(p_answers) is distinct from 'object' or jsonb_typeof(p_quiz) is distinct from 'object'
     or jsonb_typeof(p_signals) is distinct from 'object'
     or octet_length(p_quiz::text) > 500 or octet_length(p_signals::text) > 2000 then
    raise exception 'That application can''t be saved' using errcode = 'P0001';
  end if;
  for k, v in select * from jsonb_each_text(p_answers) loop
    if not k = any (public.application_questions(p_team_id)) then
      raise exception 'Unknown question' using errcode = 'P0001';
    end if;
    if char_length(coalesce(v, '')) > 800 then
      raise exception 'Keep each answer under 800 characters' using errcode = 'P0001';
    end if;
  end loop;
  update public.team_applications
     set answers = p_answers, quiz = p_quiz, signals = p_signals, updated_at = now()
   where team_id = p_team_id;
end;
$$;
revoke all on function public.save_team_application(uuid, jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.save_team_application(uuid, jsonb, jsonb, jsonb) to authenticated;

-- A player's rank screenshot (already uploaded to screenshots/applications/{team}/…), with a link for the two
-- tournament sites. Returns the replaced file's path so the site can delete it.
create function public.save_rank_proof(p_team_id uuid, p_user_id uuid, p_kind text, p_path text, p_url text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old text;
  v_url text := nullif(btrim(coalesce(p_url, '')), '');
begin
  perform public.application_for_update(p_team_id);
  if not exists (select 1 from public.team_members tm where tm.team_id = p_team_id and tm.user_id = p_user_id
                   and tm.left_at is null and not tm.is_emergency and tm.role <> 'manager') then
    raise exception 'That player isn''t on your roster' using errcode = 'P0001';
  end if;
  if p_kind is null or p_kind not in ('current_cod', 'last_cod', 'cmg', 'console_kings') then
    raise exception 'Pick what the screenshot shows' using errcode = 'P0001';
  end if;
  if v_url is not null and (v_url !~ '^https://[^[:space:]]+$' or char_length(v_url) > 300) then
    raise exception 'The link has to start with https://' using errcode = 'P0001';
  end if;
  if p_kind in ('cmg', 'console_kings') and v_url is null then
    raise exception 'Add the link to their profile too' using errcode = 'P0001';
  end if;
  if p_path is null or p_path not like 'applications/' || p_team_id || '/%'
     or not exists (select 1 from storage.objects o where o.bucket_id = 'screenshots' and o.name = p_path) then
    raise exception 'Upload the screenshot first' using errcode = 'P0001';
  end if;
  select path into v_old from public.team_rank_proofs where team_id = p_team_id and user_id = p_user_id;
  insert into public.team_rank_proofs (team_id, user_id, kind, url, path) values (p_team_id, p_user_id, p_kind, v_url, p_path)
  on conflict (team_id, user_id) do update set kind = excluded.kind, url = excluded.url, path = excluded.path, added_at = now();
  return nullif(v_old, p_path);
end;
$$;
revoke all on function public.save_rank_proof(uuid, uuid, text, text, text) from public, anon;
grant execute on function public.save_rank_proof(uuid, uuid, text, text, text) to authenticated;

create function public.submit_team_application(p_team_id uuid, p_ranks_confirmed boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  a public.team_applications;
  q text;
  v_len int;
  v_players jsonb;
  v_missing text;
begin
  a := public.application_for_update(p_team_id);
  if public.team_player_count(p_team_id) < 4 then
    raise exception 'Your team needs 4 players first. A manager doesn''t count.' using errcode = 'P0001';
  end if;
  foreach q in array public.application_questions(p_team_id) loop
    v_len := char_length(btrim(coalesce(a.answers ->> q, '')));
    if v_len < 150 or v_len > 800 then
      raise exception 'Every answer needs 150 to 800 characters' using errcode = 'P0001';
    end if;
  end loop;
  if coalesce(a.quiz ->> 'checkin', '') = '' or coalesce(a.quiz ->> 'late', '') = '' or coalesce(a.quiz ->> 'forfeits', '') = '' then
    raise exception 'Answer the three rules questions' using errcode = 'P0001';
  end if;
  v_players := public.application_players(p_team_id);
  select string_agg(p ->> 'name', ', ') into v_missing
    from jsonb_array_elements(v_players) p where (p ->> 'needs_proof')::boolean and p -> 'proof' = 'null'::jsonb;
  if v_missing is not null then
    raise exception 'Add proof of rank for: %', v_missing using errcode = 'P0001';
  end if;
  if not coalesce(p_ranks_confirmed, false) then
    raise exception 'Confirm that every player''s rank is right' using errcode = 'P0001';
  end if;
  update public.team_applications
     set status = 'submitted', submitted_at = now(), updated_at = now(), nudges = 0,
         writer_role = public.application_role(p_team_id, writer_id),
         confirmed_ranks = (select coalesce(jsonb_object_agg(p ->> 'user_id', p ->> 'rank'), '{}'::jsonb) from jsonb_array_elements(v_players) p),
         discord_channel_id = null, discord_message_id = null, discord_answers_message_id = null
   where team_id = p_team_id;
  perform public.enqueue_notification('team_application_submitted', jsonb_build_object('team_id', p_team_id));
end;
$$;
revoke all on function public.submit_team_application(uuid, boolean) from public, anon;
grant execute on function public.submit_team_application(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- Screenshots: screenshots/applications/{team_id}/<file>. Admin and Staff already read the whole bucket.
create function public.can_edit_application(p_team uuid)
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.team_applications a join public.teams t on t.id = a.team_id
     where a.team_id = p_team and a.writer_id = (select auth.uid()) and a.status in ('draft', 'changes')
       and t.status = 'pending' and public.application_role(p_team, a.writer_id) is not null);
$$;
revoke all on function public.can_edit_application(uuid) from public, anon;
grant execute on function public.can_edit_application(uuid) to authenticated;

create policy "screenshots: application writer uploads" on storage.objects for insert to authenticated
  with check (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'applications'
              and public.can_edit_application(public.try_uuid((storage.foldername(name))[2])));
create policy "screenshots: application writer reads" on storage.objects for select to authenticated
  using (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'applications'
         and public.can_edit_application(public.try_uuid((storage.foldername(name))[2])));
create policy "screenshots: application writer deletes" on storage.objects for delete to authenticated
  using (bucket_id = 'screenshots' and (storage.foldername(name))[1] = 'applications'
         and public.can_edit_application(public.try_uuid((storage.foldername(name))[2])));

-- ---------------------------------------------------------------------------------------------------------------
-- Staff

-- Applications of the pending teams of a season. Teams the caller is recused from come back without any content.
create function public.admin_team_applications(p_season_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'team_id', t.id,
             'status', case when a.team_id is null or public.application_role(t.id, a.writer_id) is null then 'none' else a.status end,
             'recused', not public.can_staff_team(t.id))
           || case when public.can_staff_team(t.id) then jsonb_build_object(
             'writer', (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = a.writer_id),
             'writer_role', a.writer_role,
             'started_at', a.started_at, 'submitted_at', a.submitted_at, 'review_note', a.review_note,
             -- A draft stays the writer's own until it's submitted.
             'answers', case when a.status = 'submitted' then a.answers end,
             'signals', case when a.status = 'submitted' then a.signals end,
             'quiz_score', case when a.status = 'submitted' then public.application_quiz_score(a.quiz) end,
             'players', public.application_players(t.id)) else '{}'::jsonb end
           order by a.submitted_at nulls last)
      from public.teams t
      left join public.team_applications a on a.team_id = t.id
     where t.season_id = p_season_id and t.status = 'pending'), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_team_applications(uuid) from public, anon;
grant execute on function public.admin_team_applications(uuid) to authenticated;

-- "Ask for more": back to the writer with a note only they see.
create function public.admin_return_application(p_team_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  t public.teams;
  a public.team_applications;
  v_note text := btrim(coalesce(p_note, ''));
begin
  if not public.can_staff_team(p_team_id) then
    raise exception 'Recused: you can''t review this team' using errcode = '42501';
  end if;
  if char_length(v_note) < 3 or char_length(v_note) > 500 then
    raise exception 'Say what''s missing (3 to 500 characters)' using errcode = 'P0001';
  end if;
  select * into t from public.teams where id = p_team_id;
  select * into a from public.team_applications where team_id = p_team_id for update;
  if t.status is distinct from 'pending' or a.status is distinct from 'submitted' or a.writer_id is null then
    raise exception 'There''s no submitted application to send back' using errcode = 'P0001';
  end if;
  update public.team_applications
     set status = 'changes', review_note = v_note, reviewed_by = (select auth.uid()), reviewed_at = now(), updated_at = now()
   where team_id = p_team_id;
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  values (a.writer_id, 'team_application', 'app:' || t.id || ':back:' || extract(epoch from now())::bigint,
          'Staff need more on ' || t.tag || '''s application', v_note, '/team-application', t.logo_url)
  on conflict (user_id, ref_key) do nothing;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values ((select auth.uid()), case when public.is_owner() then 'owner' else 'admin' end, 'application_returned', 'teams', t.id::text,
          jsonb_build_object('team', t.name, 'tag', t.tag));
  perform public.enqueue_notification('team_application_reviewed', jsonb_build_object('team_id', t.id));
end;
$$;
revoke all on function public.admin_return_application(uuid, text) from public, anon;
grant execute on function public.admin_return_application(uuid, text) to authenticated;

-- Admins only: approve a team that has no submitted application. The reason is public; 4 players are still needed.
create function public.admin_approve_without_application(p_team_id uuid, p_division_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  t public.teams;
  v_reason text := btrim(coalesce(p_reason, ''));
begin
  if not public.is_owner() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if char_length(v_reason) < 3 or char_length(v_reason) > 500 then
    raise exception 'Give a reason (3 to 500 characters). It is shown in the public audit log.' using errcode = 'P0001';
  end if;
  select * into t from public.teams where id = p_team_id for update;
  if t.status is distinct from 'pending' then
    raise exception 'This team isn''t waiting for approval' using errcode = 'P0001';
  end if;
  if p_division_id is not null and not exists (select 1 from public.divisions d where d.id = p_division_id and d.season_id = t.season_id) then
    raise exception 'That division isn''t part of this season.' using errcode = 'P0001';
  end if;
  perform set_config('hal.skip_application', 'on', true);
  update public.teams set status = 'approved', review_note = null, division_id = coalesce(p_division_id, division_id) where id = t.id;
  perform set_config('hal.skip_application', '', true);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values ((select auth.uid()), 'owner', 'approved_without_application', 'teams', t.id::text,
          jsonb_build_object('team', t.name, 'tag', t.tag, 'reason', v_reason));
end;
$$;
revoke all on function public.admin_approve_without_application(uuid, uuid, text) from public, anon;
grant execute on function public.admin_approve_without_application(uuid, uuid, text) to authenticated;

create or replace function public.teams_approval_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' and not public.is_internal() then
    if public.team_player_count(new.id) < 4 then
      raise exception 'A team needs at least 4 players before it can be approved (rule 3.5). A manager doesn''t count'
        using errcode = 'P0001';
    end if;
    if coalesce(current_setting('hal.skip_application', true), '') <> 'on'
       and exists (select 1 from public.seasons s where s.id = new.season_id and s.team_applications_required)
       and not public.application_ready(new.id) then
      raise exception 'This team hasn''t submitted its application yet' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action in (''application_returned'', ''approved_without_application'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''admin'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''application_returned'' then '' asked for more on the application of '' else '' approved '' end\n'
    '      || coalesce(p_new ->> ''team'', ''a team'') || '' ['' || coalesce(p_new ->> ''tag'', ''?'') || '']''\n'
    '      || case p_action when ''approved_without_application'' then '' without an application. Reason: '' || coalesce(p_new ->> ''reason'', '''') else '''' end\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;

-- ---------------------------------------------------------------------------------------------------------------
-- Telling people

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind in (
  'comment_reply', 'comment_mention', 'match_reminder', 'playoff_seeded', 'playoff_match', 'champion',
  'match_time_proposed', 'match_time_declined', 'match_time_set', 'team_application'));

create or replace function public.notice_dm_kind(p_kind text, p_ref_key text, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when p_kind in ('comment_reply', 'playoff_seeded', 'playoff_match', 'champion', 'team_application') then true
    when p_kind = 'comment_mention' then exists (
      select 1 from public.match_comment_mentions m
       where m.user_id = p_user
         and m.comment_id::text = split_part(p_ref_key, ':', 2))
    else false
  end;
$$;

-- "Fill out your team application": the captain and the manager, once each, from 4 players on. Never breaks the
-- roster change that caused it.
create function public.application_open_notify(p_team uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
  select distinct u.id, 'team_application', 'app:' || t.id || ':open',
         'Fill out ' || t.name || '''s team application',
         'You have 4 players. The captain or the manager fills it out; Staff usually answer within 24 to 48 hours.',
         '/team-application', t.logo_url
    from public.teams t
    join public.seasons s on s.id = t.season_id and s.team_applications_required and s.status in ('signups', 'regular')
    cross join lateral (
      select t.captain_id as id
      union
      select tm.user_id from public.team_members tm
       where tm.team_id = t.id and tm.role = 'manager' and tm.left_at is null and not tm.is_emergency) u
   where t.id = p_team and t.status = 'pending' and u.id is not null
     and public.team_player_count(t.id) >= 4 and not public.application_ready(t.id)
  on conflict (user_id, ref_key) do nothing;
exception when others then
  raise warning 'application_open_notify: %', sqlerrm;
end;
$$;
revoke all on function public.application_open_notify(uuid) from public, anon, authenticated;

-- Seasons without applications keep the old "ready to approve" alert at 4 players.
create or replace function public.team_members_ready_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_required boolean;
begin
  if new.is_emergency or new.left_at is not null then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.left_at is null and new.role is not distinct from old.role then
    return new;
  end if;
  select s.team_applications_required into v_required
    from public.teams t join public.seasons s on s.id = t.season_id
   where t.id = new.team_id and t.status = 'pending';
  if v_required is null then
    return new; -- not a pending team
  end if;
  if v_required then
    perform public.application_open_notify(new.team_id);
  elsif new.role <> 'manager' and not (tg_op = 'UPDATE' and old.left_at is null)
        and public.team_player_count(new.team_id) = 4 then
    perform public.enqueue_notification('team_pending', jsonb_build_object('team_id', new.team_id));
  end if;
  return new;
end;
$$;

-- Approved, denied, or a new captain. After the row is saved; any error is only a warning.
create function public.teams_application_outcome()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from public.seasons s where s.id = new.season_id and s.team_applications_required) then
    return null;
  end if;
  if new.status = 'pending' and new.captain_id is distinct from old.captain_id then
    perform public.application_open_notify(new.id);
    return null;
  end if;
  if old.status = 'pending' and (new.status = 'approved' or (new.status = 'removed'
       and coalesce(current_setting('hal.team_delete', true), '') <> 'on')) then
    update public.team_applications set reviewed_by = (select auth.uid()), reviewed_at = now() where team_id = new.id;
    update public.notifications set read_at = now() where ref_key = 'app:' || new.id || ':open' and read_at is null;
    insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url)
    select distinct u.id, 'team_application', 'app:' || new.id || ':' || new.status,
           new.name || case new.status when 'approved' then ' is approved' else ' wasn''t approved' end,
           case new.status when 'approved' then 'Your team is in. Its Discord role and channels are on the way.'
                else coalesce('Staff''s note: ' || new.review_note, 'Ask League Staff if you have questions.') end,
           '/my-team', new.logo_url
      from (select new.captain_id as id
            union
            select tm.user_id from public.team_members tm
             where tm.team_id = new.id and tm.role = 'manager' and tm.left_at is null and not tm.is_emergency) u
     where u.id is not null
    on conflict (user_id, ref_key) do nothing;
    if exists (select 1 from public.team_applications a where a.team_id = new.id and a.submitted_at is not null) then
      perform public.enqueue_notification('team_application_reviewed', jsonb_build_object('team_id', new.id));
    end if;
  end if;
  return null;
exception when others then
  raise warning 'teams_application_outcome: %', sqlerrm;
  return null;
end;
$$;
revoke all on function public.teams_application_outcome() from public, anon, authenticated;
create trigger zz_teams_application_outcome after update of status, captain_id on public.teams
  for each row execute function public.teams_application_outcome();

-- The bot: everything one application post needs (service role).
create function public.team_application_post(p_team_id uuid)
returns jsonb
language sql
stable security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'team_id', t.id, 'name', t.name, 'tag', t.tag, 'team_status', t.status, 'season', s.name,
    'division_asked', (select d.name from public.divisions d where d.id = t.requested_division_id),
    'divisions', coalesce((select jsonb_agg(jsonb_build_object('name', d.name, 'tier', d.tier, 'min_rank', d.min_rank, 'max_rank', d.max_rank)
                             order by d.tier) from public.divisions d where d.season_id = t.season_id), '[]'::jsonb),
    'status', a.status, 'writer', coalesce(w.discord_username, w.activision_id), 'writer_role', a.writer_role,
    'answers', a.answers, 'signals', a.signals, 'quiz_score', public.application_quiz_score(a.quiz),
    'submitted_at', a.submitted_at,
    'reviewer', (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = a.reviewed_by),
    'players', public.application_players(t.id),
    'discord_channel_id', a.discord_channel_id, 'discord_message_id', a.discord_message_id,
    'discord_answers_message_id', a.discord_answers_message_id)
    from public.team_applications a
    join public.teams t on t.id = a.team_id
    join public.seasons s on s.id = t.season_id
    left join public.profiles w on w.id = a.writer_id
   where a.team_id = p_team_id;
$$;
revoke all on function public.team_application_post(uuid) from public, anon, authenticated;
grant execute on function public.team_application_post(uuid) to service_role;

-- Applications waiting 24 and 48 hours, each told once (service role; claimed here).
create function public.team_application_nudges()
returns table (team_id uuid, name text, tag text, hours int)
language sql
security definer
set search_path = ''
as $$
  update public.team_applications a
     set nudges = case when a.submitted_at <= now() - interval '48 hours' then 2 else 1 end
    from public.teams t
   where t.id = a.team_id and t.status = 'pending' and a.status = 'submitted'
     and public.application_role(t.id, a.writer_id) is not null
     and ((a.nudges < 1 and a.submitted_at <= now() - interval '24 hours')
          or (a.nudges < 2 and a.submitted_at <= now() - interval '48 hours'))
  returning a.team_id, t.name, t.tag, case when a.nudges = 2 then 48 else 24 end;
$$;
revoke all on function public.team_application_nudges() from public, anon, authenticated;
grant execute on function public.team_application_nudges() to service_role;

-- ---------------------------------------------------------------------------------------------------------------
-- A manager's rank doesn't count toward the division (they don't play) ...

create or replace function public.team_members_division_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_problem text;
begin
  if new.is_emergency or new.left_at is not null or new.role = 'manager'
     or public.is_internal()
     or coalesce(current_setting('hal.import_claim', true), '') = 'on' then
    return new;
  end if;
  -- Already a player: switching between starter and sub changes nothing.
  if tg_op = 'UPDATE' and old.role <> 'manager' then
    return new;
  end if;
  -- Admin/Staff adding someone else (Content → Teams → Roster): allowed, and the audit trigger logs it.
  if (select auth.uid()) is not null and new.user_id <> (select auth.uid()) and public.can_staff_team(new.team_id) then
    return new;
  end if;
  v_problem := public.division_rank_problem(new.team_id, new.user_id);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  return new;
end;
$$;
-- ... until they become a player.
create trigger team_members_division_rank_role
  before update of role on public.team_members
  for each row when (old.role is distinct from new.role) execute function public.team_members_division_rank();

create or replace function public.team_invites_division_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_problem text;
begin
  if public.is_internal() or new.role = 'manager' then
    return new;
  end if;
  v_problem := public.division_rank_problem(new.team_id, new.user_id);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- ... or their own team's emergency sub, the one way a manager plays.
create function public.roster_requests_manager_rank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_problem text;
begin
  if new.type = 'emergency_sub'
     and exists (select 1 from public.team_members tm where tm.team_id = new.team_id and tm.user_id = new.user_id
                   and tm.role = 'manager' and tm.left_at is null) then
    v_problem := public.division_rank_problem(new.team_id, new.user_id);
    if v_problem is not null then
      raise exception '%', v_problem using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.roster_requests_manager_rank() from public, anon, authenticated;
create trigger roster_requests_manager_rank before insert on public.roster_requests
  for each row execute function public.roster_requests_manager_rank();

-- Creating a team as its manager is one step now, so a creator ranked above the division can manage a team there.
alter table public.teams add column created_as_manager boolean not null default false;
comment on column public.teams.created_as_manager is 'The creator manages the team instead of playing (set at creation only).';

create or replace function public.teams_add_captain()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.captain_id is not null then
    insert into public.team_members (team_id, season_id, user_id, role)
    values (new.id, new.season_id, new.captain_id,
            (case when new.created_as_manager then 'manager' else 'starter' end)::public.member_role);
  end if;
  return new;
end;
$$;

do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.teams_placement()'::regprocedure);
  v_new := replace(v, E'if v_rank is not null and v_rank <> ''top250''', E'if not new.created_as_manager and v_rank is not null and v_rank <> ''top250''');
  if v_new = v then raise exception 'teams_placement: patch point not found'; end if;
  execute v_new;

  v := pg_get_functiondef('public.bring_back_team(uuid, text, text, uuid, boolean, uuid[])'::regprocedure);
  v_new := replace(v, 'requested_division_id, previous_team_id)', 'requested_division_id, previous_team_id, created_as_manager)');
  v_new := replace(v_new, 't.description, v_uid, p_division_id, t.id)', 't.description, v_uid, p_division_id, t.id, coalesce(p_as_manager, false))');
  if strpos(v_new, 'previous_team_id, created_as_manager)') = 0 or strpos(v_new, 'coalesce(p_as_manager, false))') = 0 then
    raise exception 'bring_back_team: patch point not found';
  end if;
  v := v_new;
  v_new := regexp_replace(v, E'  if p_as_manager then\\s+?update public\\.team_members.*?end if;\\s+', '  ');
  if v_new = v then raise exception 'bring_back_team: second patch point not found'; end if;
  execute v_new;
end;
$patch$;
