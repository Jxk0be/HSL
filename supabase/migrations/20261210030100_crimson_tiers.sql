-- Crimson 1 / 2 / 3 (owner decision, Dec 10, 2026; docs/season2-divisions-plan.md, step 1).
--
-- * Crimson 1–3 can play, like the old 'crimson' (Gold is still the minimum, Top 250 still can't play,
--   Iridescent still needs its exception: none of that changes here).
-- * The old 'crimson' stays valid for Season 1. A season with crimson_tiers_required (default true for every
--   new season, false for the seasons that exist now) treats it as unfinished: is_profile_complete() is false
--   and rank_block_reason() asks the player to choose their tier. Nothing changes for Season 1.
-- * Nobody can pick the old 'crimson' any more (players already on it keep it until they choose).

-- Existing rows get false through the column default; new seasons get true. No UPDATE, so no audit rows.
alter table public.seasons add column crimson_tiers_required boolean not null default false;
alter table public.seasons alter column crimson_tiers_required set default true;

comment on column public.seasons.crimson_tiers_required is
  'While this season is active (signups/regular/playoffs), players whose rank is the old Crimson must choose Crimson 1, 2 or 3 before any league action. False for Season 1.';

-- True while the active season needs Crimson tiers. Public: the site uses it to make the prompt required.
create function public.crimson_tier_required()
returns boolean
language sql
stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.seasons s
     where s.status in ('signups', 'regular', 'playoffs')
       and s.crimson_tiers_required
  );
$$;
revoke all on function public.crimson_tier_required() from public;
grant execute on function public.crimson_tier_required() to anon, authenticated, service_role;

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
            or (p.cod_rank = 'iridescent' and p.rank_exception_at is not null))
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
           when p.cod_rank in ('bronze', 'silver') then 'HSL is for Gold to Crimson players, so your rank can''t play in the league (rule 2.8). 8s are open to everyone.'
           when p.cod_rank = 'top250' then 'Top 250 players can''t play in HSL (rule 2.8). 8s are open to everyone.'
           when p.cod_rank = 'iridescent' and p.rank_exception_at is null then 'Iridescent players need an exception approved by an admin before they can play (rule 2.9). The admins have been told.'
           when p.cod_rank = 'crimson' and public.crimson_tier_required() then 'Choose your Crimson tier (Crimson 1, 2 or 3) on your profile first.'
         end
    from public.profiles p
   where p.id = p_user_id;
$function$;

-- The old 'crimson' can be kept but never chosen again.
create function public.profiles_no_legacy_crimson()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.cod_rank = 'crimson'
     and (tg_op = 'INSERT' or old.cod_rank is distinct from 'crimson')
     and (select auth.uid()) is not null and not public.is_internal() then
    raise exception 'Choose Crimson 1, 2 or 3.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke execute on function public.profiles_no_legacy_crimson() from public, anon, authenticated;
create trigger profiles_no_legacy_crimson before insert or update of cod_rank on public.profiles
  for each row execute function public.profiles_no_legacy_crimson();
