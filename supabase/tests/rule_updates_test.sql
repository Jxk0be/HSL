-- Rule update posts (rolled back; expect: ERROR: ALL TESTS PASSED (n checks)).
-- Migration rule_updates: what counts as new, claiming once, releasing, service role only.
do $test$
declare
  r jsonb; v_checks int := 0;
begin
  update public.discord_rule_updates set seen = array['old|1.1'], rule_hash = 'h1' where id = 1;

  r := public.rule_updates_claim(array['old|1.1'], 'h1');
  if r <> '{"new": [], "text_changed": false}' then raise exception 'FAIL: nothing changed: %', r; end if;
  v_checks := v_checks + 1;

  r := public.rule_updates_claim(array['new|2.2', 'new|2.2', 'old|1.1'], 'h2');
  if r <> '{"new": ["new|2.2"], "text_changed": true}' then raise exception 'FAIL: one new entry: %', r; end if;
  v_checks := v_checks + 1;

  r := public.rule_updates_claim(array['new|2.2', 'old|1.1'], 'h2');
  if r <> '{"new": [], "text_changed": false}' then raise exception 'FAIL: claimed twice: %', r; end if;
  v_checks := v_checks + 1;

  perform public.rule_updates_release(array['new|2.2']);
  r := public.rule_updates_claim(array['new|2.2', 'old|1.1'], 'h2');
  if r <> '{"new": ["new|2.2"], "text_changed": false}' then raise exception 'FAIL: not back after a release: %', r; end if;
  v_checks := v_checks + 1;

  r := public.rule_updates_claim(array['old|1.1'], 'h3');
  if r <> '{"new": [], "text_changed": true}' then raise exception 'FAIL: rule text changed with no entry: %', r; end if;
  v_checks := v_checks + 1;

  if has_function_privilege('authenticated', 'public.rule_updates_claim(text[], text)', 'execute')
     or has_function_privilege('anon', 'public.rule_updates_release(text[])', 'execute')
     or has_table_privilege('authenticated', 'public.discord_rule_updates', 'select') then
    raise exception 'FAIL: only the bot may use this';
  end if;
  v_checks := v_checks + 1;

  raise exception 'ALL TESTS PASSED (% checks)', v_checks;
end;
$test$;
