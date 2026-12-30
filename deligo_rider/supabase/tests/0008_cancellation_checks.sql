-- Optional DEV integration test. Run only after 0008, both apps stopped,
-- with an approved confirmed rider and a separate approved idle driver.
-- All fixture rows and availability changes are rolled back.
begin;
do $$
declare
  r uuid;
  d uuid;
  ride1 uuid := gen_random_uuid();
  ride2 uuid := gen_random_uuid();
  ride3 uuid := gen_random_uuid();
  a uuid;
  b uuid;
  j jsonb;
  v text;
begin
  if has_function_privilege('anon','public.deligo_rider_close_test_ride(uuid,text,boolean)','EXECUTE')
     or has_function_privilege('anon','public.deligo_driver_close_test_ride(uuid,uuid,text,boolean)','EXECUTE')
     or has_function_privilege('authenticated','public.deligo_driver_release(uuid)','EXECUTE')
     or has_table_privilege('authenticated','public.ride_requests','UPDATE')
     or has_table_privilege('authenticated','public.driver_test_assignments','UPDATE')
  then raise exception 'Unsafe cancellation privileges'; end if;
  select x.rider_id into r from public.ride_test_access x join auth.users u on u.id=x.rider_id
  where x.enabled and u.email_confirmed_at is not null limit 1;
  select x.driver_id into d from public.driver_test_access x join auth.users u on u.id=x.driver_id
  where x.enabled and u.email_confirmed_at is not null and x.driver_id<>r
    and not exists (select 1 from public.ride_test_access q where q.rider_id=x.driver_id and q.enabled)
    and not exists (select 1 from public.driver_test_assignments q
      where q.driver_id=x.driver_id and q.status in ('test_accepted','test_arrived','test_in_progress'))
  limit 1;
  if r is null or d is null then raise exception 'Use an approved rider and an idle approved driver'; end if;
  update public.driver_test_access set available=true where driver_id=d;
  insert into public.ride_requests(id,rider_id,client_request_id,pickup_lat,pickup_lon,
      destination_lat,destination_lon,distance_m,duration_s,fare_dzd)
    select id,r,gen_random_uuid(),36.75,3.05,36.76,3.06,2500,300,200
    from unnest(array[ride1,ride2,ride3]) as fixtures(id);
  perform set_config('request.jwt.claim.sub',r::text,true);
  v := public.deligo_rider_close_test_ride(ride1,'change_of_plan',false);
  if v is distinct from 'test_cancelled' then raise exception 'Waiting cancellation: %',v; end if;
  if public.deligo_rider_close_test_ride(ride1,'other',false) is distinct from 'test_cancelled'
    then raise exception 'Cancellation retry failed'; end if;
  perform set_config('request.jwt.claim.sub',d::text,true);
  if public.deligo_rider_close_test_ride(ride2,'other',false) is distinct from 'not_approved'
    then raise exception 'Driver should not use rider cancellation'; end if;
  if public.deligo_driver_accept(ride1) is distinct from 'unavailable'
    then raise exception 'Cancelled ride accepted'; end if;
  if public.deligo_driver_accept(ride2) is distinct from 'accepted' then raise exception 'Accept failed'; end if;
  select id into a from public.driver_test_assignments where ride_id=ride2 and driver_id=d and status='test_accepted';
  if public.deligo_driver_close_test_ride(ride2,gen_random_uuid(),'other',false) is distinct from 'unavailable'
    then raise exception 'Wrong assignment accepted'; end if;
  j := public.deligo_driver_simulate_location(ride2,10);
  if not exists (select 1 from public.driver_test_locations where assignment_id=a)
    then raise exception 'Simulation setup failed: %',j; end if;
  if public.deligo_driver_close_test_ride(ride2,a,'pickup',false) is distinct from 'released'
    then raise exception 'Release failed'; end if;
  if exists (select 1 from public.driver_test_locations where assignment_id=a) then raise exception 'Simulation remained'; end if;
  if public.deligo_driver_accept(ride2) is distinct from 'accepted' then raise exception 'Reaccept failed'; end if;
  select id into b from public.driver_test_assignments where ride_id=ride2 and driver_id=d and status='test_accepted';
  if b is null or b=a then raise exception 'Expected new assignment'; end if;
  if public.deligo_driver_close_test_ride(ride2,a,'pickup',false) is distinct from 'released'
    then raise exception 'Old release replay mismatch'; end if;
  if public.deligo_driver_advance(ride2,'test_arrived') is distinct from 'stage_updated'
    then raise exception 'Arrival failed'; end if;
  if public.deligo_driver_advance(ride2,'test_in_progress') is distinct from 'stage_updated'
    then raise exception 'Start failed'; end if;
  perform set_config('request.jwt.claim.sub',r::text,true);
  if public.deligo_rider_close_test_ride(ride2,'other',false) is distinct from 'stage_changed'
    then raise exception 'Stale cancel ended started ride'; end if;
  perform set_config('request.jwt.claim.sub',d::text,true);
  if public.deligo_driver_close_test_ride(ride2,b,'vehicle',true) is distinct from 'test_ended_early'
    then raise exception 'Early end failed'; end if;
  if public.deligo_driver_accept(ride3) is distinct from 'accepted' then raise exception 'Driver slot not freed'; end if;
  select id into a from public.driver_test_assignments where ride_id=ride3 and driver_id=d and status='test_accepted';
  j := public.deligo_driver_start_device_share(ride3);
  if j->>'result' is distinct from 'started' then raise exception 'Lease setup failed'; end if;
  j := public.deligo_driver_publish_device_location(ride3,(j->>'share_token')::uuid,36.75,3.05,20);
  if j->>'result' is distinct from 'published' then raise exception 'Device sample failed'; end if;
  perform set_config('request.jwt.claim.sub',r::text,true);
  if public.deligo_rider_close_test_ride(ride3,'waiting',false) is distinct from 'test_cancelled'
    then raise exception 'Assigned cancellation failed'; end if;
  if exists (select 1 from public.driver_test_locations where assignment_id=a)
    or exists (select 1 from public.driver_test_device_shares where assignment_id=a)
    then raise exception 'Device tracking remained'; end if;
  if public.deligo_rider_test_tracking(ride3)->>'available' is distinct from 'false'
    then raise exception 'Cancelled tracking still available'; end if;
  j:=public.deligo_rider_test_history();
  if not exists (select 1 from jsonb_array_elements(j) e where e->>'id'=ride3::text and e->>'dispatch_status'='test_cancelled')
    then raise exception 'Missing cancelled ride history'; end if;
  perform set_config('request.jwt.claim.sub',d::text,true);
  j:=public.deligo_driver_snapshot();
  if exists (select 1 from jsonb_array_elements(j->'offers') e where e->>'id' in (ride1::text,ride2::text,ride3::text))
    then raise exception 'Closed ride in offers'; end if;
  if not exists (select 1 from jsonb_array_elements(j->'history') e where e->>'id'=ride3::text and e->>'dispatch_status'='test_cancelled')
    then raise exception 'Driver missing cancelled ride history'; end if;
end;
$$;
rollback;
select 'cancellation_checks_ok' as verification;
