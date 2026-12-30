-- Optional development integration test (with separate approved admin, idle
-- driver and rider with no open rides). Stop all three apps first.
-- Every fixture and state change is reverted by rollback.
begin;
do $$
declare
  v_admin uuid;
  v_rider uuid;
  v_driver uuid;
  v_ride uuid:=gen_random_uuid();
  v_log_before bigint;
  v_result text;
begin
  if has_table_privilege('authenticated','public.admin_test_audit','SELECT')
    or has_table_privilege('authenticated','public.admin_test_audit','INSERT')
    or has_table_privilege('authenticated','public.admin_test_audit','UPDATE')
    or has_table_privilege('authenticated','public.admin_test_audit','DELETE')
    or has_table_privilege('authenticated','public.ride_test_access','UPDATE')
    or has_table_privilege('authenticated','public.driver_test_access','UPDATE')
    or has_function_privilege('anon','public.deligo_admin_manage_test_account(uuid,text,text)','EXECUTE')
    then raise exception 'Unsafe management permissions'; end if;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
    and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id)
    limit 1;
  select x.rider_id into v_rider from public.ride_test_access x join auth.users u on u.id=x.rider_id
    where x.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.admin_test_access a where a.admin_id=x.rider_id)
    and not exists(select 1 from public.driver_test_access d where d.driver_id=x.rider_id)
    and not exists(select 1 from public.ride_requests r where r.rider_id=x.rider_id and r.is_test
      and r.status='test_requested' and r.close_status is null
      and not exists(select 1 from public.driver_test_assignments a where a.ride_id=r.id
        and a.status in ('test_completed','test_cancelled','test_ended_early')))
    limit 1;
  select x.driver_id into v_driver from public.driver_test_access x join auth.users u on u.id=x.driver_id
    where x.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.admin_test_access a where a.admin_id=x.driver_id)
    and not exists(select 1 from public.ride_test_access r where r.rider_id=x.driver_id)
    and not exists(select 1 from public.driver_test_assignments a where a.driver_id=x.driver_id
      and a.status in ('test_accepted','test_arrived','test_in_progress'))
    limit 1;
  if v_admin is null or v_rider is null or v_driver is null
    then raise exception 'Use a separate approved admin, rider with no open rides and idle driver'; end if;
  select count(*) into v_log_before from public.admin_test_audit;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  if public.deligo_admin_manage_test_account(v_driver,'driver','disable') is distinct from 'not_approved'
    then raise exception 'Rider obtained management access'; end if;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_admin_manage_test_account(v_rider,'rider','disable') is distinct from 'not_approved'
    then raise exception 'Driver obtained management access'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  if public.deligo_admin_manage_test_account(v_admin,'driver','approve') is distinct from 'role_conflict'
    then raise exception 'Admin role conflict was allowed'; end if;
  if public.deligo_admin_manage_test_account(v_rider,'driver','approve') is distinct from 'role_conflict'
    then raise exception 'Cross-role approval allowed'; end if;
  if public.deligo_admin_manage_test_account(v_rider,'rider','approve') is distinct from 'already_registered'
    then raise exception 'Duplicate approval was not rejected'; end if;
  if public.deligo_admin_manage_test_account(v_rider,'rider','disable') is distinct from 'disabled'
    then raise exception 'Rider disable failed'; end if;
  begin
    insert into public.ride_requests(id,rider_id,client_request_id,pickup_lat,pickup_lon,
      destination_lat,destination_lon,distance_m,duration_s,fare_dzd)
      values(v_ride,v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,2500,300,200);
    raise exception 'Disabled rider inserted booking';
  exception when insufficient_privilege then
    null;
  end;
  if public.deligo_admin_manage_test_account(v_rider,'rider','enable') is distinct from 'enabled'
    then raise exception 'Rider enable failed'; end if;
  insert into public.ride_requests(id,rider_id,client_request_id,pickup_lat,pickup_lon,
    destination_lat,destination_lon,distance_m,duration_s,fare_dzd)
    values(v_ride,v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,2500,300,200);
  if public.deligo_admin_manage_test_account(v_rider,'rider','disable') is distinct from 'has_open_ride'
    then raise exception 'Rider with waiting ride was disabled'; end if;
  if public.deligo_admin_manage_test_account(v_driver,'driver','disable') is distinct from 'disabled'
    then raise exception 'Driver disable failed'; end if;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_driver_accept(v_ride) is distinct from 'not_approved'
    then raise exception 'Disabled driver accepted ride'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  if public.deligo_admin_manage_test_account(v_driver,'driver','enable') is distinct from 'enabled'
    then raise exception 'Driver enable failed'; end if;
  if exists(select 1 from public.driver_test_access where driver_id=v_driver and available)
    then raise exception 'Driver availability enabled automatically'; end if;
  if public.deligo_admin_manage_test_account(v_driver,'driver','enable') is distinct from 'no_change'
    then raise exception 'Repeated enable should be a no-op'; end if;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_driver_set_available(true) is distinct from 'updated'
    then raise exception 'Driver availability test failed'; end if;
  if public.deligo_driver_accept(v_ride) is distinct from 'accepted'
    then raise exception 'Driver acceptance fixture failed'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  if public.deligo_admin_manage_test_account(v_driver,'driver','disable') is distinct from 'has_open_ride'
    then raise exception 'Active driver was disabled'; end if;
  if (select count(*) from public.admin_test_audit)<>v_log_before+4
    then raise exception 'Audit must contain exactly successful changes'; end if;
  if not exists (select 1 from jsonb_array_elements(public.deligo_admin_test_snapshot()->'audit') e
    where e->>'target_id'=v_driver::text and e->>'action'='enabled')
    then raise exception 'Audit event not visible to admin'; end if;
end;
$$;
rollback;
select 'management_checks_ok' as verification;
