-- Scrim finder: practice matches between league teams, found on /scrims or in #scrims.
--   * A captain, co-captain or manager of an approved team posts a time; the first other team to accept gets it.
--   * Nothing here counts: no matches row, standings, stats, XP or forfeits. Scrims only read the league's matches,
--     to refuse a time too close to one.
--   * The bot keeps the #scrims post and a private channel for the two teams (_shared/scrim_flow.ts).
-- scrims has no grants: everything goes through the functions below. scrim_activity is the only readable table,
-- so open pages know when to reload.

create table public.scrims (
  id uuid primary key default gen_random_uuid(),
  -- Null when the team was deleted; scrims_tidy() then calls the scrim off.
  team_id uuid references public.teams (id) on delete set null,
  opponent_team_id uuid references public.teams (id) on delete set null,
  starts_at timestamptz not null,
  best_of integer not null default 5 check (best_of in (1, 3, 5, 7)),
  note text check (char_length(note) <= 200),
  status text not null default 'open' check (status in ('open', 'set', 'canceled')),
  created_by uuid references public.profiles (id) on delete set null,
  accepted_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  canceled_at timestamptz,
  -- The team that called it off. Null with canceled_at set = Staff or the bot. No foreign key: only read here.
  canceled_team_id uuid,
  canceled_reason text,
  -- Written by the bot only.
  post_channel_id text,
  post_message_id text,
  post_hash text,
  post_claimed_at timestamptz,
  room_channel_id text,
  room_claimed_at timestamptz,
  room_told_at timestamptz,
  reminded_at timestamptz,
  cancel_told_at timestamptz,
  discord_done_at timestamptz,
  check (opponent_team_id is null or opponent_team_id <> team_id)
);
create index scrims_team_idx on public.scrims (team_id, starts_at);
create index scrims_opponent_idx on public.scrims (opponent_team_id, starts_at);
create index scrims_starts_idx on public.scrims (starts_at) where status <> 'canceled';
create index scrims_discord_idx on public.scrims (starts_at) where discord_done_at is null;
create index scrims_created_by_idx on public.scrims (created_by);
create index scrims_accepted_by_idx on public.scrims (accepted_by);

create table public.scrim_activity (
  id boolean primary key default true check (id),
  changed_at timestamptz not null default now()
);

alter table public.scrims enable row level security;
alter table public.scrim_activity enable row level security;
revoke all on public.scrims, public.scrim_activity from anon, authenticated;
grant select on public.scrim_activity to anon, authenticated;
create policy "scrim_activity: public read" on public.scrim_activity for select to anon, authenticated using (true);

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.scrim_activity;
  end if;
end;
$$;

alter table public.notifications drop constraint notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind in (
  'comment_reply', 'comment_mention', 'match_reminder', 'playoff_seeded', 'playoff_match', 'champion',
  'match_time_proposed', 'match_time_declined', 'match_time_set', 'team_application', 'team_invite',
  'tournament_invite', 'tournament_match', 'tournament_update', 'scrim_set', 'scrim_canceled'));

-- ---------------------------------------------------------------------------------------------
-- Internal helpers (no grants)
-- ---------------------------------------------------------------------------------------------
/** An approved, unbanned team of the running season. */
create function public.scrim_team_ok(p_team uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.teams t join public.seasons s on s.id = t.season_id
     where t.id = p_team and t.status = 'approved' and t.banned_at is null and s.status in ('signups', 'regular', 'playoffs'));
$$;

/** The person's team in the running season, when it can scrim. */
create function public.scrim_team_of(p_user uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select tm.team_id from public.team_members tm
   where tm.user_id = p_user and tm.left_at is null and not tm.is_emergency and public.scrim_team_ok(tm.team_id)
   limit 1;
$$;

/** The team this person can post and answer for, or a clear error. */
create function public.scrim_require_captain(p_actor uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
  v_team uuid := public.scrim_team_of(p_actor);
begin
  if p_actor is null then
    raise exception 'Sign in first.' using errcode = '42501';
  end if;
  if exists (select 1 from public.profiles p where p.id = p_actor and p.banned_until > now()) then
    raise exception 'You are banned from league play.' using errcode = '42501';
  end if;
  if v_team is null then
    raise exception 'Scrims are for approved league teams, and you''re not on one right now.' using errcode = 'P0001';
  end if;
  if not public.is_captain_of_for(p_actor, v_team) then
    raise exception 'Only your captain, co-captains or manager can set up scrims.' using errcode = '42501';
  end if;
  return v_team;
end;
$$;

/** What the team already plays within 2 hours of a time, or null. */
create function public.scrim_clash(p_team uuid, p_at timestamptz, p_except uuid default null)
returns text language sql stable security definer set search_path = '' as $$
  select x.what from (
    select 'a league match' as what, m.scheduled_at as at from public.matches m
     where p_team in (m.home_team_id, m.away_team_id) and not m.time_tbd and m.status in ('scheduled', 'checkin_open', 'live')
    union all
    select 'a scrim', s.starts_at from public.scrims s
     where p_team in (s.team_id, s.opponent_team_id) and s.status = 'set' and s.id is distinct from p_except
  ) x
   where x.at > p_at - interval '2 hours' and x.at < p_at + interval '2 hours'
   order by x.at limit 1;
$$;

create function public.scrim_team_label(p_team uuid)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select t.tag from public.teams t where t.id = p_team), 'A team');
$$;

/** Bell notice for a team's roster, the manager included. */
create function public.scrim_notify(p_scrim uuid, p_team uuid, p_kind text, p_key text, p_title text, p_body text)
returns void language sql security definer set search_path = '' as $$
  insert into public.notifications (user_id, kind, ref_key, title, body, link, image_url, event_at)
  select tm.user_id, p_kind, format('scrim:%s:%s', s.id, p_key), left(p_title, 200), left(p_body, 300), '/scrims',
         (select t.logo_url from public.teams t where t.id = case when p_team = s.team_id then s.opponent_team_id else s.team_id end),
         s.starts_at
    from public.scrims s
    join public.team_members tm on tm.team_id = p_team and tm.left_at is null and not tm.is_emergency
   where s.id = p_scrim
  on conflict (user_id, ref_key) do nothing;
$$;

/** Pages reload, and the bot redraws the post. */
create function public.scrims_changed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.scrim_activity (id) values (true) on conflict (id) do update set changed_at = clock_timestamp();
  perform public.discord_sync_enqueue('scrim_changed', jsonb_build_object('scrim_id', new.id));
  return null;
end;
$$;
create trigger scrims_inserted after insert on public.scrims for each row execute function public.scrims_changed();
create trigger scrims_status_changed after update of status on public.scrims for each row
  when (old.status is distinct from new.status) execute function public.scrims_changed();

/** Calls a scrim off and tells the rosters that still need to hear it. */
create function public.scrim_call_off(p_scrim uuid, p_by_team uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.scrims;
  v_team uuid;
begin
  select * into s from public.scrims where id = p_scrim for update;
  update public.scrims set status = 'canceled', canceled_at = now(), canceled_team_id = p_by_team, canceled_reason = p_reason where id = s.id;
  delete from public.notifications where ref_key = format('scrim:%s:set', s.id) and read_at is null;
  if s.status = 'set' or p_by_team is null then
    foreach v_team in array array_remove(array[s.team_id, s.opponent_team_id], null) loop
      continue when v_team is not distinct from p_by_team;
      perform public.scrim_notify(s.id, v_team, 'scrim_canceled', 'off',
        case when s.status = 'set' then 'Scrim called off: ' || public.scrim_team_label(s.team_id) || ' vs ' || public.scrim_team_label(s.opponent_team_id)
             else 'Your scrim post was taken down' end,
        coalesce(p_reason, case when p_by_team is null then null else public.scrim_team_label(p_by_team) || ' can''t make it.' end));
    end loop;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Actions. The *_as versions are the bot's (service role); the site's wrap them with the caller.
-- One lock for all of them, so two teams can't take the same post or double-book themselves.
-- ---------------------------------------------------------------------------------------------
create function public.scrim_post_as(p_actor uuid, p_starts_at timestamptz, p_best_of integer, p_note text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_team uuid := public.scrim_require_captain(p_actor);
  v_at timestamptz := date_trunc('minute', p_starts_at);
  v_note text := nullif(btrim(regexp_replace(coalesce(p_note, ''), '\s+', ' ', 'g')), '');
  v_clash text;
  v_id uuid;
begin
  perform pg_advisory_xact_lock(hashtext('hsl.scrims'));
  if v_at is null or v_at < now() + interval '15 minutes' then
    raise exception 'Pick a time at least 15 minutes from now.' using errcode = 'P0001';
  end if;
  if v_at > now() + interval '14 days' then
    raise exception 'Scrims can be posted up to 14 days ahead.' using errcode = 'P0001';
  end if;
  if p_best_of is null or p_best_of not in (1, 3, 5, 7) then
    raise exception 'A scrim is a best of 1, 3, 5 or 7.' using errcode = 'P0001';
  end if;
  if char_length(v_note) > 200 then
    raise exception 'Keep the note under 200 characters.' using errcode = 'P0001';
  end if;
  v_clash := public.scrim_clash(v_team, v_at);
  if v_clash is not null then
    raise exception 'Your team has % within 2 hours of that time.', v_clash using errcode = 'P0001';
  end if;
  if exists (select 1 from public.scrims s where s.team_id = v_team and s.status = 'open' and s.starts_at > now()
              and s.starts_at > v_at - interval '1 hour' and s.starts_at < v_at + interval '1 hour') then
    raise exception 'Your team already has a post for about that time.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.scrims s where s.team_id = v_team and s.status = 'open' and s.starts_at > now()) >= 3 then
    raise exception 'Your team already has 3 open scrim posts. Take one down first.' using errcode = 'P0001';
  end if;
  -- Every post is a Discord message, so posting and withdrawing over and over has an end.
  if (select count(*) from public.scrims s where s.team_id = v_team and s.created_at > now() - interval '1 day') >= 12 then
    raise exception 'Your team has posted a lot of scrims today. Try again tomorrow.' using errcode = 'P0001';
  end if;
  insert into public.scrims (team_id, starts_at, best_of, note, created_by) values (v_team, v_at, p_best_of, v_note, p_actor)
  returning id into v_id;
  return v_id;
end;
$$;

/** Why this team can't take the scrim, or null. */
create function public.scrim_accept_problem(p_scrim public.scrims, p_team uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_clash text;
begin
  if p_scrim.status = 'set' then return 'Another team already took this scrim.'; end if;
  if p_scrim.status <> 'open' or not public.scrim_team_ok(p_scrim.team_id) then return 'This scrim was taken down.'; end if;
  if p_scrim.starts_at <= now() then return 'This scrim''s start time has passed.'; end if;
  if p_scrim.team_id = p_team then return 'This is your own team''s post.'; end if;
  v_clash := public.scrim_clash(p_team, p_scrim.starts_at);
  if v_clash is not null then return 'Your team has ' || v_clash || ' within 2 hours of that time.'; end if;
  if public.scrim_clash(p_scrim.team_id, p_scrim.starts_at) is not null then return 'That team is no longer free at that time.'; end if;
  return null;
end;
$$;

create function public.scrim_accept_as(p_actor uuid, p_scrim uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_team uuid := public.scrim_require_captain(p_actor);
  s public.scrims;
  v_problem text;
  v_title text;
  v_body text;
begin
  perform pg_advisory_xact_lock(hashtext('hsl.scrims'));
  select * into s from public.scrims where id = p_scrim for update;
  if not found then
    raise exception 'That scrim doesn''t exist anymore.' using errcode = 'P0002';
  end if;
  v_problem := public.scrim_accept_problem(s, v_team);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  update public.scrims set status = 'set', opponent_team_id = v_team, accepted_by = p_actor, accepted_at = now() where id = s.id;
  -- Neither team is free around that time anymore.
  update public.scrims x set status = 'canceled', canceled_at = now(), canceled_team_id = x.team_id
   where x.team_id in (s.team_id, v_team) and x.status = 'open' and x.id <> s.id
     and x.starts_at > s.starts_at - interval '2 hours' and x.starts_at < s.starts_at + interval '2 hours';
  v_title := 'Scrim set: ' || public.scrim_team_label(s.team_id) || ' vs ' || public.scrim_team_label(v_team);
  v_body := public.scrim_team_label(v_team) || ' accepted. Best of ' || s.best_of || '. It doesn''t count toward the league.';
  perform public.scrim_notify(s.id, s.team_id, 'scrim_set', 'set', v_title, v_body);
  perform public.scrim_notify(s.id, v_team, 'scrim_set', 'set', v_title, v_body);
end;
$$;

/** The posting team takes its open post down, or either team calls a set scrim off before it starts. */
create function public.scrim_cancel_as(p_actor uuid, p_scrim uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_team uuid := public.scrim_require_captain(p_actor);
  s public.scrims;
begin
  perform pg_advisory_xact_lock(hashtext('hsl.scrims'));
  select * into s from public.scrims where id = p_scrim for update;
  if not found or (v_team is distinct from s.team_id and v_team is distinct from s.opponent_team_id) then
    raise exception 'That isn''t your team''s scrim.' using errcode = '42501';
  end if;
  if s.status = 'canceled' then
    raise exception 'This scrim was already called off.' using errcode = 'P0001';
  end if;
  if s.starts_at <= now() then
    raise exception 'This scrim''s start time has passed.' using errcode = 'P0001';
  end if;
  perform public.scrim_call_off(s.id, v_team, null);
end;
$$;

create function public.scrim_post(p_starts_at timestamptz, p_best_of integer, p_note text default null)
returns uuid language sql security definer set search_path = '' as $$
  select public.scrim_post_as(auth.uid(), p_starts_at, p_best_of, p_note);
$$;
create function public.scrim_accept(p_scrim uuid)
returns void language sql security definer set search_path = '' as $$
  select public.scrim_accept_as(auth.uid(), p_scrim);
$$;
create function public.scrim_cancel(p_scrim uuid)
returns void language sql security definer set search_path = '' as $$
  select public.scrim_cancel_as(auth.uid(), p_scrim);
$$;

/** Staff take a post down or call a scrim off, with a public reason. */
create function public.admin_remove_scrim(p_scrim uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.scrims;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  if v_reason is null or char_length(v_reason) not between 3 and 300 then
    raise exception 'Give a reason (3 to 300 characters). It''s public.' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtext('hsl.scrims'));
  select * into s from public.scrims where id = p_scrim for update;
  if not found or s.status = 'canceled' then
    raise exception 'That scrim is already gone.' using errcode = 'P0002';
  end if;
  if not public.can_staff_team(s.team_id) or (s.opponent_team_id is not null and not public.can_staff_team(s.opponent_team_id)) then
    raise exception 'Recused: you''re on one of these teams.' using errcode = '42501';
  end if;
  perform public.scrim_call_off(s.id, null, 'League Staff: ' || v_reason);
  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end, 'scrim_removed', 'scrims', s.id::text,
          jsonb_build_object('teams', public.scrim_team_label(s.team_id) || case when s.opponent_team_id is null then '' else ' vs ' || public.scrim_team_label(s.opponent_team_id) end,
                             'set', s.opponent_team_id is not null, 'note', s.note, 'reason', v_reason));
end;
$$;

/** Scheduler: calls off upcoming scrims of teams that were removed, banned or whose season ended. */
create function public.scrims_tidy()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n integer := 0;
begin
  perform pg_advisory_xact_lock(hashtext('hsl.scrims'));
  for r in select s.id, s.status, s.opponent_team_id from public.scrims s
            where s.status in ('open', 'set') and s.starts_at > now()
              and (not public.scrim_team_ok(s.team_id) or (s.status = 'set' and not public.scrim_team_ok(s.opponent_team_id)))
  loop
    perform public.scrim_call_off(r.id, null, 'One of the teams isn''t in the league anymore, or the season ended.');
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ---------------------------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------------------------
create function public.scrim_team_json(p_team uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', t.id, 'name', t.name, 'tag', t.tag, 'logo_url', t.logo_url,
           'division_id', case when d.n > 1 then t.division_id end,
           'division', case when d.n > 1 then (select x.name from public.divisions x where x.id = t.division_id) end)
    from public.teams t
    cross join lateral (select count(*) as n from public.divisions x where x.season_id = t.season_id) d
   where t.id = p_team;
$$;

/**
 * /scrims: open posts and set scrims (until 3 hours after the start), soonest first, plus what the viewer's
 * team can do. `problem` says why the viewer's team can't accept; the channel is only for the two teams.
 */
create function public.scrim_board()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := auth.uid();
  v_team uuid := case when auth.uid() is null then null else public.scrim_team_of(auth.uid()) end;
  v_captain boolean := v_team is not null and public.is_captain_of_for(auth.uid(), v_team)
    and not exists (select 1 from public.profiles p where p.id = v_me and p.banned_until > now());
begin
  return jsonb_build_object(
    'team_id', v_team,
    'can_manage', v_captain,
    'scrims', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', s.id, 'status', s.status, 'starts_at', s.starts_at, 'best_of', s.best_of, 'note', s.note,
               'team', public.scrim_team_json(s.team_id), 'opponent', public.scrim_team_json(s.opponent_team_id),
               'problem', case when v_captain and s.status = 'open' and s.team_id <> v_team then public.scrim_accept_problem(s, v_team) end,
               'channel_id', case when v_team in (s.team_id, s.opponent_team_id) then s.room_channel_id end
             ) order by s.starts_at, s.created_at), '[]')
        from public.scrims s
       where public.scrim_team_ok(s.team_id)
         and ((s.status = 'open' and s.starts_at > now())
           or (s.status = 'set' and s.starts_at > now() - interval '3 hours' and public.scrim_team_ok(s.opponent_team_id)))));
end;
$$;

/** The bot's /scrim cancel list: what this captain can still call off. */
create function public.cancelable_scrims_for(p_actor uuid)
returns table (scrim_id uuid, status text, starts_at timestamptz, opponent_tag text)
language sql stable security definer set search_path = '' as $$
  select s.id, s.status, s.starts_at,
         case when s.status = 'set' then public.scrim_team_label(case when s.team_id = t.id then s.opponent_team_id else s.team_id end) end
    from (select public.scrim_team_of(p_actor) as id) t
    join public.scrims s on t.id in (s.team_id, s.opponent_team_id)
   where public.is_captain_of_for(p_actor, t.id) and s.status in ('open', 'set') and s.starts_at > now()
   order by s.starts_at limit 25;
$$;

-- ---------------------------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------------------------
revoke all on function
  public.scrim_team_ok(uuid), public.scrim_team_of(uuid), public.scrim_require_captain(uuid),
  public.scrim_clash(uuid, timestamptz, uuid), public.scrim_team_label(uuid),
  public.scrim_notify(uuid, uuid, text, text, text, text), public.scrims_changed(), public.scrim_call_off(uuid, uuid, text),
  public.scrim_accept_problem(public.scrims, uuid), public.scrim_team_json(uuid),
  public.scrim_post_as(uuid, timestamptz, integer, text), public.scrim_accept_as(uuid, uuid), public.scrim_cancel_as(uuid, uuid),
  public.scrims_tidy(), public.cancelable_scrims_for(uuid),
  public.scrim_post(timestamptz, integer, text), public.scrim_accept(uuid), public.scrim_cancel(uuid),
  public.admin_remove_scrim(uuid, text), public.scrim_board()
from public, anon, authenticated;
grant execute on function
  public.scrim_post_as(uuid, timestamptz, integer, text), public.scrim_accept_as(uuid, uuid), public.scrim_cancel_as(uuid, uuid),
  public.scrims_tidy(), public.cancelable_scrims_for(uuid)
to service_role;
grant execute on function
  public.scrim_post(timestamptz, integer, text), public.scrim_accept(uuid), public.scrim_cancel(uuid), public.admin_remove_scrim(uuid, text)
to authenticated;
grant execute on function public.scrim_board() to anon, authenticated;

do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action = ''scrim_removed'' then\n'
    '      public.role_label(coalesce(p_actor_role, ''admin'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case when (p_new ->> ''set'')::boolean then '' called off the scrim '' else '' took down the scrim post of '' end\n'
    '      || coalesce(p_new ->> ''teams'', ''a team'') || coalesce(''. Reason: '' || (p_new ->> ''reason''), '''')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
