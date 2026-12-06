-- Self-service claims for Season 1 imported players (imported from the old site's CSV).
-- A signed-in player picks their imported row and submits a claim; Admin/Staff approve or deny it
-- on Control center → Imported players. Approving runs the same link path as "Link account"
-- (import_claim_player: roster spot + stats) and denies every other pending claim on that row.

-- ---------------------------------------------------------------------------------------------
-- 1. Table
-- ---------------------------------------------------------------------------------------------
create table public.imported_player_claims (
  id uuid primary key default gen_random_uuid(),
  imported_player_id uuid not null references public.imported_players (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  note text check (note is null or length(note) <= 300),
  status text not null default 'pending' check (status in ('pending', 'approved', 'denied', 'cancelled')),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  review_note text check (review_note is null or length(review_note) <= 300),
  created_at timestamptz not null default now(),
  check ((status = 'denied') <= (review_note is not null))
);
-- One pending claim per player (they cancel it to pick another row). Several people may claim
-- the same row; approving one denies the rest.
create unique index imported_player_claims_one_pending_idx
  on public.imported_player_claims (user_id) where status = 'pending';
create index imported_player_claims_player_idx on public.imported_player_claims (imported_player_id);
create index imported_player_claims_reviewer_idx on public.imported_player_claims (reviewed_by);
create index imported_player_claims_status_idx on public.imported_player_claims (status, created_at);

alter table public.imported_player_claims enable row level security;
create policy imported_player_claims_read on public.imported_player_claims
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
revoke all on public.imported_player_claims from anon;
revoke insert, update, delete on public.imported_player_claims from authenticated;
grant select on public.imported_player_claims to authenticated;

create trigger audit_staff_change after insert or update or delete on public.imported_player_claims
  for each row execute function public.audit_staff_change();

-- Bot claims for claim posts (no match): the admin alert and the decision DM, once each.
create unique index bot_events_imported_claim_once_idx
  on public.bot_events (kind)
  where match_id is null and kind like 'iclaim_%:%';

-- ---------------------------------------------------------------------------------------------
-- 2. Player side
-- ---------------------------------------------------------------------------------------------

/** Signed in: unclaimed imported players to pick from. Never returns Discord ids. */
create function public.claimable_imported_players(p_search text default null)
returns table (id uuid, name text, activision_id text, team_id uuid, team_name text, team_tag text,
               team_logo_url text, role text, is_captain boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_pat text := case when length(btrim(coalesce(p_search, ''))) >= 2 then public.like_pattern(p_search) end;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  return query
  select ip.id, ip.name, ip.activision_id, t.id, t.name, t.tag, t.logo_url, ip.role::text, ip.is_captain
    from public.imported_players ip
    left join public.teams t on t.id = ip.team_id
   where ip.user_id is null
     and (v_pat is null or ip.name ilike v_pat or ip.activision_id ilike v_pat or t.name ilike v_pat or t.tag ilike v_pat)
   order by t.name nulls last, ip.is_captain desc, ip.name
   limit 100;
end;
$$;
revoke all on function public.claimable_imported_players(text) from public, anon;
grant execute on function public.claimable_imported_players(text) to authenticated;

/** Signed in: whether I'm linked to an imported player, and my claims (newest first). */
create function public.my_imported_claims()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'linked', (
      select jsonb_build_object('name', ip.name, 'team_name', t.name, 'team_tag', t.tag)
        from public.imported_players ip left join public.teams t on t.id = ip.team_id
       where ip.user_id = v_uid
       order by ip.claimed_at limit 1),
    'claims', coalesce((
      select jsonb_agg(x order by x.created_at desc) from (
        select c.id, c.status, c.note, c.review_note, c.reviewed_at, c.created_at,
               ip.name, ip.activision_id, t.name as team_name, t.tag as team_tag
          from public.imported_player_claims c
          join public.imported_players ip on ip.id = c.imported_player_id
          left join public.teams t on t.id = ip.team_id
         where c.user_id = v_uid
         order by c.created_at desc
         limit 10) x), '[]'::jsonb)
  );
end;
$$;
revoke all on function public.my_imported_claims() from public, anon;
grant execute on function public.my_imported_claims() to authenticated;

create function public.claim_imported_player(p_imported_id uuid, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_prof public.profiles;
  ip public.imported_players;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into v_prof from public.profiles where id = v_uid;
  if not found then
    raise exception 'Your profile couldn''t be found' using errcode = 'P0001';
  end if;
  if not v_prof.is_player then
    raise exception 'Non-playing accounts can''t claim a player' using errcode = 'P0001';
  end if;
  if v_note is not null and length(v_note) > 300 then
    raise exception 'Keep the note under 300 characters' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.imported_players where user_id = v_uid) then
    raise exception 'Your account is already linked to a Season 1 player' using errcode = 'P0001';
  end if;
  select * into ip from public.imported_players where id = p_imported_id for update;
  if not found then
    raise exception 'That player wasn''t found' using errcode = 'P0001';
  end if;
  if ip.user_id is not null then
    raise exception 'That player is already linked to an account. If it''s you, tell League Staff.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.imported_player_claims where user_id = v_uid and status = 'pending') then
    raise exception 'You already have a claim waiting. Cancel it first to pick another player.' using errcode = 'P0001';
  end if;

  insert into public.imported_player_claims (imported_player_id, user_id, note)
  values (ip.id, v_uid, v_note)
  returning id into v_id;
  perform public.enqueue_notification('imported_claim_opened', jsonb_build_object('claim_id', v_id));
  return v_id;
end;
$$;
revoke all on function public.claim_imported_player(uuid, text) from public, anon;
grant execute on function public.claim_imported_player(uuid, text) to authenticated;

create function public.cancel_imported_claim(p_claim_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.imported_player_claims;
begin
  if auth.uid() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  select * into c from public.imported_player_claims where id = p_claim_id for update;
  if not found or c.user_id <> auth.uid() then
    raise exception 'Claim not found' using errcode = 'P0001';
  end if;
  if c.status <> 'pending' then
    raise exception 'This claim was already reviewed' using errcode = 'P0001';
  end if;
  update public.imported_player_claims set status = 'cancelled', reviewed_at = now() where id = c.id;
  perform public.enqueue_notification('imported_claim_reviewed', jsonb_build_object('claim_id', c.id));
end;
$$;
revoke all on function public.cancel_imported_claim(uuid) from public, anon;
grant execute on function public.cancel_imported_claim(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 3. Staff side
-- ---------------------------------------------------------------------------------------------

/** Admin/Staff: pending claims (oldest first), then the last 50 reviewed or canceled. */
create function public.admin_imported_claims()
returns table (id uuid, status text, note text, created_at timestamptz, reviewed_at timestamptz, review_note text,
               reviewer_name text,
               user_id uuid, user_discord_name text, user_avatar_url text, user_activision_id text, user_team_tag text,
               imported_id uuid, imported_name text, imported_activision_id text, imported_linked boolean,
               team_id uuid, team_name text, team_tag text, role text, is_captain boolean,
               maps integer, kills integer, deaths integer,
               discord_check text, other_pending integer, recused boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
  with picked as (
    (select c.* from public.imported_player_claims c where c.status = 'pending')
    union all
    (select c.* from public.imported_player_claims c where c.status <> 'pending'
      order by coalesce(c.reviewed_at, c.created_at) desc limit 50)
  )
  select c.id, c.status, c.note, c.created_at, c.reviewed_at, c.review_note,
         coalesce(r.discord_username, r.activision_id),
         u.id, u.discord_username, u.avatar_url, u.activision_id,
         (select t2.tag from public.team_members tm join public.teams t2 on t2.id = tm.team_id
           join public.seasons s on s.id = t2.season_id
          where tm.user_id = u.id and tm.left_at is null and not tm.is_emergency
            and s.status in ('signups', 'regular', 'playoffs')
          order by tm.joined_at desc limit 1),
         ip.id, ip.name, ip.activision_id, ip.user_id is not null,
         t.id, t.name, t.tag, ip.role::text, ip.is_captain,
         coalesce(st.maps, 0), coalesce(st.kills, 0), coalesce(st.deaths, 0),
         case when ip.discord_id is null then 'none'
              when ip.discord_id = u.discord_id then 'match'
              else 'mismatch' end,
         (select count(*)::int from public.imported_player_claims o
           where o.imported_player_id = c.imported_player_id and o.status = 'pending' and o.id <> c.id),
         (t.id is not null and not public.can_staff_team(t.id))
           or exists (select 1 from public.team_members tm
                       where tm.user_id = u.id and tm.left_at is null and not public.can_staff_team(tm.team_id))
    from picked c
    join public.profiles u on u.id = c.user_id
    join public.imported_players ip on ip.id = c.imported_player_id
    left join public.teams t on t.id = ip.team_id
    left join public.profiles r on r.id = c.reviewed_by
    left join lateral (
      select count(*)::int as maps, sum(s.kills)::int as kills, sum(s.deaths)::int as deaths
        from public.imported_map_stats s where s.imported_player_id = ip.id
    ) st on true
   order by c.status <> 'pending', case when c.status = 'pending' then c.created_at end,
            coalesce(c.reviewed_at, c.created_at) desc;
end;
$$;
revoke all on function public.admin_imported_claims() from public, anon;
grant execute on function public.admin_imported_claims() to authenticated;

create function public.admin_review_imported_claim(p_claim_id uuid, p_approve boolean, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.imported_player_claims;
  ip public.imported_players;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_role text;
  v_result text;
  v_other uuid;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  v_role := case when public.is_owner() then 'owner' else 'admin' end;
  if v_note is not null and length(v_note) > 300 then
    raise exception 'Keep the note under 300 characters' using errcode = 'P0001';
  end if;
  if not p_approve and v_note is null then
    raise exception 'Give a reason for denying the claim' using errcode = 'P0001';
  end if;
  select * into c from public.imported_player_claims where id = p_claim_id for update;
  if not found then
    raise exception 'Claim not found' using errcode = 'P0001';
  end if;
  if c.status <> 'pending' then
    raise exception 'This claim was already reviewed or canceled' using errcode = 'P0001';
  end if;
  select * into ip from public.imported_players where id = c.imported_player_id for update;
  if ip.team_id is not null and not public.can_staff_team(ip.team_id) then
    raise exception 'Recused: you''re on this player''s team' using errcode = '42501';
  end if;
  if exists (select 1 from public.team_members tm
              where tm.user_id = c.user_id and tm.left_at is null and not public.can_staff_team(tm.team_id)) then
    raise exception 'Recused: that account is on your team' using errcode = '42501';
  end if;

  if p_approve then
    if ip.user_id is not null then
      raise exception 'This player is already linked to an account: deny the claim' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.imported_players where user_id = c.user_id) then
      raise exception 'That account is already linked to another imported player: deny the claim' using errcode = 'P0001';
    end if;
    v_result := public.import_claim_player(ip.id, c.user_id);
  end if;

  perform set_config('hal.no_audit', 'on', true);
  update public.imported_player_claims
     set status = case when p_approve then 'approved' else 'denied' end,
         reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_note
   where id = c.id;
  if p_approve then
    for v_other in
      update public.imported_player_claims
         set status = 'denied', reviewed_by = auth.uid(), reviewed_at = now(),
             review_note = 'Staff confirmed another account as this player.'
       where imported_player_id = ip.id and status = 'pending' and id <> c.id
      returning id
    loop
      perform public.enqueue_notification('imported_claim_reviewed', jsonb_build_object('claim_id', v_other));
    end loop;
  end if;
  perform set_config('hal.no_audit', '', true);

  if p_approve then
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (auth.uid(), v_role, 'imported_player_linked', 'imported_players', ip.id::text, null,
            jsonb_build_object('user_id', c.user_id, 'how', 'claim', 'claim_id', c.id, 'result', v_result)
              || case when v_note is not null then jsonb_build_object('reason', v_note) else '{}'::jsonb end);
  else
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (auth.uid(), v_role, 'imported_claim_denied', 'imported_player_claims', c.id::text, null,
            jsonb_build_object('user_id', c.user_id, 'imported_player_id', ip.id, 'name', ip.name, 'reason', v_note));
  end if;
  perform public.enqueue_notification('imported_claim_reviewed', jsonb_build_object('claim_id', c.id));
  return jsonb_build_object('status', case when p_approve then 'approved' else 'denied' end, 'result', v_result);
end;
$$;
revoke all on function public.admin_review_imported_claim(uuid, boolean, text) from public, anon;
grant execute on function public.admin_review_imported_claim(uuid, boolean, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- 4. Overview count
-- ---------------------------------------------------------------------------------------------
create or replace function public.admin_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_week_start timestamptz := (date_trunc('week', now() at time zone 'America/New_York')) at time zone 'America/New_York';
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'open_mismatch_matches', (
      select count(distinct mm.match_id) from public.stat_mismatches s
        join public.match_maps mm on mm.id = s.match_map_id where s.resolved_at is null),
    'open_mismatch_fields', (select count(*) from public.stat_mismatches where resolved_at is null),
    'open_disputes', (select count(*) from public.disputes where status = 'open'),
    'pending_roster_requests', (
      select count(*) from public.roster_requests
       where status = 'pending' and (type <> 'emergency_sub' or player_confirmed_at is not null)),
    'pending_teams', (
      select count(*) from public.teams t join public.seasons s on s.id = t.season_id
       where t.status = 'pending' and s.status in ('signups', 'regular', 'playoffs')),
    'unreported_past_24h', (
      select count(*) from public.matches
       where status in ('scheduled', 'checkin_open', 'live', 'awaiting_reports')
         and not time_tbd
         and scheduled_at < now() - interval '24 hours'),
    'matches_this_week', (
      select count(*) from public.matches
       where scheduled_at >= v_week_start and scheduled_at < v_week_start + interval '7 days'),
    'needs_time', (
      select count(*) from public.matches
       where time_tbd and status = 'scheduled' and stage in ('regular', 'playoff')
         and play_by < v_week_start + interval '7 days'),
    'past_deadline', (
      select count(*) from public.matches
       where time_tbd and status = 'scheduled' and stage in ('regular', 'playoff') and play_by <= now()),
    'pending_imported_claims', (select count(*) from public.imported_player_claims where status = 'pending'),
    'week_start', v_week_start
  );
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- 5. Readable audit lines: approvals reuse imported_player_linked (how = claim); denials are new.
-- ---------------------------------------------------------------------------------------------
do $do$
declare
  v_def text := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_old_suffix text := $s$case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)' else '' end$s$;
  v_new_suffix text := $s$case when p_new ->> 'how' = 'discord' then ' (signed in with Discord)'
                when p_new ->> 'how' = 'claim' then ' (approved their claim' || coalesce(': ' || (p_new ->> 'reason'), '') || ')'
                else '' end$s$;
  v_anchor text := $s$when p_action = 'imported_players_merged' then$s$;
  v_denied text := $s$when p_action = 'imported_claim_denied' then
      public.role_label(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown')
      || ' denied the claim of ' || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> 'user_id'), 'a player')
      || ' to imported player ' || coalesce(p_new ->> 'name', 'a player')
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    $s$;
begin
  if position(v_old_suffix in v_def) = 0 or position(v_anchor in v_def) = 0 then
    raise exception 'audit_summary changed: update this migration';
  end if;
  v_def := replace(v_def, v_old_suffix, v_new_suffix);
  v_def := replace(v_def, v_anchor, v_denied || v_anchor);
  execute v_def;
end;
$do$;
