-- Optional transactional regression test, run only in Deligo-Dev after 0014.
-- Uses fictional parcel/ride rows and existing approved dev accounts; rolls back.
begin;
do $$
declare v_rider uuid;v_driver uuid;v_admin uuid;v_request uuid;v_cancel uuid;
  v_own uuid;v_other uuid;v_count integer;v_before integer;
begin
  if has_table_privilege('authenticated','public.deligo_test_notifications','INSERT')
    or has_table_privilege('authenticated','public.deligo_test_notifications','UPDATE')
    or has_table_privilege('anon','public.deligo_test_notifications','SELECT')
    or has_function_privilege('authenticated','public.deligo_emit_test_notice(uuid,text,text,text,text,uuid)','EXECUTE')
    or has_function_privilege('anon','public.deligo_mark_test_notifications_read(text,uuid[])','EXECUTE')
    then raise exception 'Unsafe notification grants';end if;
  select r.rider_id into v_rider from public.ride_test_access r join auth.users u on u.id=r.rider_id
    where r.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.driver_test_access d where d.driver_id=r.rider_id)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=r.rider_id) limit 1;
  select d.driver_id into v_driver from public.driver_test_access d join auth.users u on u.id=d.driver_id
    where d.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=d.driver_id)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=d.driver_id)
      and not exists(select 1 from public.driver_test_assignments x where x.driver_id=d.driver_id
        and x.status in ('test_accepted','test_arrived','test_in_progress')) limit 1;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
      and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id) limit 1;
  if v_rider is null or v_driver is null or v_admin is null
    then raise exception 'Need separate approved rider, admin, and free driver for checks';end if;
  update public.driver_test_access set available=true where driver_id=v_driver;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,
    distance_m,duration_s,fare_dzd,service_kind,parcel_size,recipient_alias,recipient_demo_phone)
    values(v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1,'parcel','medium','Demo','0000000001')
    returning id into v_request;
  select id into v_own from public.deligo_test_notifications where recipient_id=v_rider
    and recipient_role='rider' and request_id=v_request and event_type='request_saved';
  select id into v_other from public.deligo_test_notifications where recipient_id=v_driver
    and recipient_role='driver' and request_id=v_request and event_type='new_offer';
  if v_own is null or v_other is null then raise exception 'Creation notices missing';end if;
  if public.deligo_can_read_test_notification(v_driver,'driver','new_offer') then raise exception 'Cross-account read allowed';end if;
  if public.deligo_mark_test_notifications_read('rider',array[v_other])<>0 then raise exception 'Cross-account write allowed';end if;
  if public.deligo_mark_test_notifications_read('driver',array[v_own])<>0 then raise exception 'Cross-role write allowed';end if;
  if public.deligo_mark_test_notifications_read('rider',array[v_own])<>1 then raise exception 'Own mark-read failed';end if;
  if public.deligo_mark_test_notifications_read('rider',array[v_own])<>0 then raise exception 'Mark-read retry changed data';end if;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_driver_accept(v_request) is distinct from 'accepted' then raise exception 'Accept failed';end if;
  if public.deligo_driver_accept(v_request) is distinct from 'accepted' then raise exception 'Accept retry failed';end if;
  if public.deligo_driver_advance(v_request,'test_arrived') is distinct from 'stage_updated' then raise exception 'Arrival failed';end if;
  if public.deligo_driver_advance(v_request,'test_in_progress') is distinct from 'stage_updated' then raise exception 'Collection failed';end if;
  if public.deligo_driver_advance(v_request,'test_completed') is distinct from 'stage_updated' then raise exception 'Delivery failed';end if;
  if public.deligo_driver_advance(v_request,'test_completed') is distinct from 'stage_updated' then raise exception 'Retry failed';end if;
  select count(*) into v_count from public.deligo_test_notifications where request_id=v_request
    and recipient_id=v_rider and event_type in ('accepted','arrived','in_progress','completed');
  if v_count<>4 then raise exception 'Missing or duplicate lifecycle notices: %',v_count;end if;
  if not exists(select 1 from public.deligo_test_notifications where request_id=v_request
    and recipient_id=v_driver and event_type='completed' and service_kind='parcel')
    then raise exception 'Driver delivery notice missing';end if;

  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,distance_m,duration_s,fare_dzd)
    values(v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1) returning id into v_cancel;
  perform set_config('request.jwt.claim.sub',v_driver::text,true);
  if public.deligo_driver_accept(v_cancel) is distinct from 'accepted' then raise exception 'Second accept failed';end if;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  if public.deligo_rider_close_test_ride(v_cancel,'other',false) is distinct from 'test_cancelled' then raise exception 'Cancel failed';end if;
  if public.deligo_rider_close_test_ride(v_cancel,'other',false) is distinct from 'test_cancelled' then raise exception 'Cancel retry failed';end if;
  select count(*) into v_count from public.deligo_test_notifications where request_id=v_cancel and event_type='cancelled';
  if v_count<>2 then raise exception 'Cancel event should occur once for each party';end if;

  -- Exercise the audit-trigger path without changing a real user's approval.
  select count(*) into v_before from public.deligo_test_notifications
    where recipient_id=v_driver and event_type='account_approved';
  insert into public.admin_test_audit(admin_id,target_id,target_role,action) values(v_admin,v_driver,'driver','approved');
  select count(*) into v_count from public.deligo_test_notifications where recipient_id=v_driver and event_type='account_approved';
  if v_count<>v_before+1 then raise exception 'Approval notice missing';end if;

  perform set_config('deligo.check_rider',v_rider::text,true);
  perform set_config('deligo.check_driver',v_driver::text,true);
  perform set_config('deligo.check_notice',v_own::text,true);
end;
$$;
-- Exercise actual RLS as authenticated client rather than only the helper.
set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('deligo.check_rider'),true);
do $$
begin
  if not exists(select 1 from public.deligo_test_notifications where id=current_setting('deligo.check_notice')::uuid and read_at is not null)
    then raise exception 'Owner cannot read persisted notice';end if;
  if exists(select 1 from public.deligo_test_notifications where recipient_id<>auth.uid())
    then raise exception 'RLS exposed another account';end if;
  if exists(select 1 from public.deligo_test_notifications where recipient_role<>'rider')
    then raise exception 'RLS exposed another role';end if;
end;
$$;
reset role;
rollback;
select 'notification_checks_ok' as verification;
