-- Rank changes for Player Integrity (owner, Dec 16, 2026). When a player changes the rank on their
-- profile, the Integrity Director checks they aren't lying (a lower rank can put a player in a lower
-- division). Rules:
--   * Any drop is flagged (Crimson 3 → Crimson 1, Diamond → Platinum, ...).
--   * A rise of one step (Gold → Platinum, Crimson 1 → Crimson 2) is ignored; a rise of two or more
--     steps is flagged as a "big jump" (posted without a ping).
--   * Setting a rank for the first time, and an old "Crimson" player choosing a Crimson tier, are
--     not changes.
-- Steps (rank_step): Bronze 1, Silver 2, Gold 3, Platinum 4, Diamond 5, Crimson (old) and Crimson 1
-- 6, Crimson 2 7, Crimson 3 8, Iridescent 9, Top 250 10.
-- Every flagged change is one rank_change_reviews row, shown on Control center → Player Integrity
-- and posted in #integrity by the scheduler. This runs in every season and between seasons; it
-- doesn't follow seasons.integrity_enabled (which only switches off the stat-based flags).
-- Actions: "Rank checks out" (integrity_rank_ok) and "Put the old rank back" (integrity_rank_revert,
-- reason required). The player is never messaged. Reasons stay private; the audit lines are public.

create function public.rank_step(p_rank public.cod_rank)
returns integer
language sql
immutable
set search_path = ''
as $$
  select case p_rank
           when 'bronze' then 1 when 'silver' then 2 when 'gold' then 3 when 'platinum' then 4
           when 'diamond' then 5 when 'crimson' then 6 when 'crimson_1' then 6 when 'crimson_2' then 7
           when 'crimson_3' then 8 when 'iridescent' then 9 when 'top250' then 10
         end;
$$;
comment on function public.rank_step(public.cod_rank) is
  'Rank order for rank-change checks; old Crimson counts as Crimson 1. Mirrors rankStep() in apps/web/src/lib/integrity.ts.';

/** "crimson_2" → "Crimson 2", "top250" → "Top 250" (RANK_LABELS on the site, rankText in the bot). */
create function public.rank_label(p_rank text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when p_rank is null then 'not set' when p_rank = 'top250' then 'Top 250'
              else initcap(replace(p_rank, '_', ' ')) end;
$$;

/** 'drop', 'jump (2+ steps up) or null (not worth a look). Mirrors rankChangeKind() on the site. */
create function public.rank_change_kind(p_from public.cod_rank, p_to public.cod_rank)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
           when p_from is null or p_to is null or p_from = p_to then null
           -- An old "Crimson" player choosing their tier.
           when p_from = 'crimson' and p_to in ('crimson_1', 'crimson_2', 'crimson_3') then null
           when public.rank_step(p_to) < public.rank_step(p_from) then 'drop'
           when public.rank_step(p_to) - public.rank_step(p_from) >= 2 then 'jump'
         end;
$$;

create table public.rank_change_reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  from_rank public.cod_rank not null,
  to_rank public.cod_rank not null,
  direction text not null check (direction in ('drop', 'jump')),
  steps integer not null,
  changed_at timestamptz not null default now(),
  -- Their team when they changed it (snapshot; no foreign key needed for reads).
  team_id uuid references public.teams (id) on delete set null,
  status text not null default 'open' check (status in ('open', 'ok', 'reverted')),
  -- No foreign key on purpose: a second rank_change_reviews → profiles key would make embeds ambiguous.
  reviewed_by uuid,
  reviewed_at timestamptz,
  review_note text check (review_note is null or char_length(review_note) <= 500),
  -- The #integrity post (the bot; service role).
  discord_channel_id text,
  discord_message_id text,
  discord_claimed_at timestamptz,
  discord_outcome_at timestamptz
);
create index rank_change_reviews_status_idx on public.rank_change_reviews (status, changed_at);
create index rank_change_reviews_user_idx on public.rank_change_reviews (user_id, changed_at);
create index rank_change_reviews_team_idx on public.rank_change_reviews (team_id);
alter table public.rank_change_reviews enable row level security;
comment on table public.rank_change_reviews is
  'Player Integrity: rank drops and big jumps players made on their profile. No policies: read and write through integrity_rank_* functions only.';

/** After a player saves a new rank: flag a drop or a big jump. */
create function public.profiles_rank_review()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_kind text := public.rank_change_kind(old.cod_rank, new.cod_rank);
begin
  -- Only the player's own saves (staff reverts and scripts run internal or as the service role).
  if v_kind is null or not new.is_player or public.is_internal() or (select auth.uid()) is distinct from new.id then
    return null;
  end if;
  insert into public.rank_change_reviews (user_id, from_rank, to_rank, direction, steps, team_id)
  values (new.id, old.cod_rank, new.cod_rank, v_kind, public.rank_step(new.cod_rank) - public.rank_step(old.cod_rank),
          (select tm.team_id
             from public.team_members tm
             join public.seasons s on s.id = tm.season_id
            where tm.user_id = new.id and tm.left_at is null and not tm.is_emergency
              and s.status in ('signups', 'regular', 'playoffs')
            order by tm.joined_at desc
            limit 1));
  return null;
end;
$$;
revoke all on function public.profiles_rank_review() from public, anon, authenticated;
create trigger profiles_rank_review after update of cod_rank on public.profiles
  for each row execute function public.profiles_rank_review();

/** One rank change as the tab and the bot show it. */
create function public.integrity_rank_json(r public.rank_change_reviews)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', r.id, 'direction', r.direction, 'steps', r.steps, 'from_rank', r.from_rank, 'to_rank', r.to_rank,
    'changed_at', r.changed_at, 'status', r.status, 'reviewed_at', r.reviewed_at, 'review_note', r.review_note,
    'reviewed_by', (select p.discord_username from public.profiles p where p.id = r.reviewed_by),
    'team_then', (select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag) from public.teams t where t.id = r.team_id),
    -- Their other flagged rank changes (any status), so repeat changers stand out.
    'other_changes', (select count(*) from public.rank_change_reviews o where o.user_id = r.user_id and o.id <> r.id),
    'player', public.integrity_player_json(r.user_id));
$$;
revoke all on function public.integrity_rank_json(public.rank_change_reviews) from public, anon, authenticated;

/** Player Integrity tab: open rank changes (oldest first) and the last 50 reviewed. */
create function public.integrity_rank_changes()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'open', coalesce((select jsonb_agg(public.integrity_rank_json(r) order by r.changed_at)
                        from public.rank_change_reviews r where r.status = 'open'), '[]'::jsonb),
    'reviewed', coalesce((select jsonb_agg(q.j order by q.at desc)
                            from (select public.integrity_rank_json(r) as j, r.reviewed_at as at
                                    from public.rank_change_reviews r
                                   where r.status <> 'open'
                                   order by r.reviewed_at desc
                                   limit 50) q), '[]'::jsonb));
end;
$$;
revoke all on function public.integrity_rank_changes() from public, anon;
grant execute on function public.integrity_rank_changes() to authenticated;

create function public.integrity_rank_for_update(p_id uuid)
returns public.rank_change_reviews
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.rank_change_reviews;
begin
  if not public.is_integrity() then
    raise exception 'Integrity Directors and Admins only' using errcode = '42501';
  end if;
  select * into r from public.rank_change_reviews where id = p_id for update;
  if not found then
    raise exception 'Rank change not found' using errcode = 'P0002';
  end if;
  if r.status <> 'open' then
    raise exception 'This rank change has already been reviewed' using errcode = 'P0001';
  end if;
  if public.integrity_recused(r.user_id) then
    raise exception 'Recused: you can''t review yourself or a player on your own team' using errcode = '42501';
  end if;
  return r;
end;
$$;
revoke all on function public.integrity_rank_for_update(uuid) from public, anon, authenticated;

/** "Rank checks out": nothing changes for the player. */
create function public.integrity_rank_ok(p_id uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.rank_change_reviews;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  r := public.integrity_rank_for_update(p_id);
  if char_length(coalesce(v_note, '')) > 500 then
    raise exception 'Keep the note under 500 characters' using errcode = 'P0001';
  end if;
  update public.rank_change_reviews
     set status = 'ok', reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_note
   where id = r.id;
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), public.integrity_actor_role(), 'rank_change_cleared', 'rank_change_reviews', r.id::text, null,
          jsonb_build_object('user_id', r.user_id, 'from_rank', r.from_rank, 'to_rank', r.to_rank));
end;
$$;
revoke all on function public.integrity_rank_ok(uuid, text) from public, anon;
grant execute on function public.integrity_rank_ok(uuid, text) to authenticated;

/**
 * "Put the old rank back": the profile gets from_rank again (only while it still shows to_rank),
 * and the rank recorded for a season still in signups follows it. Reason required (private).
 */
create function public.integrity_rank_revert(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  r public.rank_change_reviews;
  v_reason text := btrim(coalesce(p_reason, ''));
  v_now public.cod_rank;
  v_season uuid;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
begin
  r := public.integrity_rank_for_update(p_id);
  if char_length(v_reason) not between 1 and 500 then
    raise exception 'Give a reason (up to 500 characters)' using errcode = 'P0001';
  end if;
  select cod_rank into v_now from public.profiles where id = r.user_id for update;
  if v_now is distinct from r.to_rank then
    raise exception 'They''ve changed their rank again since (it''s % now). Mark this one as checked and review the newer change.',
      public.rank_label(v_now::text) using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.profiles set cod_rank = r.from_rank where id = r.user_id;
  for v_season in
    select spr.season_id from public.season_player_ranks spr
      join public.seasons s on s.id = spr.season_id
     where spr.user_id = r.user_id and s.status in ('draft', 'signups')
  loop
    perform public.record_season_rank(v_season, r.user_id);
  end loop;
  update public.rank_change_reviews
     set status = 'reverted', reviewed_by = auth.uid(), reviewed_at = now(), review_note = v_reason
   where id = r.id;
  perform set_config('hal.internal', v_prev_internal, true);
  perform set_config('hal.no_audit', v_prev_audit, true);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), public.integrity_actor_role(), 'rank_change_reverted', 'rank_change_reviews', r.id::text, null,
          jsonb_build_object('user_id', r.user_id, 'from_rank', r.from_rank, 'to_rank', r.to_rank));
end;
$$;
revoke all on function public.integrity_rank_revert(uuid, text) from public, anon;
grant execute on function public.integrity_rank_revert(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------
-- Bot (#integrity, service role).
-- ---------------------------------------------------------------------------------------------
/** Claims up to p_limit open rank changes not posted yet (a claim older than 10 minutes is retried). */
create function public.integrity_rank_feed_claim(p_limit integer default 10)
returns setof jsonb
language sql
security definer
set search_path = ''
as $$
  with picked as (
    update public.rank_change_reviews r
       set discord_claimed_at = now()
     where r.id in (
       select r2.id from public.rank_change_reviews r2
        where r2.status = 'open' and r2.discord_message_id is null
          and (r2.discord_claimed_at is null or r2.discord_claimed_at < now() - interval '10 minutes')
        order by r2.changed_at
        limit greatest(1, least(coalesce(p_limit, 10), 25))
        for update skip locked)
    returning r.*
  )
  select public.integrity_rank_json(p) from picked p order by p.changed_at;
$$;
revoke all on function public.integrity_rank_feed_claim(integer) from public, anon, authenticated;
grant execute on function public.integrity_rank_feed_claim(integer) to service_role;

/** Reviewed rank changes whose #integrity post still shows them as open. */
create function public.integrity_rank_feed_outcomes(p_limit integer default 10)
returns table (id uuid, status text, from_rank public.cod_rank, to_rank public.cod_rank, reviewed_by text,
               discord_channel_id text, discord_message_id text, activision_id text, discord_username text)
language sql
stable
security definer
set search_path = ''
as $$
  select r.id, r.status, r.from_rank, r.to_rank,
         (select p.discord_username from public.profiles p where p.id = r.reviewed_by),
         r.discord_channel_id, r.discord_message_id, u.activision_id, u.discord_username
    from public.rank_change_reviews r
    join public.profiles u on u.id = r.user_id
   where r.status <> 'open' and r.discord_message_id is not null and r.discord_outcome_at is null
   order by r.reviewed_at
   limit greatest(1, least(coalesce(p_limit, 10), 25));
$$;
revoke all on function public.integrity_rank_feed_outcomes(integer) from public, anon, authenticated;
grant execute on function public.integrity_rank_feed_outcomes(integer) to service_role;

-- Readable audit lines (the reason stays private).
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action in (''rank_change_cleared'', ''rank_change_reverted'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''integrity'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''rank_change_cleared'' then '' checked the rank change of '' else '' put back the old rank of '' end\n'
    '      || coalesce((select p.activision_id from public.profiles p where p.id::text = p_new ->> ''user_id''), ''a player'')\n'
    '      || case p_action when ''rank_change_cleared'' then '' ('' || public.rank_label(p_new ->> ''from_rank'') || '' → ''\n'
    '                         || public.rank_label(p_new ->> ''to_rank'') || ''): no action''\n'
    '                       else '': '' || public.rank_label(p_new ->> ''from_rank'') || '' (they had changed it to ''\n'
    '                         || public.rank_label(p_new ->> ''to_rank'') || '')'' end\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
