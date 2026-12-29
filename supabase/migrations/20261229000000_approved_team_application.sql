-- Staff can read a team's application and rank proof after approving it (admin_team_applications only has pending teams).

-- One approved team's application. Only a sent one: a draft stays its writer's own, so it reads as 'none'.
-- Players come back with their proof as before, plus `former` ones: people whose proof is on file but who aren't
-- players on the team now.
create function public.admin_approved_application(p_team_id uuid)
returns jsonb
language plpgsql
stable security definer
set search_path = ''
as $$
declare
  a public.team_applications%rowtype;
  v_sent boolean;
  v_players jsonb;
begin
  if not public.is_admin() then
    raise exception 'Staff only' using errcode = '42501';
  end if;
  if not public.can_staff_team(p_team_id) then
    raise exception 'You''re on this team, so its application is hidden from you.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.teams t where t.id = p_team_id and t.status = 'approved') then
    raise exception 'This team isn''t approved.' using errcode = 'P0001';
  end if;
  select * into a from public.team_applications x where x.team_id = p_team_id;
  v_sent := coalesce(a.status = 'submitted', false);
  v_players := public.application_players(p_team_id);
  return jsonb_build_object(
    'team_id', p_team_id,
    'status', case when v_sent then 'submitted' else 'none' end,
    'recused', false,
    'writer', (select coalesce(p.discord_username, p.activision_id) from public.profiles p where p.id = a.writer_id),
    'writer_role', a.writer_role,
    'started_at', a.started_at,
    'submitted_at', a.submitted_at,
    'answers', case when v_sent then a.answers end,
    'signals', case when v_sent then a.signals end,
    'quiz_score', case when v_sent then public.application_quiz_score(a.quiz) end,
    'players', v_players || coalesce((
      select jsonb_agg(jsonb_build_object(
               'user_id', p.id,
               'name', coalesce(p.activision_id, p.discord_username, 'Player'),
               'avatar_url', p.avatar_url,
               'role', 'former',
               'is_captain', false,
               'rank', p.cod_rank,
               'confirmed_rank', a.confirmed_ranks ->> p.id::text,
               'needs_proof', true,
               'former', true,
               'proof', jsonb_build_object('kind', pr.kind, 'url', pr.url, 'path', pr.path))
             order by p.activision_id)
        from public.team_rank_proofs pr
        join public.profiles p on p.id = pr.user_id
       where pr.team_id = p_team_id
         and not exists (select 1 from jsonb_array_elements(v_players) x where x ->> 'user_id' = pr.user_id::text)), '[]'::jsonb));
end;
$$;
revoke all on function public.admin_approved_application(uuid) from public, anon;
grant execute on function public.admin_approved_application(uuid) to authenticated;
