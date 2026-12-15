-- Staff place a player in a division by hand (Season 2 plan, docs/season2-divisions-plan.md, default 4).
--
-- * season_division_placements (season, user, division, reason, placed_by, placed_at): one per player per season.
--   Read: the player themself or is_admin(). No direct writes; only admin_place_player() writes, with its own audit row.
-- * A placement wins over the rank: player_division() returns it (free agent tag, board filter, bot post), and a player
--   placed in a division may create, join or be invited to a team there even above its top rank
--   (division_rank_problem() and teams_placement() skip them).
-- * admin_place_player(user, division | null, reason): is_admin(); the running or signing-up season with 2+ divisions;
--   null removes the placement. Recusal as Player Integrity (integrity_recused: yourself or a teammate; Admins exempt).
--   Nothing changes for Season 1 (one division): the function refuses and no placement can exist.

create table public.season_division_placements (
  season_id uuid not null references public.seasons (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  division_id uuid not null references public.divisions (id) on delete cascade,
  reason text not null check (char_length(btrim(reason)) between 1 and 300),
  placed_by uuid references auth.users (id) on delete set null,
  placed_at timestamptz not null default now(),
  primary key (season_id, user_id)
);
create index season_division_placements_user_idx on public.season_division_placements (user_id);
create index season_division_placements_division_idx on public.season_division_placements (division_id);
create index season_division_placements_placed_by_idx on public.season_division_placements (placed_by);

alter table public.season_division_placements enable row level security;
revoke all on public.season_division_placements from anon, authenticated;
grant select on public.season_division_placements to authenticated;
create policy "season_division_placements: own and admins read" on public.season_division_placements
  for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));

-- The placement that applies to a team's division (or a season's), for the rank checks below.
create function public.placed_in(p_user uuid, p_division uuid)
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.season_division_placements
     where user_id = p_user and division_id = p_division
  );
$$;
revoke all on function public.placed_in(uuid, uuid) from public, anon, authenticated;

-- player_division: a placement first, then the rank (as before).
create or replace function public.player_division(p_user uuid)
returns uuid
language sql
stable security definer
set search_path = ''
as $$
  with s as (
    select s.id
      from public.seasons s
     where s.status in ('signups', 'regular', 'playoffs')
       and (select count(*) from public.divisions d where d.season_id = s.id) >= 2
  )
  select coalesce(
           (select pl.division_id from public.season_division_placements pl where pl.season_id = s.id and pl.user_id = p_user),
           public.division_for_rank(
             s.id,
             coalesce((select r.rank from public.season_player_ranks r where r.season_id = s.id and r.user_id = p_user),
                      (select p.cod_rank from public.profiles p where p.id = p_user))))
    from s;
$$;

-- Joining and invites: a player Staff placed in the team's division fits it.
create or replace function public.division_rank_problem(p_team uuid, p_user uuid)
returns text
language sql
stable security definer
set search_path = ''
as $$
  select format('%s is %s, above %s (up to %s). Staff can place a player above a division by hand.',
                coalesce(p.activision_id, 'This player'),
                initcap(replace(p.cod_rank::text, '_', ' ')),
                d.name,
                initcap(replace(d.max_rank::text, '_', ' ')))
    from public.teams t
    join public.divisions d on d.id = t.division_id
    join public.profiles p on p.id = p_user
   where t.id = p_team
     and d.max_rank is not null
     and p.cod_rank is not null
     and p.cod_rank > d.max_rank
     and p.cod_rank not in ('top250')
     and not public.placed_in(p_user, d.id);
$$;

-- Team creation: a captain Staff placed in the division may create a team there.
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.teams_placement()'::regprocedure);
  v_new := replace(v,
    E'if v_rank is not null and v_rank <> ''top250'' and v_rank > v_div.max_rank then',
    E'if v_rank is not null and v_rank <> ''top250'' and v_rank > v_div.max_rank\n         and not public.placed_in(new.captain_id, v_div.id) then');
  if v_new = v then raise exception 'teams_placement: patch point not found'; end if;
  execute v_new;
end;
$patch$;

create function public.admin_place_player(p_user uuid, p_division uuid, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_season uuid;
  v_old public.season_division_placements;
  v_div public.divisions;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if not public.is_admin() then
    raise exception 'Only League Staff can place players in a division.' using errcode = '42501';
  end if;
  if public.integrity_recused(p_user) then
    raise exception 'Recused: you can''t place yourself or a teammate.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    raise exception 'Player not found.' using errcode = 'P0001';
  end if;

  select s.id into v_season
    from public.seasons s
   where s.status in ('signups', 'regular', 'playoffs')
     and (select count(*) from public.divisions d where d.season_id = s.id) >= 2
   order by s.created_at desc
   limit 1;
  if v_season is null then
    raise exception 'Players can only be placed while a season has two or more divisions.' using errcode = 'P0001';
  end if;

  select * into v_old from public.season_division_placements where season_id = v_season and user_id = p_user;

  if p_division is null then
    if v_old.user_id is null then
      return;
    end if;
    delete from public.season_division_placements where season_id = v_season and user_id = p_user;
    insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
    values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
            'division_unplaced', 'season_division_placements', p_user::text,
            jsonb_build_object('user_id', p_user,
                               'division', (select name from public.divisions where id = v_old.division_id)),
            null);
    return;
  end if;

  select * into v_div from public.divisions where id = p_division and season_id = v_season;
  if v_div.id is null then
    raise exception 'That division isn''t part of this season.' using errcode = 'P0001';
  end if;
  if v_reason is null then
    raise exception 'Give a reason (it shows in the public audit log).' using errcode = 'P0001';
  end if;
  if char_length(v_reason) > 300 then
    raise exception 'Keep the reason under 300 characters.' using errcode = 'P0001';
  end if;

  insert into public.season_division_placements (season_id, user_id, division_id, reason, placed_by)
  values (v_season, p_user, v_div.id, v_reason, auth.uid())
  on conflict (season_id, user_id)
  do update set division_id = excluded.division_id, reason = excluded.reason,
                placed_by = excluded.placed_by, placed_at = now();

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, old_data, new_data)
  values (auth.uid(), case when public.is_owner() then 'owner' else 'admin' end,
          'division_placed', 'season_division_placements', p_user::text,
          case when v_old.user_id is null then null
               else jsonb_build_object('division', (select name from public.divisions where id = v_old.division_id)) end,
          jsonb_build_object('user_id', p_user, 'division', v_div.name, 'reason', v_reason));
end;
$$;
revoke all on function public.admin_place_player(uuid, uuid, text) from public, anon;
grant execute on function public.admin_place_player(uuid, uuid, text) to authenticated;

-- Staff list for the Divisions tab: who is placed where this season.
create function public.admin_division_placements()
returns table(user_id uuid, name text, activision_id text, rank public.cod_rank, division_id uuid,
              division_name text, reason text, placed_by_name text, placed_at timestamptz, team_tag text)
language sql
stable security definer
set search_path = ''
as $$
  select pl.user_id,
         coalesce(p.discord_username, p.activision_id, 'Player'),
         p.activision_id, p.cod_rank, pl.division_id, d.name, pl.reason,
         coalesce(pb.discord_username, pb.activision_id), pl.placed_at,
         (select t.tag from public.team_members m join public.teams t on t.id = m.team_id
           where m.user_id = pl.user_id and m.season_id = pl.season_id and m.left_at is null and not m.is_emergency
           limit 1)
    from public.season_division_placements pl
    join public.seasons s on s.id = pl.season_id and s.status in ('signups', 'regular', 'playoffs')
    join public.profiles p on p.id = pl.user_id
    join public.divisions d on d.id = pl.division_id
    left join public.profiles pb on pb.id = pl.placed_by
   where public.is_admin()
   order by d.tier, coalesce(p.discord_username, p.activision_id);
$$;
revoke all on function public.admin_division_placements() from public, anon;
grant execute on function public.admin_division_placements() to authenticated;

-- Readable audit lines.
do $patch$
declare
  v text;
  v_new text;
begin
  v := pg_get_functiondef('public.audit_summary(text, text, text, text, text, jsonb, jsonb)'::regprocedure);
  v_new := replace(v, E'    when p_action = ''csv_import'' then',
    E'    when p_action in (''division_placed'', ''division_unplaced'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''staff'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''division_placed'' then '' placed '' else '' took back the division placement of '' end\n'
    '      || coalesce((select p.activision_id from public.profiles p where p.id::text = coalesce(p_new ->> ''user_id'', p_old ->> ''user_id'')), ''a player'')\n'
    '      || case p_action when ''division_placed'' then '' in '' || coalesce(p_new ->> ''division'', ''a division'')\n'
    '                       else coalesce('' ('' || (p_old ->> ''division'') || '')'', '''') end\n'
    '      || coalesce(''. Reason: '' || (p_new ->> ''reason''), '''')\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
