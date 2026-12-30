-- Optional DEV integration test. Stop apps, use approved distinct admin/rider.
-- All fixture requests and new tariffs are rolled back.
begin;
do $$
declare
  v_admin uuid;
  v_rider uuid;
  v_old public.test_ride_pricing_versions%rowtype;
  v_new public.test_ride_pricing_versions%rowtype;
  a public.ride_requests%rowtype;
  b public.ride_requests%rowtype;
  v_a uuid:=gen_random_uuid();
  v_b uuid:=gen_random_uuid();
  v_base integer;
  v_expected integer;
begin
  if has_table_privilege('authenticated','public.test_ride_pricing_versions','UPDATE')
     or has_table_privilege('authenticated','public.test_ride_pricing_versions','INSERT')
     or has_table_privilege('authenticated','public.test_ride_pricing_current','UPDATE')
     or has_function_privilege('anon','public.deligo_admin_set_test_pricing(uuid,integer,integer,integer,integer)','EXECUTE')
    then raise exception 'Unsafe tariff permissions'; end if;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id
  where a.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.ride_test_access x where x.rider_id=a.admin_id)
    and not exists(select 1 from public.driver_test_access x where x.driver_id=a.admin_id)
  limit 1;
  select r.rider_id into v_rider from public.ride_test_access r join auth.users u on u.id=r.rider_id
  where r.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.driver_test_access d where d.driver_id=r.rider_id)
    and not exists(select 1 from public.admin_test_access a where a.admin_id=r.rider_id)
  limit 1;
  if v_admin is null or v_rider is null then raise exception 'Separate approved admin/rider required'; end if;
  select v.* into v_old from public.test_ride_pricing_current c join public.test_ride_pricing_versions v on v.id=c.version_id where c.singleton;
  perform set_config('request.jwt.claim.sub',v_rider::text,true);
  if public.deligo_rider_test_pricing()->>'approved' is distinct from 'true' then raise exception 'Rider preview unavailable'; end if;
  if public.deligo_admin_pricing_snapshot() is distinct from '{"approved":false}'::jsonb
    then raise exception 'Rider saw admin pricing data'; end if;
  if public.deligo_admin_set_test_pricing(v_old.id,120,50,200,12) is distinct from 'not_approved'
    then raise exception 'Rider changed tariff'; end if;
  -- Deliberately wrong incoming fare/split: trigger must ignore them.
  insert into public.ride_requests(id,rider_id,client_request_id,pickup_lat,pickup_lon,
    destination_lat,destination_lon,distance_m,duration_s,fare_dzd,commission_dzd,driver_net_dzd)
    values(v_a,v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1,0,1)
    returning * into a;
  v_expected:=greatest(v_old.minimum_dzd,v_old.base_dzd+v_old.per_km_dzd*10);
  if a.fare_dzd<>v_expected or a.pricing_version_id is distinct from v_old.id
    or a.commission_dzd<>round(v_expected::numeric*v_old.commission_pct/100)::integer
    or a.driver_net_dzd<>a.fare_dzd-a.commission_dzd
    then raise exception 'Server price snapshot incorrect'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  v_base:=case when v_old.base_dzd=120 then 130 else 120 end;
  if public.deligo_admin_set_test_pricing(v_old.id,v_base,50,200,12) is distinct from 'updated'
    then raise exception 'Admin tariff update failed'; end if;
  if public.deligo_admin_set_test_pricing(v_old.id,150,60,200,10) is distinct from 'version_changed'
    then raise exception 'Stale admin change accepted'; end if;
  select v.* into v_new from public.test_ride_pricing_current c join public.test_ride_pricing_versions v on v.id=c.version_id where c.singleton;
  if v_new.id=v_old.id or v_new.base_dzd<>v_base then raise exception 'Version not advanced'; end if;
  if public.deligo_admin_set_test_pricing(v_new.id,v_base,50,200,31) is distinct from 'invalid_values'
    then raise exception 'Invalid commission accepted'; end if;
  insert into public.ride_requests(id,rider_id,client_request_id,pickup_lat,pickup_lon,
    destination_lat,destination_lon,distance_m,duration_s,fare_dzd)
    values(v_b,v_rider,gen_random_uuid(),36.75,3.05,36.76,3.06,10000,600,1)
    returning * into b;
  if b.fare_dzd<>v_base+500 or b.pricing_version_id is distinct from v_new.id
     or b.commission_dzd<>round(b.fare_dzd::numeric*12/100)::integer
     or b.driver_net_dzd<>b.fare_dzd-b.commission_dzd
    then raise exception 'New tariff not applied'; end if;
  if not exists(select 1 from public.ride_requests r where r.id=v_a
      and r.fare_dzd=a.fare_dzd and r.pricing_version_id=a.pricing_version_id
      and r.commission_dzd=a.commission_dzd and r.driver_net_dzd=a.driver_net_dzd)
    then raise exception 'Existing fare changed after tariff update'; end if;
  begin
    update public.ride_requests set fare_dzd=fare_dzd+1 where id=v_a;
    raise exception 'Unexpected price mutation';
  exception when raise_exception then
    if sqlerrm<>'Saved test pricing is immutable' then raise; end if;
  end;
end;
$$;
rollback;
select 'pricing_checks_ok' as verification;
