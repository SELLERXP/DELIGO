-- Optional read-only schema checks after 0005.
do $$
begin
  if has_function_privilege('anon', 'public.deligo_driver_advance(uuid,text)', 'EXECUTE')
    or has_function_privilege('anon', 'public.deligo_rider_test_history()', 'EXECUTE')
  then raise exception 'Anonymous lifecycle API access forbidden'; end if;
  if not has_function_privilege('authenticated', 'public.deligo_driver_advance(uuid,text)', 'EXECUTE')
    then raise exception 'Driver lifecycle RPC missing'; end if;
  if has_table_privilege('authenticated','public.driver_test_assignments','SELECT')
    or has_table_privilege('authenticated','public.driver_test_assignments','INSERT')
    or has_table_privilege('authenticated','public.driver_test_assignments','UPDATE')
  then raise exception 'Direct assignment access forbidden'; end if;
  if not exists (select 1 from pg_indexes where schemaname='public'
    and indexname='deligo_test_one_driver_per_ride'
    and indexdef like 'CREATE UNIQUE INDEX%test_completed%')
  then raise exception 'Completed ride must remain exclusive'; end if;
  if not exists (select 1 from pg_indexes where schemaname='public'
    and indexname='deligo_test_one_ride_per_driver'
    and indexdef like 'CREATE UNIQUE INDEX%test_in_progress%'
    and indexdef not like '%test_completed%')
  then raise exception 'Active driver uniqueness missing'; end if;
  if exists (
    select 1 from pg_constraint
    where conrelid = 'public.driver_test_assignments'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) like '%test_accepted%'
      and pg_get_constraintdef(oid) like '%test_released%'
      and pg_get_constraintdef(oid) not like '%test_arrived%'
  ) then raise exception 'Old lifecycle constraint remains'; end if;
end;
$$;
select 'lifecycle_checks_ok' as verification;
