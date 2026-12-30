-- Deligo DEV only. Requires migrations 0001..0014.
-- Starts OFF: admin enables after driver APK/admin update; existing rides preserved.
begin;
create table if not exists public.deligo_test_dispatch_config (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false,
  initial_km integer not null default 3 check(initial_km between 1 and 10),
  max_km integer not null default 12 check(max_km between 1 and 30),
  expand_seconds integer not null default 30 check(expand_seconds between 15 and 120),
  revision uuid not null default gen_random_uuid(),
  check(max_km>=initial_km)
);
insert into public.deligo_test_dispatch_config(singleton) values(true) on conflict do nothing;
alter table public.deligo_test_dispatch_config enable row level security;
revoke all on public.deligo_test_dispatch_config from public, anon, authenticated;

-- Only the most recent APPROXIMATE position per driver. No history or public reads.
-- Expired rows are ignored; stopped/accepted/unavailable rows are deleted.
create table if not exists public.deligo_test_driver_presence (
  driver_id uuid primary key references public.driver_test_access(driver_id) on delete cascade,
  share_token uuid not null,
  latitude double precision not null check(latitude between 18 and 38),
  longitude double precision not null check(longitude between -9 and 13),
  updated_at timestamptz not null,
  valid_until timestamptz not null
);
alter table public.deligo_test_driver_presence enable row level security;
revoke all on public.deligo_test_driver_presence from public, anon, authenticated;

-- Internal calculation: straight-line distance; no map API calls.
create or replace function public.deligo_test_distance_m(
  p_lat1 double precision,p_lon1 double precision,p_lat2 double precision,p_lon2 double precision)
returns double precision language sql immutable strict set search_path=''
as $$
  select 12742000.0 * asin(sqrt(least(1.0,greatest(0.0,
    power(sin(radians(p_lat2-p_lat1)/2),2)
    +cos(radians(p_lat1))*cos(radians(p_lat2))*power(sin(radians(p_lon2-p_lon1)/2),2)))));
$$;
create or replace function public.deligo_test_search_radius_m(
  p_created timestamptz,p_now timestamptz,p_initial integer,p_max integer,p_step integer)
returns integer language sql immutable strict set search_path=''
as $$
  select 1000*case
    when p_now-p_created >= make_interval(secs=>p_step*2) then p_max
    when p_now-p_created >= make_interval(secs=>p_step) then least(p_initial*2,p_max)
    else p_initial end;
$$;
-- Admin may only see aggregate availability, never driver coordinates or tokens.
create or replace function public.deligo_admin_dispatch_settings()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare c public.deligo_test_dispatch_config%rowtype; n integer;
begin
  if not public.deligo_is_test_admin() then return '{"approved":false}'::jsonb; end if;
  select * into strict c from public.deligo_test_dispatch_config where singleton;
  select count(*) into n from public.deligo_test_driver_presence p
    join public.driver_test_access d on d.driver_id=p.driver_id and d.enabled and d.available
    join auth.users u on u.id=d.driver_id and u.email_confirmed_at is not null
    where p.valid_until>clock_timestamp()
      and not exists(select 1 from public.ride_test_access r where r.rider_id=d.driver_id)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=d.driver_id)
      and not exists(select 1 from public.driver_test_assignments a where a.driver_id=d.driver_id
        and a.status in ('test_accepted','test_arrived','test_in_progress'));
  -- Opportunistic deletion of expired rows. No scheduled service required.
  delete from public.deligo_test_driver_presence where valid_until<=clock_timestamp();
  return jsonb_build_object('approved',true,'enabled',c.enabled,'initial_km',c.initial_km,
    'max_km',c.max_km,'expand_seconds',c.expand_seconds,'revision',c.revision,'fresh_drivers',n);
end;
$$;
create or replace function public.deligo_admin_set_dispatch(
  p_revision uuid,p_enabled boolean,p_initial integer,p_max integer,p_expand integer)
returns text language plpgsql security definer set search_path=''
as $$
begin
  if not public.deligo_is_test_admin() then return 'not_approved'; end if;
  if p_revision is null or p_enabled is null or p_initial is null or p_max is null or p_expand is null
    or p_initial not between 1 and 10 or p_max not between p_initial and 30
    or p_expand not between 15 and 120 then return 'invalid_values'; end if;
  update public.deligo_test_dispatch_config
    set enabled=p_enabled,initial_km=p_initial,max_km=p_max,expand_seconds=p_expand,revision=gen_random_uuid()
    where singleton and revision=p_revision;
  if not found then return 'version_changed'; end if;
  if not p_enabled then delete from public.deligo_test_driver_presence; end if;
  return 'updated';
end;
$$;

-- One consented foreground session. Driver row lock serializes availability/
-- acceptance and location writes. Config share lock serializes disabling.
-- Caller supplies the latest device reading, never another driver's ID.
create or replace function public.deligo_driver_dispatch_position(
  p_token uuid,p_lat double precision,p_lon double precision,p_accuracy double precision)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_driver uuid:=auth.uid(); v_available boolean; v_enabled boolean;
  v_time timestamptz; v_old public.deligo_test_driver_presence%rowtype; v_token uuid;
begin
  if p_lat is null or p_lon is null or p_accuracy is null
    or p_lat not between 18 and 38 or p_lon not between -9 and 13
    or p_accuracy not between 0 and 1000 then return '{"result":"invalid_location"}'::jsonb; end if;
  select d.available into v_available from public.driver_test_access d
    join auth.users u on u.id=d.driver_id
    where d.driver_id=v_driver and d.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=v_driver)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=v_driver)
    for update of d;
  if not found then return '{"result":"not_approved"}'::jsonb; end if;
  if not v_available then return '{"result":"not_available"}'::jsonb; end if;
  if exists(select 1 from public.driver_test_assignments a where a.driver_id=v_driver
    and a.status in ('test_accepted','test_arrived','test_in_progress'))
    then return '{"result":"has_active"}'::jsonb; end if;
  select enabled into strict v_enabled from public.deligo_test_dispatch_config where singleton for share;
  if not v_enabled then return '{"result":"disabled"}'::jsonb; end if;
  select * into v_old from public.deligo_test_driver_presence where driver_id=v_driver for update;
  v_time:=clock_timestamp();
  if p_token is not null and (v_old.share_token is distinct from p_token
      or v_old.valid_until is null or v_old.valid_until<=v_time) then
    return '{"result":"expired"}'::jsonb;
  end if;
  if v_old.updated_at is not null and v_time-v_old.updated_at < interval '5 seconds'
    then return '{"result":"too_fast"}'::jsonb; end if;
  v_token:=coalesce(p_token,gen_random_uuid());
  insert into public.deligo_test_driver_presence(driver_id,share_token,latitude,longitude,updated_at,valid_until)
    values(v_driver,v_token,round(p_lat::numeric,3)::double precision,
      round(p_lon::numeric,3)::double precision,v_time,v_time+interval '75 seconds')
    on conflict(driver_id) do update set share_token=excluded.share_token,latitude=excluded.latitude,
      longitude=excluded.longitude,updated_at=excluded.updated_at,valid_until=excluded.valid_until;
  return jsonb_build_object('result','published','share_token',v_token);
end;
$$;
create or replace function public.deligo_driver_dispatch_stop(p_token uuid)
returns text language plpgsql security definer set search_path=''
as $$
begin
  if auth.uid() is null or p_token is null then return 'invalid_request'; end if;
  -- Exact token prevents a delayed old tab from stopping a newer session.
  delete from public.deligo_test_driver_presence where driver_id=auth.uid() and share_token=p_token;
  return 'stopped';
end;
$$;
create or replace function public.deligo_clear_presence_when_unavailable()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if not new.enabled or not new.available then
    delete from public.deligo_test_driver_presence where driver_id=new.driver_id;
  end if;
  return new;
end;
$$;
drop trigger if exists deligo_clear_presence on public.driver_test_access;
create trigger deligo_clear_presence after update of enabled,available on public.driver_test_access
  for each row execute function public.deligo_clear_presence_when_unavailable();

-- The legacy new-offer broadcast is suppressed in nearby mode; matched offers
-- are notified during the driver's periodic snapshot, including later expansions.
create or replace function public.deligo_notify_test_offer(p_request uuid,p_key text,p_exclude uuid)
returns void language sql security definer set search_path=''
as $$
  insert into public.deligo_test_notifications(recipient_id,recipient_role,event_key,event_type,service_kind,request_id)
  select d.driver_id,'driver',p_key,'new_offer',r.service_kind,r.id
    from public.ride_requests r
    join public.ride_test_access allowed on allowed.rider_id=r.rider_id and allowed.enabled
    cross join public.driver_test_access d
    join auth.users u on u.id=d.driver_id
    where not (select enabled from public.deligo_test_dispatch_config where singleton)
      and r.id=p_request and r.is_test and r.status='test_requested' and r.close_status is null
      and d.enabled and d.available and u.email_confirmed_at is not null and d.driver_id<>r.rider_id
      and (p_exclude is null or d.driver_id<>p_exclude)
      and not exists(select 1 from public.ride_test_access x where x.rider_id=d.driver_id)
      and not exists(select 1 from public.admin_test_access x where x.admin_id=d.driver_id)
      and not exists(select 1 from public.driver_test_assignments a where a.driver_id=d.driver_id
        and a.status in ('test_accepted','test_arrived','test_in_progress'))
      and not exists(select 1 from public.driver_test_assignments a where a.ride_id=r.id
        and a.status in ('test_accepted','test_arrived','test_in_progress','test_completed','test_cancelled','test_ended_early'))
    on conflict(recipient_id,recipient_role,event_key) do nothing;
$$;
revoke all on function public.deligo_notify_test_offer(uuid,text,uuid) from public,anon,authenticated;


create or replace function public.deligo_driver_accept(p_ride_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_available boolean;
  v_existing uuid;
  v_inserted uuid;
  c public.deligo_test_dispatch_config%rowtype;
  p public.deligo_test_driver_presence%rowtype;
  v_ride public.ride_requests%rowtype;
begin
  if p_ride_id is null then return 'invalid_request'; end if;
  -- Serialize accept / release / availability changes for the same driver.
  select d.available into v_available
  from public.driver_test_access d
  join auth.users u on u.id = d.driver_id
  where d.driver_id = v_driver and d.enabled
    and u.email_confirmed_at is not null
    and not exists (select 1 from public.ride_test_access r
      where r.rider_id = v_driver)
    and not exists(select 1 from public.admin_test_access x where x.admin_id=v_driver)
  for update of d;
  if not found then return 'not_approved'; end if;

  select a.ride_id into v_existing from public.driver_test_assignments a
  where a.driver_id = v_driver and a.status in ('test_accepted', 'test_arrived', 'test_in_progress');
  if found then
    if v_existing = p_ride_id then return 'accepted'; end if;
    return 'has_active';
  end if;
  if not v_available then return 'not_available'; end if;

  -- Serialize new assignments with rider cancellation on the request row.
  select r.* into v_ride from public.ride_requests r
  where r.id = p_ride_id and r.is_test and r.status = 'test_requested'
    and r.close_status is null and r.rider_id <> v_driver
  for update;
  if not found then return 'unavailable'; end if;

  -- Same server-side proximity rule as snapshot, under the driver/request locks.
  select * into strict c from public.deligo_test_dispatch_config where singleton for share;
  if c.enabled then
    select * into p from public.deligo_test_driver_presence
      where driver_id=v_driver and valid_until>clock_timestamp() for update;
    if not found then return 'location_required'; end if;
    if public.deligo_test_distance_m(p.latitude,p.longitude,v_ride.pickup_lat,v_ride.pickup_lon)
      > public.deligo_test_search_radius_m(v_ride.created_at,clock_timestamp(),c.initial_km,c.max_km,c.expand_seconds)
      then return 'out_of_range'; end if;
  end if;

  -- Only valid development rides from approved, different rider accounts.
  -- The unique partial indexes close the concurrency race, including retries.
  insert into public.driver_test_assignments (ride_id, driver_id)
  select r.id, v_driver from public.ride_requests r
  where r.id = p_ride_id and r.is_test and r.status = 'test_requested'
    and r.close_status is null and r.rider_id <> v_driver
    and exists (select 1 from public.ride_test_access a
      where a.rider_id = r.rider_id and a.enabled)
    and not exists (select 1 from public.driver_test_assignments prior
      where prior.ride_id = r.id and prior.status in ('test_completed','test_cancelled','test_ended_early'))
  on conflict do nothing
  returning id into v_inserted;
  if v_inserted is null then return 'unavailable'; end if;
  delete from public.deligo_test_driver_presence where driver_id=v_driver;
  return 'accepted';
end;
$$;


create or replace function public.deligo_driver_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_available boolean;
  v_active jsonb;
  v_completed jsonb;
  v_history jsonb := '[]'::jsonb;
  v_offers jsonb := '[]'::jsonb;
  c public.deligo_test_dispatch_config%rowtype;
  p public.deligo_test_driver_presence%rowtype;
  v_now timestamptz;
  v_ready boolean:=false;
begin
  select d.available into v_available
  from public.driver_test_access d
  join auth.users u on u.id = d.driver_id
  where d.driver_id = v_driver and d.enabled
    and u.email_confirmed_at is not null
    and not exists (
      select 1 from public.ride_test_access r
      where r.rider_id = v_driver
    ) and not exists(select 1 from public.admin_test_access x where x.admin_id=v_driver);
  if not found then
    return jsonb_build_object('approved', false, 'available', false,
      'active', null, 'last_completed', null, 'offers', '[]'::jsonb);
  end if;

  select jsonb_build_object(
    'id', r.id, 'service_kind',r.service_kind,'parcel_size',r.parcel_size, 'distance_m', r.distance_m, 'duration_s', r.duration_s,
    'fare_dzd', r.fare_dzd, 'commission_dzd', r.commission_dzd, 'driver_net_dzd', r.driver_net_dzd, 'currency', r.currency, 'created_at', r.created_at,
    'pickup_lat', r.pickup_lat, 'pickup_lon', r.pickup_lon,
    'destination_lat', r.destination_lat, 'destination_lon', r.destination_lon,
    'recipient_alias',r.recipient_alias,'recipient_demo_phone',r.recipient_demo_phone, 'assigned_at', a.assigned_at, 'assignment_id', a.id, 'dispatch_status', a.status
  ) into v_active
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
    and r.is_test and r.status = 'test_requested' and r.close_status is null;

  -- A completed summary has no coordinates and cannot be accepted again.
  select jsonb_build_object(
    'id', r.id, 'service_kind',r.service_kind,'parcel_size',r.parcel_size, 'distance_m', r.distance_m, 'duration_s', r.duration_s,
    'fare_dzd', r.fare_dzd, 'commission_dzd', r.commission_dzd, 'driver_net_dzd', r.driver_net_dzd, 'currency', r.currency, 'created_at', r.created_at,
    'dispatch_status', a.status
  ) into v_completed
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status = 'test_completed'
    and r.is_test and r.status = 'test_requested'
  order by a.completed_at desc, a.id
  limit 1;

  -- Last 20 terminal assignments of this driver; no endpoints or rider identity.
  select coalesce(jsonb_agg(to_jsonb(q) order by q.finished_at desc, q.assignment_id), '[]'::jsonb)
    into v_history from (
      select r.id, r.service_kind,r.parcel_size,r.distance_m, r.duration_s, r.fare_dzd, r.commission_dzd, r.driver_net_dzd, r.currency, r.created_at,
        a.id as assignment_id, a.status as dispatch_status, a.closed_by, a.close_reason,
        coalesce(a.closed_at,a.completed_at,a.released_at) as finished_at
      from public.driver_test_assignments a
      join public.ride_requests r on r.id = a.ride_id
      where a.driver_id = v_driver and r.is_test
        and a.status in ('test_released','test_completed','test_cancelled','test_ended_early')
      order by finished_at desc, a.id
      limit 20
    ) q;
  select * into strict c from public.deligo_test_dispatch_config where singleton;
  v_now:=clock_timestamp();
  delete from public.deligo_test_driver_presence where driver_id=v_driver and valid_until<=v_now;
  select * into p from public.deligo_test_driver_presence where driver_id=v_driver and valid_until>v_now;
  v_ready:=found and v_available and v_active is null;
  if v_available and v_active is null and (not c.enabled or v_ready) then
    -- Deliberately no customer ID, personal information, or coordinates.
    select coalesce(jsonb_agg(to_jsonb(q)-'pickup_distance_m_internal' order by q.pickup_distance_m_internal nulls last,q.created_at desc,q.id), '[]'::jsonb)
    into v_offers
    from (
      select r.id, r.service_kind,r.parcel_size,r.distance_m, r.duration_s, r.fare_dzd, r.commission_dzd, r.driver_net_dzd, r.currency, r.created_at,
        case when c.enabled then ceil(public.deligo_test_distance_m(p.latitude,p.longitude,r.pickup_lat,r.pickup_lon)/1000)::integer end as pickup_distance_km,
        case when c.enabled then public.deligo_test_distance_m(p.latitude,p.longitude,r.pickup_lat,r.pickup_lon) end as pickup_distance_m_internal
      from public.ride_requests r
      where r.is_test and r.status = 'test_requested' and r.close_status is null
        and r.rider_id <> v_driver
        and (not c.enabled or public.deligo_test_distance_m(p.latitude,p.longitude,r.pickup_lat,r.pickup_lon)
          <= public.deligo_test_search_radius_m(r.created_at,v_now,c.initial_km,c.max_km,c.expand_seconds))
        and exists (
          select 1 from public.ride_test_access allowed
          where allowed.rider_id = r.rider_id and allowed.enabled
        )
        and not exists (
          select 1 from public.driver_test_assignments a
          where a.ride_id = r.id and a.status in ('test_accepted', 'test_arrived', 'test_in_progress', 'test_completed','test_cancelled','test_ended_early')
        )
      order by pickup_distance_m_internal nulls last,
        r.created_at desc,r.id
      limit 30
    ) q;
  end if;
  if c.enabled and v_ready then
    insert into public.deligo_test_notifications(recipient_id,recipient_role,event_key,event_type,service_kind,request_id)
      select v_driver,'driver','nearby:'||(o->>'id'),'new_offer',o->>'service_kind',(o->>'id')::uuid
      from jsonb_array_elements(v_offers) as matches(o)
      on conflict(recipient_id,recipient_role,event_key) do nothing;
  end if;
  return jsonb_build_object('approved', true, 'available', v_available,
    'nearby_enabled',c.enabled,'location_ready',v_ready,'initial_km',c.initial_km,'max_km',c.max_km,'expand_seconds',c.expand_seconds,
    'active', v_active, 'last_completed', v_completed, 'history', v_history, 'offers', v_offers);
end;
$$;

-- Private helpers; only authenticated RPC entry points have execute grants.
revoke all on function public.deligo_test_distance_m(double precision,double precision,double precision,double precision) from public,anon,authenticated;
revoke all on function public.deligo_test_search_radius_m(timestamptz,timestamptz,integer,integer,integer) from public,anon,authenticated;
revoke all on function public.deligo_clear_presence_when_unavailable() from public,anon,authenticated;
revoke all on function public.deligo_admin_dispatch_settings() from public,anon,authenticated;
revoke all on function public.deligo_admin_set_dispatch(uuid,boolean,integer,integer,integer) from public,anon,authenticated;
revoke all on function public.deligo_driver_dispatch_position(uuid,double precision,double precision,double precision) from public,anon,authenticated;
revoke all on function public.deligo_driver_dispatch_stop(uuid) from public,anon,authenticated;
revoke all on function public.deligo_driver_accept(uuid) from public,anon,authenticated;
revoke all on function public.deligo_driver_snapshot() from public,anon,authenticated;
grant execute on function public.deligo_admin_dispatch_settings() to authenticated;
grant execute on function public.deligo_admin_set_dispatch(uuid,boolean,integer,integer,integer) to authenticated;
grant execute on function public.deligo_driver_dispatch_position(uuid,double precision,double precision,double precision) to authenticated;
grant execute on function public.deligo_driver_dispatch_stop(uuid) to authenticated;
grant execute on function public.deligo_driver_accept(uuid) to authenticated;
grant execute on function public.deligo_driver_snapshot() to authenticated;
commit;
