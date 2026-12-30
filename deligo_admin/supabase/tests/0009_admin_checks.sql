-- Optional DEV verification with existing separately approved admin, rider and driver.
-- No persistent changes. Run from trusted SQL Editor, never from a client app.
begin;
do $$
declare
  v_admin uuid;
  v_rider uuid;
  v_driver uuid;
  v_result jsonb;
begin
  if has_table_privilege('authenticated','public.admin_test_access','SELECT')
    or has_table_privilege('authenticated','public.admin_test_access','INSERT')
    or has_table_privilege('authenticated','public.admin_test_access','UPDATE')
    or has_table_privilege('anon','public.admin_test_access','SELECT')
    or has_function_privilege('anon','public.deligo_admin_test_snapshot()','EXECUTE')
    or not has_function_privilege('authenticated','public.deligo_admin_test_snapshot()','EXECUTE')
    then raise exception 'Unsafe admin grants'; end if;
  select a.admin_id into v_admin from public.admin_test_access a
    join auth.users u on u.id=a.admin_id where a.enabled and u.email_confirmed_at is not null
    and not exists (select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
    and not exists (select 1 from public.driver_test_access d where d.driver_id=a.admin_id) limit 1;
  select rider_id into v_rider from public.ride_test_access where enabled limit 1;
  select driver_id into v_driver from public.driver_test_access where enabled limit 1;
  if v_admin is null or v_rider is null or v_driver is null then
    raise exception 'Provision independent admin and existing test rider/driver first'; end if;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  if public.deligo_admin_test_snapshot() is distinct from '{"approved":false}'::jsonb then
    raise exception 'Rider received admin data'; end if;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_admin_test_snapshot() is distinct from '{"approved":false}'::jsonb then
    raise exception 'Driver received admin data'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  v_result:=public.deligo_admin_test_snapshot();
  if v_result->>'approved' is distinct from 'true' then raise exception 'Admin could not read'; end if;
  if jsonb_array_length(v_result->'riders')>50 or jsonb_array_length(v_result->'drivers')>50 or jsonb_array_length(v_result->'rides')>50
    then raise exception 'Unbounded response'; end if;
  if (v_result->'stats'->>'rides_total')::bigint is distinct from
      (select count(*) from public.ride_requests where is_test and status='test_requested')
    then raise exception 'Incorrect ride count'; end if;
  if exists (select 1 from jsonb_array_elements(v_result->'rides') e
    where e ?| array['pickup_lat','pickup_lon','destination_lat','destination_lon','share_token','email'])
    then raise exception 'Unexpected private fields'; end if;
  update public.admin_test_access set enabled=false where admin_id=v_admin;
  if public.deligo_admin_test_snapshot() is distinct from '{"approved":false}'::jsonb then
    raise exception 'Disabled admin can still access data'; end if;
end;
$$;
rollback;
select 'admin_checks_ok' as verification;
