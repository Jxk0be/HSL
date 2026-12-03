-- HSL relabel: BIL wording left in earlier (applied, never edited) migrations.
-- 1. audit_summary (and so audit_log_public): system actions read "HSL bot", not "Blackhat bot".
-- 2. rank_block_reason: HSL instead of BIL (mirrors apps/web/src/lib/validation/profile.ts).
-- Bodies are otherwise identical to the latest definitions; CREATE OR REPLACE keeps the grants.

create or replace function public.audit_summary(p_actor_role text, p_actor_name text, p_action text, p_table text, p_row_id text, p_old jsonb, p_new jsonb)
 returns text
 language sql
 stable security definer
 set search_path to ''
as $function$
  select case
    when p_action in ('account_removed', 'discord_kicked') then
      concat_ws(' ',
        initcap(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown'),
        case p_action when 'account_removed' then 'removed the site account of' else 'kicked from Discord:' end,
        coalesce(p_old ->> 'activision_id', 'a player'))
      || case when p_action = 'account_removed' and (p_new ->> 'kicked_from_discord')::boolean then ' and kicked them from Discord' else '' end
      || coalesce(' (' || (p_new ->> 'reason') || ')', '')
    else
      concat_ws(' ',
           case when p_actor_role = 'system' then 'HSL bot'
                else initcap(coalesce(p_actor_role, 'staff')) || ' ' || coalesce(p_actor_name, 'unknown') end,
           case p_action when 'insert' then 'added' when 'update' then 'changed' when 'delete' then 'removed'
                else p_action end,
           public.audit_row_label(p_table, p_row_id, coalesce(p_new, p_old)))
         || case when p_action = 'update' then
              ': ' || (
                select string_agg(
                         format('%s %s → %s', replace(k, '_', ' '),
                                coalesce(p_old ->> k, '—'), coalesce(p_new ->> k, '—')),
                         ', ' order by k)
                  from jsonb_object_keys(coalesce(p_new, '{}'::jsonb)) k
              )
            else '' end
  end;
$function$;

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
         end
    from public.profiles p
   where p.id = p_user_id;
$function$;
