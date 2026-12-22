-- Preseason pairings stay inside a division (Season 2 on).
--
-- preseason_generate() put every team that said yes into one random circle. With 2+ divisions it now makes one
-- circle per division: 2 matches per team, or 1 when only two of the division's teams said yes.
--   * A team that's the only one in its division to say yes gets no match and is never paired across divisions. The
--     audit line names it, and its Discord invite is redrawn to say so.
--   * A team with no division blocks the pairings until Staff place it (Season → Divisions): we can't know who it may
--     play, and answers close for good once the pairings are made.
-- With one division (or none) nothing changes: one circle of every team that said yes, whatever its division_id.
--
-- Preseason matches also get their division_id when the season has 2+ divisions, so the Matches page's division
-- filter finds them. The 2-hour gap between matches (preseason_conflict) stays league-wide.

create or replace function public.preseason_generate(p_season_id uuid, p_replace boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  s public.seasons;
  v_multi boolean;
  v_yes int;
  v_unplaced text;
  v_group record;
  v_n int;
  v_i int;
  v_count int;
  v_total int := 0;
  v_paired int := 0;
  v_alone uuid[] := '{}';
  v_alone_names text;
  v_id uuid;
  v_old record;
begin
  if not public.is_owner() then
    raise exception 'Admins only: only an Admin can make the preseason schedule' using errcode = '42501';
  end if;
  select * into s from public.seasons where id = p_season_id for update;
  if not found then
    raise exception 'Season not found' using errcode = 'P0002';
  end if;
  if s.preseason_invites_at is null then
    raise exception 'Send the preseason invites first.' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.preseason_pairings where season_id = p_season_id and status <> 'cancelled') then
    if not p_replace then
      raise exception 'A preseason schedule already exists. Use Replace to make a new one.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.preseason_pairings where season_id = p_season_id and status = 'scheduled') then
      raise exception 'Some preseason matches already have a time, so the schedule can''t be replaced. Cancel those first.' using errcode = 'P0001';
    end if;
  end if;

  v_multi := (select count(*) from public.divisions where season_id = p_season_id) >= 2;

  select count(*), string_agg(t.name, ', ' order by t.name) filter (where v_multi and t.division_id is null)
    into v_yes, v_unplaced
    from public.preseason_interest i
    join public.teams t on t.id = i.team_id
   where i.season_id = p_season_id and i.interested and t.status = 'approved';
  if v_yes < 2 then
    raise exception 'At least 2 teams need to say yes first (% so far).', v_yes using errcode = 'P0001';
  end if;
  if v_unplaced is not null then
    raise exception 'Not in a division yet: %. Place them on Season → Divisions first.', v_unplaced using errcode = 'P0001';
  end if;

  -- Replace: remove the old unscheduled pairings; the bot deletes their channels. (All of this rolls back if no
  -- division has 2 teams, below.)
  for v_old in
    select id, discord_channel_id from public.preseason_pairings
     where season_id = p_season_id and status <> 'scheduled'
  loop
    if v_old.discord_channel_id is not null then
      perform public.enqueue_notification('preseason_channel_removed', jsonb_build_object('channel_id', v_old.discord_channel_id));
    end if;
    delete from public.preseason_pairings where id = v_old.id;
  end loop;

  -- A random circle per division (one for everyone without 2+ divisions): each team plays its two neighbors
  -- (2 matches each; just 1 match for 2 teams).
  for v_group in
    select array_agg(t.id order by random()) as teams
      from public.preseason_interest i
      join public.teams t on t.id = i.team_id
      left join public.divisions d on d.id = t.division_id
     where i.season_id = p_season_id and i.interested and t.status = 'approved'
     group by case when v_multi then t.division_id end
     order by min(d.tier)
  loop
    v_n := array_length(v_group.teams, 1);
    if v_n < 2 then
      v_alone := v_alone || v_group.teams;
      continue;
    end if;
    v_count := case when v_n = 2 then 1 else v_n end;
    for v_i in 1 .. v_count loop
      insert into public.preseason_pairings (season_id, home_team_id, away_team_id)
      values (p_season_id, v_group.teams[v_i], v_group.teams[v_i % v_n + 1])
      returning id into v_id;
      perform public.enqueue_notification('preseason_pairing', jsonb_build_object('pairing_id', v_id));
    end loop;
    v_total := v_total + v_count;
    v_paired := v_paired + v_n;
  end loop;

  if v_total = 0 then
    raise exception 'At least 2 teams in the same division need to say yes first.' using errcode = 'P0001';
  end if;

  update public.seasons set preseason_generated_at = now() where id = p_season_id;

  -- Teams with no opponent: redraw their invite (paired teams' invites are redrawn with their channel).
  for v_id in select unnest(v_alone) loop
    perform public.enqueue_notification('preseason_invite', jsonb_build_object('team_id', v_id));
  end loop;
  select string_agg(t.name, ', ' order by t.name) into v_alone_names from public.teams t where t.id = any (v_alone);

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values ((select auth.uid()), 'admin', 'generated', 'seasons', p_season_id::text,
          jsonb_build_object('name', format('Preseason schedule: %s matches for %s teams', v_total, v_paired)
            || coalesce(format(' (no opponent in their division: %s)', v_alone_names), '')));
  return v_total;
end;
$$;

-- The division a preseason match belongs to: both teams' division, only in a season with 2+ divisions. Internal.
create function public.preseason_division(p_season_id uuid, p_home uuid, p_away uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select h.division_id
    from public.teams h
    join public.teams a on a.id = p_away and a.division_id = h.division_id
   where h.id = p_home
     and (select count(*) from public.divisions d where d.season_id = p_season_id) >= 2;
$$;
revoke all on function public.preseason_division(uuid, uuid, uuid) from public, anon, authenticated;

-- Accepting a time creates the match with that division. Only the inserted division_id changes; the rest of the
-- function is kept as live.
do $$
declare
  v_def text := pg_get_functiondef('public.preseason_respond_as(uuid, uuid, boolean)'::regprocedure);
  v_new text;
begin
  v_new := replace(v_def,
    'values (pr.season_id, null, 0, ''preseason''',
    'values (pr.season_id, public.preseason_division(pr.season_id, pr.home_team_id, pr.away_team_id), 0, ''preseason''');
  if v_new = v_def then
    raise exception 'The match insert was not found in preseason_respond_as';
  end if;
  execute v_new;
end;
$$;
