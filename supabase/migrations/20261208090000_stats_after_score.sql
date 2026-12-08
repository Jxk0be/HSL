-- Stats right after a score (owner, Dec 8, 2026): a match whose teams never agreed a time on the
-- site kept time_tbd and the Sunday deadline as scheduled_at, so the caster sheet said "Not started
-- yet" even after Staff entered the score. Now (1) caster_save_stats accepts any match that has a
-- map result, and (2) admin_set_result on a match with no agreed time records it as played now
-- (fixed-time matches keep their time). Only those two checks change; the bodies are kept as live.
do $$
declare
  v_def text;
  v_new text;
begin
  v_def := pg_get_functiondef('public.caster_save_stats(uuid, jsonb)'::regprocedure);
  v_new := replace(v_def,
    'if m.time_tbd or m.scheduled_at > now() then',
    'if (m.time_tbd or m.scheduled_at > now())
     and not exists (select 1 from public.match_maps mm where mm.match_id = m.id) then');
  if v_new = v_def then raise exception 'started check not found in caster_save_stats'; end if;
  execute v_new;

  v_def := pg_get_functiondef('public.admin_set_result(uuid, jsonb, text)'::regprocedure);
  v_new := replace(v_def,
    'forfeit_team_id = null, double_forfeit = false, time_tbd = false, confirmed_at = now(), result_source = ''admin''',
    'forfeit_team_id = null, double_forfeit = false, time_tbd = false, confirmed_at = now(), result_source = ''admin'',
         scheduled_at = case when m.time_tbd then least(m.scheduled_at, now()) else m.scheduled_at end');
  if v_new = v_def then raise exception 'result update not found in admin_set_result'; end if;
  execute v_new;
end;
$$;
