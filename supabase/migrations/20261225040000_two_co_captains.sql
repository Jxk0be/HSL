-- A team may have two co-captains (owner, Dec 24, 2026; rule 3.3).
-- co_captain_id is the first, co_captain_2_id the second. teams_a_co_captains keeps them in order: whenever
-- the first spot empties (they leave, or become captain) the second moves up, so every function that clears or
-- promotes co_captain_id keeps working, and the first co-captain takes over when Staff remove a captain.
alter table public.teams add column co_captain_2_id uuid references public.profiles (id) on delete set null;
create index teams_co_captain_2_idx on public.teams (co_captain_2_id);

create function public.teams_co_captains_order()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.co_captain_2_id in (new.captain_id, new.co_captain_id) then
    new.co_captain_2_id := null;
  end if;
  if new.co_captain_id is null and new.co_captain_2_id is not null then
    -- A removed or cleared-out team keeps nobody.
    if new.status <> 'removed' and new.captain_id is not null then
      new.co_captain_id := new.co_captain_2_id;
    end if;
    new.co_captain_2_id := null;
  end if;
  return new;
end;
$$;
revoke all on function public.teams_co_captains_order() from public, anon, authenticated;
-- Named to run before the other guards, so they check the final values.
create trigger teams_a_co_captains before insert or update on public.teams
  for each row execute function public.teams_co_captains_order();

alter table public.teams add constraint teams_co_captain_2_check
  check (co_captain_2_id is null or (co_captain_id is not null and co_captain_2_id <> co_captain_id and co_captain_2_id is distinct from captain_id));

-- Whoever leaves the roster stops being a co-captain (team_members_guard only knows the first one).
create function public.team_members_co_captain_left()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_internal text := coalesce(current_setting('hal.internal', true), '');
begin
  perform set_config('hal.internal', 'on', true);
  update public.teams
     set co_captain_id = nullif(co_captain_id, new.user_id),
         co_captain_2_id = nullif(co_captain_2_id, new.user_id)
   where id = new.team_id and new.user_id in (co_captain_id, co_captain_2_id);
  perform set_config('hal.internal', v_internal, true);
  return null;
end;
$$;
revoke all on function public.team_members_co_captain_left() from public, anon, authenticated;
create trigger team_members_co_captain_left after update of left_at on public.team_members
  for each row when (old.left_at is null and new.left_at is not null and not new.is_emergency)
  execute function public.team_members_co_captain_left();

-- Every function that reads the co-captain now reads both. Each replacement must apply.
do $patch$
declare
  r record;
  v text;
  v_new text;
begin
  for r in
    select * from (values
      ('captain_team_for', 'in (t.captain_id, t.co_captain_id)', 'in (t.captain_id, t.co_captain_id, t.co_captain_2_id)'),
      ('check_in_as', 'in (t.captain_id, t.co_captain_id)', 'in (t.captain_id, t.co_captain_id, t.co_captain_2_id)'),
      ('dispute_thread_people', 'in (t.captain_id, t.co_captain_id)', 'in (t.captain_id, t.co_captain_id, t.co_captain_2_id)'),
      ('is_captain_of', 'in (t.captain_id, t.co_captain_id)', 'in (t.captain_id, t.co_captain_id, t.co_captain_2_id)'),
      ('is_captain_of_for', 'in (t.captain_id, t.co_captain_id)', 'in (t.captain_id, t.co_captain_id, t.co_captain_2_id)'),
      ('my_returning_team', 'in (r.captain_id, r.co_captain_id)', 'in (r.captain_id, r.co_captain_id, r.co_captain_2_id)'),
      ('my_returning_team', 'coalesce(p.id = t.co_captain_id, false)', 'coalesce(p.id in (t.co_captain_id, t.co_captain_2_id), false)'),
      ('my_returning_team', '(p.id = t.co_captain_id) desc nulls last', '(p.id in (t.co_captain_id, t.co_captain_2_id)) desc nulls last'),
      ('bring_back_team', 'or v_uid is not distinct from t.co_captain_id)', 'or v_uid is not distinct from t.co_captain_id or v_uid is not distinct from t.co_captain_2_id)'),
      ('notice_team_captains', 'array[t.captain_id, t.co_captain_id]', 'array[t.captain_id, t.co_captain_id, t.co_captain_2_id]'),
      ('player_directory', 'coalesce(t.co_captain_id = p.id, false)', 'coalesce(p.id in (t.co_captain_id, t.co_captain_2_id), false)'),
      ('admin_player_career', 't.co_captain_id = v_user as is_co_captain', 'v_user in (t.co_captain_id, t.co_captain_2_id) as is_co_captain'),
      ('integrity_player_json', '''co_captain'', t.co_captain_id = p.id', '''co_captain'', coalesce(p.id in (t.co_captain_id, t.co_captain_2_id), false)'),
      ('staff_only_guard', 'array[new.captain_id, new.co_captain_id]', 'array[new.captain_id, new.co_captain_id, new.co_captain_2_id]'),
      ('discord_sync_teams_trigger', 'and new.co_captain_id is not distinct from old.co_captain_id',
        'and new.co_captain_id is not distinct from old.co_captain_id
     and new.co_captain_2_id is not distinct from old.co_captain_2_id'),
      ('discord_sync_teams_trigger', '''user_id'', old.co_captain_id));
  end if;',
        '''user_id'', old.co_captain_id));
  end if;
  if tg_op = ''UPDATE'' and old.co_captain_2_id is not null and new.co_captain_2_id is distinct from old.co_captain_2_id then
    perform public.discord_sync_enqueue(''user_sync'', jsonb_build_object(''user_id'', old.co_captain_2_id));
  end if;'),
      ('teams_co_captain_guard', 'if new.co_captain_id is distinct from old.co_captain_id and',
        'if (new.co_captain_id, new.co_captain_2_id) is distinct from (old.co_captain_id, old.co_captain_2_id) and'),
      ('teams_co_captain_guard', 'choose the co-captain''', 'choose the co-captains'''),
      ('teams_guard', '  if public.can_staff_team(old.id) then',
        '  if new.co_captain_2_id is not null and new.co_captain_2_id is distinct from old.co_captain_2_id
     and not exists (
       select 1 from public.team_members tm
        where tm.team_id = new.id and tm.user_id = new.co_captain_2_id
          and tm.left_at is null and not tm.is_emergency
     ) then
    raise exception ''The co-captain must be on the roster'' using errcode = ''P0001'';
  end if;

  if public.can_staff_team(old.id) then'),
      ('teams_guard', '    new.forfeit_count := 0;', '    new.forfeit_count := 0;
    new.co_captain_2_id := null;')
    ) as x(fn, old_text, new_text)
  loop
    select replace(pg_get_functiondef(p.oid), E'\r\n', E'\n') into strict v
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = r.fn;
    v_new := replace(v, replace(r.old_text, E'\r\n', E'\n'), replace(r.new_text, E'\r\n', E'\n'));
    if v_new = v then
      raise exception 'two_co_captains: nothing to replace in % (%)', r.fn, r.old_text;
    end if;
    execute v_new;
  end loop;
end
$patch$;

drop trigger teams_staff_only on public.teams;
create trigger teams_staff_only before insert or update of captain_id, co_captain_id, co_captain_2_id on public.teams
  for each row execute function public.staff_only_guard();

alter policy "captains and staff update teams" on public.teams
  using ((select auth.uid()) in (captain_id, co_captain_id, co_captain_2_id) or (select public.can_staff_team(id)))
  with check ((select auth.uid()) in (captain_id, co_captain_id, co_captain_2_id) or (select public.can_staff_team(id)));

-- Make someone a co-captain, or take it back. Runs as the caller: the policies and guards on teams decide
-- who may (the captain, or Staff not on the team).
create function public.set_co_captain(p_team_id uuid, p_user_id uuid, p_on boolean)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  t public.teams;
begin
  select * into t from public.teams where id = p_team_id for update;
  if not found then
    raise exception 'Only the captain can choose the co-captains' using errcode = '42501';
  end if;
  if not p_on then
    update public.teams
       set co_captain_id = nullif(co_captain_id, p_user_id), co_captain_2_id = nullif(co_captain_2_id, p_user_id)
     where id = p_team_id;
  elsif p_user_id is not distinct from t.captain_id then
    raise exception 'The captain can''t be a co-captain too' using errcode = 'P0001';
  elsif p_user_id is not distinct from t.co_captain_id or p_user_id is not distinct from t.co_captain_2_id then
    return;
  elsif t.co_captain_id is null then
    update public.teams set co_captain_id = p_user_id where id = p_team_id;
  elsif t.co_captain_2_id is null then
    update public.teams set co_captain_2_id = p_user_id where id = p_team_id;
  else
    raise exception 'A team can have two co-captains. Remove one first.' using errcode = 'P0001';
  end if;
end;
$$;
revoke all on function public.set_co_captain(uuid, uuid, boolean) from public, anon;
grant execute on function public.set_co_captain(uuid, uuid, boolean) to authenticated, service_role;
