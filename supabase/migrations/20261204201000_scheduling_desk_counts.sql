-- Step 10 fix: teams.forfeit_count is a smallint; scheduling_desk returns integers.
create or replace function public.scheduling_desk(p_season_id uuid, p_week integer default null)
returns table (
  match_id uuid, division_id uuid, division_name text, stage public.match_stage, playoff_round integer, week integer,
  status public.match_status, time_tbd boolean, scheduled_at timestamptz, default_at timestamptz, play_by timestamptz,
  double_forfeit boolean, forfeit_team_id uuid, winner_team_id uuid, home_series integer, away_series integer,
  home_team_id uuid, home_name text, home_tag text, home_logo_url text, home_forfeits integer,
  away_team_id uuid, away_name text, away_tag text, away_logo_url text, away_forfeits integer,
  home_tried boolean, away_tried boolean, proposal_count integer, pending_proposal jsonb,
  predicted_outcome text, reschedule jsonb, discord_match_channel_id text, recused boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Only Admin and Staff can open the scheduling desk' using errcode = '42501';
  end if;
  return query
  select m.id, m.division_id, d.name, m.stage, m.playoff_round::int, m.week::int,
         m.status, m.time_tbd, m.scheduled_at, m.default_at, m.play_by,
         m.double_forfeit, m.forfeit_team_id, m.winner_team_id, m.home_series::int, m.away_series::int,
         ht.id, ht.name, ht.tag, ht.logo_url, ht.forfeit_count::int,
         at.id, at.name, at.tag, at.logo_url, at.forfeit_count::int,
         coalesce(tf.home_tried, false), coalesce(tf.away_tried, false),
         (select count(*)::int from public.match_time_proposals p where p.match_id = m.id),
         (select jsonb_build_object('id', p.id, 'team_id', p.team_id, 'proposed_at', p.proposed_at, 'created_at', p.created_at,
                                    'by', coalesce(pr.discord_username, pr.activision_id))
            from public.match_time_proposals p
            left join public.profiles pr on pr.id = p.proposed_by
           where p.match_id = m.id and p.status = 'pending'
           order by p.created_at desc limit 1),
         case when m.time_tbd and m.play_by is not null and m.status = 'scheduled'
              then public.deadline_outcome(m.stage, coalesce(tf.home_tried, false), coalesce(tf.away_tried, false)) end,
         (select jsonb_build_object('id', r.id, 'team_id', r.requested_by_team_id, 'proposed_at', r.proposed_at,
                                    'status', r.status, 'created_at', r.created_at, 'responded_at', r.responded_at)
            from public.reschedule_requests r
           where r.match_id = m.id
           order by r.status = 'pending' desc, r.created_at desc limit 1),
         m.discord_match_channel_id,
         public.is_party_to_match(m.id)
    from public.matches m
    join public.teams ht on ht.id = m.home_team_id
    join public.teams at on at.id = m.away_team_id
    left join public.divisions d on d.id = m.division_id
    left join lateral public.match_tried_flags(m.id) tf on true
   where m.season_id = p_season_id
     and m.stage in ('regular', 'playoff')
     and (p_week is null or m.week = p_week)
   order by m.week, coalesce(m.play_by, m.scheduled_at), m.scheduled_at, ht.name;
end;
$$;
revoke all on function public.scheduling_desk(uuid, integer) from public, anon;
grant execute on function public.scheduling_desk(uuid, integer) to authenticated;
