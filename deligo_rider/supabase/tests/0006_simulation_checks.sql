-- Optional read-only checks after 0006.
do $$
begin
  if has_table_privilege('authenticated','public.driver_test_locations','SELECT')
    or has_table_privilege('authenticated','public.driver_test_locations','INSERT')
    or has_table_privilege('authenticated','public.driver_test_locations','UPDATE')
    or has_table_privilege('authenticated','public.driver_test_locations','DELETE')
    or has_table_privilege('anon','public.driver_test_locations','SELECT')
  then raise exception 'Simulation table must not be directly accessible'; end if;
  if has_function_privilege('anon','public.deligo_driver_simulate_location(uuid,integer)','EXECUTE')
    or has_function_privilege('anon','public.deligo_rider_test_tracking(uuid)','EXECUTE')
    or has_function_privilege('anon','public.deligo_driver_stop_simulation(uuid)','EXECUTE')
  then raise exception 'Anonymous simulation forbidden'; end if;
  if not has_function_privilege('authenticated','public.deligo_driver_simulate_location(uuid,integer)','EXECUTE')
    or not has_function_privilege('authenticated','public.deligo_rider_test_tracking(uuid)','EXECUTE')
  then raise exception 'Simulation RPC missing'; end if;
  if not exists (select 1 from pg_trigger
    where tgrelid='public.driver_test_assignments'::regclass
      and tgname='deligo_clear_location_after_status' and not tgisinternal)
  then raise exception 'Cleanup trigger missing'; end if;
end;
$$;
select 'simulation_checks_ok' as verification;
