-- Optional read-only assertion checks. Run AFTER the migration in SQL Editor.
-- Does not create users or read private customer coordinates.
do $$
begin
  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'driver_test_access' and c.relrowsecurity
  ) or not exists (
    select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname = 'driver_test_assignments' and c.relrowsecurity
  ) then raise exception 'Driver RLS must be enabled'; end if;
  if has_table_privilege('authenticated', 'public.driver_test_access', 'SELECT')
    or has_table_privilege('authenticated', 'public.driver_test_access', 'INSERT')
    or has_table_privilege('authenticated', 'public.driver_test_access', 'UPDATE')
    or has_table_privilege('authenticated', 'public.driver_test_assignments', 'SELECT')
    or has_table_privilege('authenticated', 'public.driver_test_assignments', 'INSERT')
    or has_table_privilege('authenticated', 'public.driver_test_assignments', 'UPDATE')
    or has_table_privilege('authenticated', 'public.driver_test_assignments', 'DELETE')
  then raise exception 'Authenticated direct driver table access is forbidden'; end if;
  if has_function_privilege('anon', 'public.deligo_driver_snapshot()', 'EXECUTE')
    or has_function_privilege('anon', 'public.deligo_driver_set_available(boolean)', 'EXECUTE')
    or has_function_privilege('anon', 'public.deligo_driver_accept(uuid)', 'EXECUTE')
    or has_function_privilege('anon', 'public.deligo_driver_release(uuid)', 'EXECUTE')
  then raise exception 'Anonymous driver RPC access is forbidden'; end if;
  if not has_function_privilege('authenticated', 'public.deligo_driver_snapshot()', 'EXECUTE')
    or not has_function_privilege('authenticated', 'public.deligo_driver_accept(uuid)', 'EXECUTE')
  then raise exception 'Authenticated RPC execution missing'; end if;
  if (select count(*) from pg_indexes
    where schemaname = 'public' and tablename = 'driver_test_assignments'
      and indexname in ('deligo_test_one_driver_per_ride', 'deligo_test_one_ride_per_driver')
      and indexdef like 'CREATE UNIQUE INDEX%WHERE%test_accepted%') <> 2
  then raise exception 'Assignment uniqueness indexes missing'; end if;
end;
$$;
select 'driver_schema_checks_ok' as verification;
