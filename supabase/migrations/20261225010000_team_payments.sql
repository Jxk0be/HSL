-- Entry fee (owner, Dec 23, 2026): Staff mark a team as paid, and can't approve it before that.
--  * The date is stamped when it's marked; the comment (who paid, how) is optional and only for Staff.
--  * The app only records it: it never takes money.
--  * The public audit log says a team was marked paid, never the comment.

create table public.team_payments (
  team_id uuid primary key references public.teams (id) on delete cascade,
  paid_at timestamptz not null default now(),
  note text check (note is null or char_length(note) <= 500),
  -- No foreign key on purpose: the record outlives the staff member's account.
  marked_by uuid
);
comment on table public.team_payments is 'Teams whose entry fee is paid (no row = not paid). Private to Staff; written only by admin_set_team_paid.';

-- Private: read and written only through the functions below.
alter table public.team_payments enable row level security;
revoke all on public.team_payments from anon, authenticated;

-- Every paid team of a season. Staff on the team don't see its comment.
create function public.admin_team_payments(p_season_id uuid)
returns table (team_id uuid, paid_at timestamptz, note text, marked_by text)
language plpgsql
stable security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  return query
    select p.team_id, p.paid_at, case when public.can_staff_team(p.team_id) then p.note end,
           coalesce(pr.discord_username, pr.activision_id)
      from public.team_payments p
      join public.teams t on t.id = p.team_id
      left join public.profiles pr on pr.id = p.marked_by
     where t.season_id = p_season_id;
end;
$$;
revoke all on function public.admin_team_payments(uuid) from public, anon;
grant execute on function public.admin_team_payments(uuid) to authenticated;

-- Marks a team paid (stamped now), changes the comment of one that already is (the date stays), or takes it back.
create function public.admin_set_team_paid(p_team_id uuid, p_paid boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  t public.teams;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_old public.team_payments;
  v_action text;
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  select * into t from public.teams where id = p_team_id for update;
  if t.id is null then
    raise exception 'Team not found' using errcode = 'P0002';
  end if;
  if not public.can_staff_team(t.id) then
    raise exception 'Recused: you are on this team' using errcode = '42501';
  end if;
  if char_length(v_note) > 500 then
    raise exception 'Keep the comment under 500 characters.' using errcode = 'P0001';
  end if;

  select * into v_old from public.team_payments where team_id = t.id;
  if p_paid and v_old.team_id is null then
    insert into public.team_payments (team_id, note, marked_by) values (t.id, v_note, (select auth.uid()));
    v_action := 'team_paid';
  elsif p_paid and v_old.note is distinct from v_note then
    update public.team_payments set note = v_note where team_id = t.id;
    v_action := 'team_payment_note';
  elsif not coalesce(p_paid, false) and v_old.team_id is not null then
    delete from public.team_payments where team_id = t.id;
    v_action := 'team_unpaid';
  else
    return;
  end if;

  insert into public.audit_log (actor_id, actor_role, action, table_name, row_id, new_data)
  values ((select auth.uid()), case when public.is_owner() then 'owner' else 'admin' end, v_action, 'teams', t.id::text,
          jsonb_build_object('team', t.name, 'tag', t.tag));
end;
$$;
revoke all on function public.admin_set_team_paid(uuid, boolean, text) from public, anon;
grant execute on function public.admin_set_team_paid(uuid, boolean, text) to authenticated;

-- The approval gate: 4 players, the application (Admins can skip that one), then the entry fee (nobody can skip it).
-- Teams of an ended season can still be restored without one.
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
    if not exists (select 1 from public.team_payments p where p.team_id = new.id)
       and exists (select 1 from public.seasons s where s.id = new.season_id and s.status <> 'complete') then
      raise exception 'This team isn''t marked as paid yet (rule 1.5)' using errcode = 'P0001';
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
    E'    when p_action in (''team_paid'', ''team_unpaid'', ''team_payment_note'') then\n'
    '      public.role_label(coalesce(p_actor_role, ''admin'')) || '' '' || coalesce(p_actor_name, ''unknown'')\n'
    '      || case p_action when ''team_payment_note'' then '' changed the payment comment of '' else '' marked '' end\n'
    '      || coalesce(p_new ->> ''team'', ''a team'') || '' ['' || coalesce(p_new ->> ''tag'', ''?'') || '']''\n'
    '      || case p_action when ''team_paid'' then '' as paid'' when ''team_unpaid'' then '' as not paid'' else '''' end\n'
    '    when p_action = ''csv_import'' then');
  if v_new = v then raise exception 'audit_summary: patch point not found'; end if;
  execute v_new;
end;
$patch$;
