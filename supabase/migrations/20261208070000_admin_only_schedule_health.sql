-- Admin-only: building the schedule, the preseason pairings and the playoff bracket, and the Health
-- page (owner decision, Dec 8, 2026). Staff keep single-match edits (Content → Matches) and the
-- Scheduling desk (times, deadlines, forfeits). Only each function's permission check changes:
-- is_admin() (Admin or Staff) becomes is_owner() (Admin). The bodies are otherwise kept as live.
do $$
declare
  v_fn record;
  v_def text;
  v_new text;
begin
  for v_fn in
    select * from (values
      ('public.create_matches(uuid, jsonb, boolean)',
       E'if not public.is_admin() then\n    raise exception ''Only league staff can create the schedule'' using errcode = ''42501'';',
       E'if not public.is_owner() then\n    raise exception ''Admins only: only an Admin can build the schedule'' using errcode = ''42501'';'),
      ('public.playoff_generate(uuid, uuid[], jsonb, boolean)',
       E'if not public.is_admin() then\n    raise exception ''Only league staff can set up the playoffs'' using errcode = ''42501'';',
       E'if not public.is_owner() then\n    raise exception ''Admins only: only an Admin can set up the playoffs'' using errcode = ''42501'';'),
      ('public.preseason_generate(uuid, boolean)',
       E'if not public.is_admin() then\n    raise exception ''Only admins can make the preseason schedule'' using errcode = ''42501'';',
       E'if not public.is_owner() then\n    raise exception ''Admins only: only an Admin can make the preseason schedule'' using errcode = ''42501'';'),
      ('public.admin_health()',
       E'if not public.is_admin() then\n    raise exception ''Admins only'' using errcode = ''42501'';',
       E'if not public.is_owner() then\n    raise exception ''Admins only'' using errcode = ''42501'';')
    ) as t(sig, old, new)
  loop
    v_def := pg_get_functiondef(v_fn.sig::regprocedure);
    v_new := replace(v_def, v_fn.old, v_fn.new);
    if v_new = v_def then
      raise exception 'Permission check not found in %', v_fn.sig;
    end if;
    execute v_new;
  end loop;
end;
$$;
