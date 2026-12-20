-- Claims of imported (Season 1) players once their season has ended: linking the account moves only
-- the stats. While the season runs nothing changes (roster spot and stats, as before).
-- my_imported_claims() also says whether that season is over, so onboarding stops asking.

CREATE OR REPLACE FUNCTION public.import_claim_player(p_imported_id uuid, p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  ip public.imported_players;
  v_team public.teams;
  v_prev_internal text := coalesce(current_setting('hal.internal', true), '');
  v_prev_audit text := coalesce(current_setting('hal.no_audit', true), '');
  v_result text := 'claimed';
begin
  select * into ip from public.imported_players where id = p_imported_id for update;
  if not found then
    raise exception 'Imported player not found' using errcode = 'P0001';
  end if;
  if ip.user_id is not null then
    return 'already_claimed';
  end if;
  if public.imported_map_clash(p_imported_id, p_user_id) then
    raise exception 'That account already has stats on a map % played, so they can''t be the same person', ip.name using errcode = 'P0001';
  end if;

  perform set_config('hal.internal', 'on', true);
  perform set_config('hal.no_audit', 'on', true);
  update public.imported_players set user_id = p_user_id, claimed_at = now() where id = ip.id;

  select * into v_team from public.teams where id = ip.team_id;
  if found and exists (select 1 from public.seasons s where s.id = v_team.season_id and s.status = 'complete') then
    null; -- The season is over: only the stats move, nobody joins an old roster.
  elsif v_team.id is not null and v_team.status = 'approved' then
    begin
      if not exists (select 1 from public.team_members tm
                      where tm.team_id = v_team.id and tm.user_id = p_user_id and tm.left_at is null) then
        perform set_config('hal.import_claim', 'on', true);
        begin
          insert into public.team_members (team_id, season_id, user_id, role, joined_at)
          values (v_team.id, v_team.season_id, p_user_id, ip.role, ip.imported_at);
        exception when raise_exception then
          -- The captain filled the starter spots meanwhile: join as a sub instead.
          if ip.role <> 'starter' or sqlerrm not like 'Starter spots are full%' then raise; end if;
          insert into public.team_members (team_id, season_id, user_id, role, joined_at)
          values (v_team.id, v_team.season_id, p_user_id, 'sub', ip.imported_at);
        end;
        perform set_config('hal.import_claim', '', true);
      end if;
      if ip.is_captain and v_team.captain_id is null then
        update public.teams set captain_id = p_user_id,
               co_captain_id = case when co_captain_id = p_user_id then null else co_captain_id end
         where id = v_team.id;
      end if;
    exception when others then
      perform set_config('hal.import_claim', '', true);
      update public.imported_players
         set note = left(concat_ws(' · ', note, 'Not added to ' || v_team.name || ': ' || sqlerrm), 500)
       where id = ip.id;
      v_result := 'claimed_no_roster';
    end;
  elsif ip.team_id is not null then
    v_result := 'claimed_no_roster';
  end if;

  perform set_config('hal.no_audit', v_prev_audit, true);
  perform set_config('hal.internal', v_prev_internal, true);
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.my_imported_claims()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  return jsonb_build_object(
    -- Every season with imported teams has ended: new players aren't asked about it any more.
    'season_over', not exists (
      select 1 from public.teams t join public.seasons s on s.id = t.season_id
       where t.imported_at is not null and s.status <> 'complete'),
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
$function$;
