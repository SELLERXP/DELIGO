-- Read-only privilege checks, optional after the migration.
do $$
begin
  if has_function_privilege('anon', 'public.deligo_rider_test_history()', 'EXECUTE')
    then raise exception 'Anonymous access forbidden'; end if;
  if not has_function_privilege('authenticated', 'public.deligo_rider_test_history()', 'EXECUTE')
    then raise exception 'Authenticated execution missing'; end if;
  if has_table_privilege('authenticated', 'public.driver_test_assignments', 'SELECT')
    then raise exception 'Assignment table must remain private'; end if;
end;
$$;
select 'rider_history_checks_ok' as verification;
