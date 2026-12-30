-- Optional dev-only regression checks. Always rolls back. Needs an approved admin and rider.
begin;
do $$
declare
  v_admin uuid;v_rider uuid;v_driver uuid;
  v_ride_price public.test_ride_pricing_versions%rowtype;
  v_parcel_price public.test_ride_pricing_versions%rowtype;
  a public.ride_requests%rowtype;b public.ride_requests%rowtype;
  v_new_base integer;v_expected integer;v_snapshot jsonb;
begin
  if has_table_privilege('authenticated','public.ride_requests','INSERT')
    or has_table_privilege('anon','public.ride_requests','INSERT')
    or has_table_privilege('authenticated','public.test_parcel_pricing_current','UPDATE')
    or has_function_privilege('anon','public.deligo_admin_set_parcel_pricing(uuid,integer,integer,integer,integer)','EXECUTE')
    then raise exception 'Unsafe parcel permissions'; end if;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
      and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id) limit 1;
  select a.rider_id into v_rider from public.ride_test_access a join auth.users u on u.id=a.rider_id
    where a.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.admin_test_access r where r.admin_id=a.rider_id)
      and not exists(select 1 from public.driver_test_access d where d.driver_id=a.rider_id) limit 1;
  if v_admin is null or v_rider is null then raise exception 'Separate approved admin and rider required'; end if;
  select p.* into v_ride_price from public.test_ride_pricing_current c join public.test_ride_pricing_versions p on p.id=c.version_id where singleton;
  select p.* into v_parcel_price from public.test_parcel_pricing_current c join public.test_ride_pricing_versions p on p.id=c.version_id where singleton;
  if v_ride_price.service_kind<>'ride' or v_parcel_price.service_kind<>'parcel' then raise exception 'Wrong tariff pointer'; end if;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  if public.deligo_rider_parcel_pricing()->>'id' is distinct from v_parcel_price.id::text
    then raise exception 'Rider parcel preview unavailable'; end if;
  if public.deligo_admin_set_parcel_pricing(v_parcel_price.id,150,30,200,10) is distinct from 'not_approved'
    then raise exception 'Rider changed parcel tariff'; end if;
  if public.deligo_admin_parcel_pricing_snapshot()->>'approved' is distinct from 'false'
    then raise exception 'Rider saw admin pricing'; end if;
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,
    distance_m,duration_s,fare_dzd,service_kind,parcel_size,recipient_alias,recipient_demo_phone)
    values(v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1,'parcel','medium','Demo','0000000001')
    returning * into a;
  v_expected:=greatest(v_parcel_price.minimum_dzd,v_parcel_price.base_dzd+10*v_parcel_price.per_km_dzd)+100;
  if a.fare_dzd<>v_expected or a.pricing_version_id is distinct from v_parcel_price.id
    or a.driver_net_dzd+a.commission_dzd<>a.fare_dzd
    or a.commission_dzd<>round(a.fare_dzd::numeric*v_parcel_price.commission_pct/100)::integer
    then raise exception 'Parcel pricing failed'; end if;
  if not exists(select 1 from jsonb_array_elements(public.deligo_rider_test_history()) j where j->>'id'=a.id::text and j->>'service_kind'='parcel')
    then raise exception 'Parcel history missing'; end if;
  insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,distance_m,duration_s,fare_dzd)
    values(v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1) returning * into b;
  if b.service_kind<>'ride' or b.pricing_version_id is distinct from v_ride_price.id or
    b.fare_dzd<>greatest(v_ride_price.minimum_dzd,v_ride_price.base_dzd+10*v_ride_price.per_km_dzd)
    then raise exception 'Ride compatibility failed'; end if;
  begin
    insert into public.ride_requests(rider_id,client_request_id,pickup_lat,pickup_lon,destination_lat,destination_lon,distance_m,duration_s,
      fare_dzd,service_kind,parcel_size,recipient_alias,recipient_demo_phone)
      values(v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1,'parcel','small','Demo','0555555555');
    raise exception 'Non-demo phone accepted';
  exception when check_violation then null;
  end;
  begin
    update public.ride_requests set parcel_size='large' where id=a.id;
    raise exception 'Parcel metadata changed';
  exception when raise_exception then
    if sqlerrm<>'Saved test service is immutable' then raise;end if;
  end;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  v_new_base:=case when v_parcel_price.base_dzd=160 then 170 else 160 end;
  if public.deligo_admin_set_parcel_pricing(v_parcel_price.id,v_new_base,30,200,10) is distinct from 'updated'
    then raise exception 'Admin parcel tariff update failed'; end if;
  if public.deligo_admin_set_parcel_pricing(v_parcel_price.id,180,30,200,10) is distinct from 'version_changed'
    then raise exception 'Stale parcel tariff accepted'; end if;
  if public.deligo_admin_pricing_snapshot()->'current'->>'id' is distinct from v_ride_price.id::text
    then raise exception 'Ride tariff changed with parcel tariff'; end if;
  if not exists(select 1 from public.ride_requests where id=a.id and fare_dzd=a.fare_dzd and pricing_version_id=a.pricing_version_id)
    then raise exception 'Existing parcel price changed'; end if;
  if not exists(select 1 from jsonb_array_elements(public.deligo_admin_test_snapshot()->'rides') j where j->>'id'=a.id::text and j->>'service_kind'='parcel')
    then raise exception 'Admin parcel missing'; end if;
  -- Optional shared dispatch checks if a free enabled driver exists.
  select d.driver_id into v_driver from public.driver_test_access d join auth.users u on u.id=d.driver_id
    where d.enabled and d.available and u.email_confirmed_at is not null
      and not exists(select 1 from public.driver_test_assignments x where x.driver_id=d.driver_id
        and x.status in ('test_accepted','test_arrived','test_in_progress')) limit 1;
  if v_driver is not null then
    perform set_config('request.jwt.claim.sub',v_driver::text,true);
    v_snapshot:=public.deligo_driver_snapshot();
    if exists(select 1 from jsonb_array_elements(v_snapshot->'offers') j where j ? 'recipient_alias' or j ? 'recipient_demo_phone')
      then raise exception 'Receiver data leaked into offers';end if;
    if public.deligo_driver_accept(a.id) is distinct from 'accepted'
      then raise exception 'Parcel accept failed';end if;
    if public.deligo_driver_accept(b.id) is distinct from 'has_active'
      then raise exception 'Driver accepted two different services';end if;
    v_snapshot:=public.deligo_driver_snapshot();
    if v_snapshot->'active'->>'recipient_alias' is distinct from 'Demo'
      then raise exception 'Assigned delivery details missing';end if;
    if public.deligo_driver_advance(a.id,'test_arrived') is distinct from 'stage_updated'
      then raise exception 'Parcel arrival failed';end if;
    if public.deligo_driver_advance(a.id,'test_in_progress') is distinct from 'stage_updated'
      then raise exception 'Parcel collection failed';end if;
    if public.deligo_driver_advance(a.id,'test_completed') is distinct from 'stage_updated'
      then raise exception 'Parcel delivery failed';end if;
    v_snapshot:=public.deligo_driver_snapshot();
    if v_snapshot->'active' is distinct from 'null'::jsonb
      or v_snapshot->'last_completed' ? 'recipient_demo_phone'
      then raise exception 'Parcel completion/privacy failed';end if;
  end if;
end;
$$;
rollback;
select 'parcel_checks_ok' as verification;
