-- My Team shows a team's captain, co-captain and manager whether Staff marked its entry fee as paid (owner, Dec 23, 2026).
-- Only the date: never the comment or who marked it. Null = not marked as paid.
create function public.my_team_payment(p_team_id uuid)
returns timestamptz
language plpgsql
stable security definer
set search_path = ''
as $$
begin
  if not public.is_captain_of(p_team_id) then
    raise exception 'Only the team''s captain, co-captain or manager can see this' using errcode = '42501';
  end if;
  return (select p.paid_at from public.team_payments p where p.team_id = p_team_id);
end;
$$;
revoke all on function public.my_team_payment(uuid) from public, anon;
grant execute on function public.my_team_payment(uuid) to authenticated;
