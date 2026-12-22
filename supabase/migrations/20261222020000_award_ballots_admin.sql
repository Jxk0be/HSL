-- Season awards: Admins see how the vote is going and who picked whom, also while voting is open (owner decision,
-- Dec 22, 2026; like the pick'em's "Everyone's picks"). Everyone else still sees nothing before it closes, and never a ballot.
--
-- Voters were first told nobody could see their votes. So a ballot is only shown by name when it was sent from a page that
-- says Admins can see it (p_admins_can_see); an older one just counts in the totals.
alter table public.season_award_ballots add column admins_can_see boolean not null default false;

-- As before, plus p_admins_can_see. Dropped first: a second version with a default would make two-argument calls ambiguous.
drop function public.save_award_ballot(uuid, uuid[]);
create function public.save_award_ballot(p_season_id uuid, p_nominee_ids uuid[], p_admins_can_see boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_ids uuid[] := array(select distinct x from unnest(p_nominee_ids) x where x is not null);
  v_teams uuid[];
  v_div uuid;
  v_problem text;
  r record;
begin
  -- Shared with other voters, against Staff changing the nominees under us.
  perform 1 from public.season_awards a where a.season_id = p_season_id for share;
  v_problem := public.award_vote_problem(v_uid, p_season_id);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = 'P0001';
  end if;
  if cardinality(v_ids) = 0 then
    raise exception 'Pick at least one person first.' using errcode = 'P0001';
  end if;
  if (select count(*) from public.season_award_nominees n
       where n.id = any (v_ids) and n.season_id = p_season_id and n.removed_at is null) <> cardinality(v_ids) then
    raise exception 'The nominees changed. Reload the page and check your picks.' using errcode = 'P0001';
  end if;
  v_teams := public.award_teams(v_uid, p_season_id);
  v_div := (select t.division_id from public.teams t where t.id = v_teams[1]);
  for r in select n.name, public.award_block(n, v_uid, v_teams, v_div) as block
             from public.season_award_nominees n where n.id = any (v_ids) loop
    if r.block = 'self' then
      raise exception 'You can''t vote for yourself.' using errcode = 'P0001';
    elsif r.block = 'teammate' then
      raise exception 'You can''t vote for a teammate (%).', r.name using errcode = 'P0001';
    elsif r.block = 'division' then
      raise exception 'You can only vote in your own division (% is in another one).', r.name using errcode = 'P0001';
    end if;
  end loop;
  for r in select n.category, count(*) as picks from public.season_award_nominees n where n.id = any (v_ids) group by n.category loop
    if r.picks > public.award_spots(r.category) then
      raise exception 'Too many picks for %: the most is %.', public.award_label(r.category), public.award_spots(r.category) using errcode = 'P0001';
    end if;
  end loop;
  -- First, so two saves of the same ballot queue up here.
  insert into public.season_award_ballots (season_id, voter_id, admins_can_see) values (p_season_id, v_uid, coalesce(p_admins_can_see, false))
  on conflict (season_id, voter_id) do update set saved_at = now(), admins_can_see = excluded.admins_can_see;
  delete from public.season_award_votes v using public.season_award_nominees n
   where n.id = v.nominee_id and n.season_id = p_season_id and v.voter_id = v_uid;
  insert into public.season_award_votes (nominee_id, voter_id) select x, v_uid from unnest(v_ids) x;
end;
$$;
revoke execute on function public.save_award_ballot(uuid, uuid[], boolean) from public, anon;
grant execute on function public.save_award_ballot(uuid, uuid[], boolean) to authenticated;

-- votes = per nominee; voted = how many people picked anyone in each award (keyed "category:division"), for the
-- percentages; voters = everyone with a ballot, votes null when it was sent before Admins could see it.
create function public.admin_award_ballots(p_season_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not coalesce(public.is_owner(), false) then
    raise exception 'Only Admins can see the ballots.' using errcode = '42501';
  end if;
  return (
    with v as (
      select v.voter_id, v.nominee_id, n.category || ':' || coalesce(n.division_id::text, '') as award
        from public.season_award_votes v
        join public.season_award_nominees n on n.id = v.nominee_id
       where n.season_id = p_season_id and n.removed_at is null
    )
    select jsonb_build_object(
      'votes', coalesce((select jsonb_object_agg(x.nominee_id, x.n) from (select v.nominee_id, count(*) as n from v group by 1) x), '{}'),
      'voted', coalesce((select jsonb_object_agg(x.award, x.n) from (select v.award, count(distinct v.voter_id) as n from v group by 1) x), '{}'),
      'voters', coalesce((
        select jsonb_agg(jsonb_build_object(
                 'user_id', b.voter_id, 'name', coalesce(p.activision_id, p.discord_username, 'Player'), 'avatar_url', p.avatar_url,
                 'team_tag', (select t.tag from public.teams t where t.id = (public.award_teams(b.voter_id, p_season_id))[1]),
                 'saved_at', b.saved_at,
                 'votes', case when b.admins_can_see
                               then coalesce((select jsonb_agg(v.nominee_id) from v where v.voter_id = b.voter_id), '[]') end)
               order by b.saved_at desc)
          from public.season_award_ballots b
          left join public.profiles p on p.id = b.voter_id
         where b.season_id = p_season_id), '[]')));
end;
$$;
revoke execute on function public.admin_award_ballots(uuid) from public, anon;
grant execute on function public.admin_award_ballots(uuid) to authenticated;
