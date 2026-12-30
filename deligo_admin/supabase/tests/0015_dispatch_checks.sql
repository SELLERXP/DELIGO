-- Optional, rollback-only test on Deligo-Dev. Requires an approved free driver,
-- separate admin and rider accounts. No permanent test rows or config changes.
begin;
do $$
declare v_rider uuid; v_driver uuid; v_admin uuid; v_near uuid; v_far uuid; v_expanded uuid;
  v_cfg jsonb; v_snapshot jsonb; v_result jsonb; v_token uuid; v_now timestamptz;
begin
  if has_table_privilege('authenticated','public.deligo_test_driver_presence','SELECT')
     or has_table_privilege('authenticated','public.deligo_test_driver_presence','INSERT')
     or has_table_privilege('authenticated','public.deligo_test_dispatch_config','UPDATE')
     or has_function_privilege('anon','public.deligo_driver_dispatch_position(uuid,double precision,double precision,double precision)','EXECUTE')
     or has_function_privilege('authenticated','public.deligo_test_distance_m(double precision,double precision,double precision,double precision)','EXECUTE')
  then raise exception 'Unsafe dispatch grants'; end if;
  if public.deligo_test_distance_m(36,3,36,3)<>0
    or public.deligo_test_distance_m(36,3,36.01,3) not between 1100 and 1120
    then raise exception 'Distance calculation invalid';end if;
  v_now:=clock_timestamp();
  if public.deligo_test_search_radius_m(v_now,v_now,3,12,30)<>3000
    or public.deligo_test_search_radius_m(v_now-interval '31 seconds',v_now,3,12,30)<>6000
    or public.deligo_test_search_radius_m(v_now-interval '61 seconds',v_now,3,12,30)<>12000
    then raise exception 'Radius progression invalid';end if;
  select r.rider_id into v_rider from public.ride_test_access r join auth.users u on u.id=r.rider_id
    where r.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.driver_test_access d where d.driver_id=r.rider_id)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=r.rider_id) limit 1;
  select d.driver_id into v_driver from public.driver_test_access d join auth.users u on u.id=d.driver_id
    where d.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=d.driver_id)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=d.driver_id)
      and not exists(select 1 from public.driver_test_assignments a where a.driver_id=d.driver_id
          and a.status in ('test_accepted','test_arrived','test_in_progress')) limit 1;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id)
      and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id) limit 1;
  if v_rider is null or v_driver is null or v_admin is null then
    raise exception 'Need separate approved rider, admin and free driver for tests';
  end if;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  if public.deligo_admin_dispatch_settings()->>'approved' is distinct from 'false'
    or public.deligo_driver_dispatch_position(null,36.75,3.05,50)->>'result' is distinct from 'not_approved'
    then raise exception 'Unauthorized dispatch access';end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  v_cfg:=public.deligo_admin_dispatch_settings();
  if public.deligo_admin_set_dispatch((v_cfg->>'revision')::uuid,true,3,12,30) is distinct from 'updated'
    then raise exception 'Admin config failed';end if;
  if public.deligo_admin_set_dispatch((v_cfg->>'revision')::uuid,true,3,12,30) is distinct from 'version_changed'
    then raise exception 'Stale admin config accepted';end if;
  delete from public.deligo_test_driver_presence where driver_id=v_driver;
  update public.driver_test_access set available=true where driver_id=v_driver;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,
      distance_m,duration_s,fare_dzd,created_at)
    values(v_rider,gen_random_uuid(),36.751,3.05,36.76,3.06,5000,300,1,clock_timestamp()) returning id into v_near;
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,
      distance_m,duration_s,fare_dzd,created_at)
    values(v_rider,gen_random_uuid(),36.95,3.05,36.96,3.06,5000,300,1,clock_timestamp()) returning id into v_far;
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,
      distance_m,duration_s,fare_dzd,created_at)
    values(v_rider,gen_random_uuid(),36.795,3.05,36.80,3.06,5000,300,1,clock_timestamp()-interval '35 seconds') returning id into v_expanded;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_driver_accept(v_near) is distinct from 'location_required' then
    raise exception 'Accepted without a fresh location';end if;
  if public.deligo_driver_snapshot()->'offers' is distinct from '[]'::jsonb then
    raise exception 'Offers leaked without location';end if;
  v_result:=public.deligo_driver_dispatch_position(null,36.75,3.05,50);
  if v_result->>'result' is distinct from 'published' then raise exception 'Location rejected';end if;
  v_token:=(v_result->>'share_token')::uuid;
  v_snapshot:=public.deligo_driver_snapshot();
  if not exists(select 1 from jsonb_array_elements(v_snapshot->'offers') o where o->>'id'=v_near::text)
    or not exists(select 1 from jsonb_array_elements(v_snapshot->'offers') o where o->>'id'=v_expanded::text)
    or exists(select 1 from jsonb_array_elements(v_snapshot->'offers') o where o->>'id'=v_far::text or o?'pickup_lat' or o?'rider_id')
    then raise exception 'Wrong nearby offers or privacy failure';end if;
  if not exists(select 1 from public.deligo_test_notifications where recipient_id=v_driver and request_id=v_near and event_type='new_offer')
    or exists(select 1 from public.deligo_test_notifications where recipient_id=v_driver and request_id=v_far and event_type='new_offer')
    then raise exception 'Wrong offer notifications';end if;
  if public.deligo_driver_accept(v_far) is distinct from 'out_of_range' then raise exception 'Accepted outside radius';end if;
  if public.deligo_driver_dispatch_stop(gen_random_uuid())<>'stopped'
    or not exists(select 1 from public.deligo_test_driver_presence where driver_id=v_driver and share_token=v_token)
    then raise exception 'Wrong token revoked current session';end if;
  update public.deligo_test_driver_presence set valid_until=clock_timestamp()-interval '1 second' where driver_id=v_driver;
  if public.deligo_driver_dispatch_position(v_token,36.75,3.05,50)->>'result' is distinct from 'expired'
    or public.deligo_driver_accept(v_near) is distinct from 'location_required' then raise exception 'Expired location accepted';end if;
  update public.deligo_test_driver_presence set updated_at=clock_timestamp()-interval '10 seconds' where driver_id=v_driver;
  v_result:=public.deligo_driver_dispatch_position(null,36.75,3.05,50);
  if v_result->>'result' is distinct from 'published' then raise exception 'Restart failed';end if;
  if public.deligo_driver_accept(v_near) is distinct from 'accepted' then raise exception 'Nearby acceptance failed';end if;
  if exists(select 1 from public.deligo_test_driver_presence where driver_id=v_driver)
    then raise exception 'Location retained after acceptance';end if;
  if public.deligo_driver_accept(v_near) is distinct from 'accepted' then raise exception 'Accept retry not idempotent';end if;
end;
$$;
rollback;
select 'dispatch_checks_ok' as verification;
