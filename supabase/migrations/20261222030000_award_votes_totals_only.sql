-- Season awards: Admins see how the vote is going, but no longer who picked whom (owner decision, Dec 22, 2026).
-- admin_award_ballots keeps its name for pages already open; it only returns totals now.
create or replace function public.admin_award_ballots(p_season_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not coalesce(public.is_owner(), false) then
    raise exception 'Only Admins can see the votes so far.' using errcode = '42501';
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
      'voted', coalesce((select jsonb_object_agg(x.award, x.n) from (select v.award, count(distinct v.voter_id) as n from v group by 1) x), '{}')));
end;
$$;
comment on column public.season_award_ballots.admins_can_see is 'Unused: nobody can read a ballot. Kept, with save_award_ballot''s p_admins_can_see, for pages opened before that changed.';
