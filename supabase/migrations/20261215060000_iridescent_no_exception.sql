-- Iridescent plays without an exception from Season 2 on (owner decision, Dec 15, 2026; plan default 5,
-- docs/season2-divisions-plan.md). HSL Ascension is their division.
--
-- * seasons.iridescent_exception_required: true for every season that exists now (Season 1 keeps the exception
--   until it ends), false for new seasons. Same pattern as crimson_tiers_required, and no UPDATE, so no audit rows.
-- * iridescent_exception_required() (public): true while an active season (signups/regular/playoffs) has it on.
-- * is_profile_complete(), rank_block_reason() and the #admin-only alert (profiles_rank_notify) only ask for an
--   exception while it is required. Approved exceptions stay on profiles; they just stop mattering.

-- Existing rows get true through the column default; new seasons get false.
alter table public.seasons add column iridescent_exception_required boolean not null default true;
alter table public.seasons alter column iridescent_exception_required set default false;

comment on column public.seasons.iridescent_exception_required is
  'While this season is active (signups/regular/playoffs), Iridescent players need an Admin-approved exception to play. True for Season 1, false from Season 2 on.';

create function public.iridescent_exception_required()
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.seasons s
     where s.status in ('signups', 'regular', 'playoffs')
       and s.iridescent_exception_required
  );
$$;
revoke all on function public.iridescent_exception_required() from public;
grant execute on function public.iridescent_exception_required() to anon, authenticated, service_role;

create or replace function public.is_profile_complete(p_user_id uuid)
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
     where p.id = p_user_id
       and p.is_player
       and p.activision_id is not null
       and p.platform is not null
       and ((p.cod_rank between 'gold' and 'crimson_3'
             and not (p.cod_rank = 'crimson' and public.crimson_tier_required()))
            or (p.cod_rank = 'iridescent'
                and (p.rank_exception_at is not null or not public.iridescent_exception_required())))
  );
$$;

create or replace function public.rank_block_reason(p_user_id uuid)
 returns text
 language sql
 stable security definer
 set search_path to ''
as $function$
  select case
           when p.cod_rank is null then 'Set your rank on your profile first (rule 2.8).'
           when p.cod_rank in ('bronze', 'silver') then
             case when public.iridescent_exception_required()
                  then 'HSL is for Gold to Crimson players, so your rank can''t play in the league (rule 2.8). 8s are open to everyone.'
                  else 'HSL is for Gold to Iridescent players, so your rank can''t play in the league (rule 2.8). 8s are open to everyone.' end
           when p.cod_rank = 'top250' then 'Top 250 players can''t play in HSL (rule 2.8). 8s are open to everyone.'
           when p.cod_rank = 'iridescent' and p.rank_exception_at is null and public.iridescent_exception_required()
             then 'Iridescent players need an exception approved by an admin before they can play (rule 2.9). The admins have been told.'
           when p.cod_rank = 'crimson' and public.crimson_tier_required() then 'Choose your Crimson tier (Crimson 1, 2 or 3) on your profile first.'
         end
    from public.profiles p
   where p.id = p_user_id;
$function$;

-- The #admin-only alert only while there's an exception to approve.
create or replace function public.profiles_rank_notify()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.cod_rank = 'iridescent' and old.cod_rank is distinct from 'iridescent' and new.is_player
     and public.iridescent_exception_required() then
    perform public.enqueue_notification('rank_exception_needed', jsonb_build_object('user_id', new.id));
  end if;
  return new;
end;
$$;
revoke execute on function public.profiles_rank_notify() from public, anon, authenticated;
