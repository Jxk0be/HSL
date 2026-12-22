-- Discord champion roles: titles and who holds them (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
do $test$
declare
  u uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  v_season uuid;
  v_top uuid;
  v_low uuid;
  v_a uuid;
  v_b uuid;
  v_checks int := 0;
begin
  perform set_config('hal.internal', 'on', true);
  for i in 1..4 loop
    insert into auth.users (id, aud, role, email, raw_user_meta_data, created_at, updated_at)
    values (u[i], 'authenticated', 'authenticated', u[i] || '@test.hal', jsonb_build_object('provider_id', 'c-' || u[i], 'full_name', 'cr'), now(), now());
    update public.profiles set activision_id = 'cr' || left(u[i]::text, 8) || '#1234567', platform = 'xbox', cod_rank = 'gold' where id = u[i];
  end loop;
  insert into public.seasons (name, status) values ('CR ' || u[1], 'draft') returning id into v_season;
  insert into public.divisions (season_id, name, tier) values (v_season, 'Top', 1) returning id into v_top;
  insert into public.divisions (season_id, name, tier) values (v_season, 'Low', 2) returning id into v_low;
  -- Only the rows matter here, not how a team is formed.
  set local session_replication_role = replica;
  insert into public.teams (season_id, name, tag, captain_id, division_id, status) values (v_season, 'CR A', 'CRA', u[1], v_top, 'approved') returning id into v_a;
  insert into public.teams (season_id, name, tag, captain_id, division_id, status) values (v_season, 'CR B', 'CRB', u[4], v_low, 'approved') returning id into v_b;
  insert into public.team_members (team_id, season_id, user_id, role, left_at, is_emergency, emergency_match_id) values
    (v_a, v_season, u[1], 'starter', null, false, null),
    (v_a, v_season, u[2], 'sub', now(), false, null),
    (v_a, v_season, u[3], 'sub', null, true, gen_random_uuid()),
    (v_b, v_season, u[4], 'starter', null, false, null);

  -- Not ended: no title yet, even with a champion stored.
  update public.seasons set champion_team_id = v_a where id = v_season;
  if exists (select 1 from public.champion_titles() t where t.season_id = v_season) then
    raise exception 'FAIL: a season that has not ended has no titles';
  end if;
  v_checks := v_checks + 1;

  -- One champion: no division in the role's name.
  update public.seasons set status = 'complete', ended_at = now() where id = v_season;
  if (select array_agg(t.division_name) from public.champion_titles() t where t.season_id = v_season) is distinct from array[null::text] then
    raise exception 'FAIL: one champion should be one title without a division';
  end if;
  v_checks := v_checks + 1;

  -- A champion per division: both named, the top division last.
  update public.divisions set champion_team_id = case when id = v_top then v_a else v_b end where season_id = v_season;
  if (select array_agg(t.division_name order by t.ordinality) from public.champion_titles() with ordinality t where t.season_id = v_season)
     is distinct from array['Low', 'Top'] then
    raise exception 'FAIL: two champions should be named by division, top one last';
  end if;
  v_checks := v_checks + 1;

  -- Nobody holds a role that wasn't made yet.
  if exists (select 1 from public.champion_role_holders() h where h.user_id = any (u)) then
    raise exception 'FAIL: no role, no holders';
  end if;
  v_checks := v_checks + 1;

  -- The final roster only: not someone who left, not an emergency sub, not the other division's team.
  insert into public.champion_roles (season_id, team_id, discord_role_id) values (v_season, v_a, 'role-a'), (v_season, v_b, 'role-b');
  if (select array_agg(h.user_id) from public.champion_role_holders() h where h.discord_role_id = 'role-a') is distinct from array[u[1]] then
    raise exception 'FAIL: only the final roster holds the role';
  end if;
  if (select array_agg(h.discord_role_id) from public.champion_role_holders(u[4]) h) is distinct from array['role-b']
     or exists (select 1 from public.champion_role_holders(u[2])) then
    raise exception 'FAIL: one player''s roles are wrong';
  end if;
  v_checks := v_checks + 2;

  -- Bot only.
  if has_table_privilege('anon', 'public.champion_roles', 'select') or has_table_privilege('authenticated', 'public.champion_roles', 'select')
     or has_function_privilege('anon', 'public.champion_titles()', 'execute')
     or has_function_privilege('authenticated', 'public.champion_role_holders(uuid)', 'execute') then
    raise exception 'FAIL: champion roles are for the bot only';
  end if;
  v_checks := v_checks + 1;

  -- A link to both teams and seasons would break every teams → seasons embed on the site and in the bot.
  if exists (select 1 from pg_catalog.pg_constraint c where c.contype = 'f' and c.conrelid = 'public.champion_roles'::regclass
                and c.confrelid = 'public.teams'::regclass) then
    raise exception 'FAIL: champion_roles must not have a foreign key to teams';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
