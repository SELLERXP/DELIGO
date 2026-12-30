-- Optional read-only verification after 0007.
do $$
begin
  if has_table_privilege('authenticated','public.driver_test_locations','SELECT')
    or has_table_privilege('authenticated','public.driver_test_device_shares','SELECT')
    or has_table_privilege('authenticated','public.driver_test_device_shares','INSERT')
    or has_table_privilege('authenticated','public.driver_test_locations','UPDATE')
  then raise exception 'Private device locations/leases must not be accessible directly'; end if;
  if has_function_privilege('anon','public.deligo_driver_start_device_share(uuid)','EXECUTE')
    or has_function_privilege('anon','public.deligo_driver_publish_device_location(uuid,uuid,double precision,double precision,double precision)','EXECUTE')
    or has_function_privilege('anon','public.deligo_driver_stop_device_share(uuid,uuid)','EXECUTE')
    or has_function_privilege('authenticated','public.deligo_purge_expired_tracking()','EXECUTE')
  then raise exception 'Tracking privilege mismatch'; end if;
  if not exists (select 1 from cron.job where jobname='deligo-clean-test-location' and active)
  then raise exception 'Location cleanup cron schedule is not active'; end if;
end;
$$;
select 'device_location_checks_ok' as verification;
