-- DELIGO DEV 13: versioned test tariffs and estimated commission snapshots.
-- Requires 0011. No change to the deployed smooth-service Edge Function.
-- All amounts are simulated; no balance/charge/settlement.
begin;

create table if not exists public.test_ride_pricing_versions (
  id uuid primary key default gen_random_uuid(),
  base_dzd integer not null check(base_dzd between 50 and 300),
  per_km_dzd integer not null check(per_km_dzd between 20 and 100),
  minimum_dzd integer not null check(minimum_dzd between 100 and 500),
  commission_pct integer not null check(commission_pct between 0 and 30),
  created_by uuid,
  created_at timestamptz not null default clock_timestamp()
);
create table if not exists public.test_ride_pricing_current (
  singleton boolean primary key default true check(singleton),
  version_id uuid not null references public.test_ride_pricing_versions(id)
);
alter table public.test_ride_pricing_versions enable row level security;
alter table public.test_ride_pricing_current enable row level security;
revoke all on table public.test_ride_pricing_versions, public.test_ride_pricing_current from public, anon, authenticated;

-- Initialize only once. Rerunning the migration does not reset admin settings.
do $$
declare v_id uuid;
begin
  if not exists(select 1 from public.test_ride_pricing_current where singleton) then
    insert into public.test_ride_pricing_versions(base_dzd,per_km_dzd,minimum_dzd,commission_pct)
      values(100,40,150,10) returning id into v_id;
    insert into public.test_ride_pricing_current(singleton,version_id) values(true,v_id);
  end if;
end;
$$;

alter table public.ride_requests
  add column if not exists pricing_version_id uuid references public.test_ride_pricing_versions(id),
  add column if not exists commission_dzd integer,
  add column if not exists driver_net_dzd integer;
alter table public.ride_requests drop constraint if exists ride_requests_fare_dzd_check;
alter table public.ride_requests drop constraint if exists deligo_test_ride_fare_check;
alter table public.ride_requests add constraint deligo_test_ride_fare_check check(fare_dzd between 100 and 50300);
-- Fail rather than silently keep an old maximum incompatible with new rates.
do $$
begin
  if exists(select 1 from pg_constraint
    where conrelid='public.ride_requests'::regclass and contype='c'
      and pg_get_constraintdef(oid) like '%fare_dzd%' and pg_get_constraintdef(oid) like '%20100%')
    then raise exception 'Legacy fare constraint still present'; end if;
end;
$$;
alter table public.ride_requests drop constraint if exists deligo_test_ride_pricing_snapshot_check;
alter table public.ride_requests add constraint deligo_test_ride_pricing_snapshot_check check (
  (pricing_version_id is null and commission_dzd is null and driver_net_dzd is null)
  or (pricing_version_id is not null and commission_dzd is not null and driver_net_dzd is not null
    and commission_dzd >= 0 and driver_net_dzd >= 0
    and commission_dzd+driver_net_dzd = fare_dzd)
);

-- BEFORE INSERT overrides the old fixed fare supplied by the service-role
-- Edge function. Routing distance was already computed/validated on that
-- trusted server; do not accept client distance or price. The earlier
-- 0010 rider-access trigger also runs on every insertion.
-- Pointer lock serializes booking snapshot with a tariff change.
create or replace function public.deligo_stamp_test_ride_price()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_price public.test_ride_pricing_versions%rowtype;
begin
  if new.is_test is distinct from true or new.distance_m is null
      or new.distance_m < 1 or new.distance_m > 500000 then
    raise exception 'Invalid test route distance';
  end if;
  select v.* into v_price
    from public.test_ride_pricing_current c
    join public.test_ride_pricing_versions v on v.id=c.version_id
    where c.singleton for share of c;
  if not found then raise exception 'Test pricing not configured'; end if;
  new.fare_dzd:=greatest(v_price.minimum_dzd,
    round(v_price.base_dzd::numeric + (new.distance_m::numeric*v_price.per_km_dzd)/1000)::integer);
  new.pricing_version_id:=v_price.id;
  new.commission_dzd:=round(new.fare_dzd::numeric*v_price.commission_pct/100)::integer;
  new.driver_net_dzd:=new.fare_dzd-new.commission_dzd;
  return new;
end;
$$;
revoke all on function public.deligo_stamp_test_ride_price() from public, anon, authenticated;
drop trigger if exists deligo_stamp_test_price on public.ride_requests;
create trigger deligo_stamp_test_price before insert on public.ride_requests
  for each row execute function public.deligo_stamp_test_ride_price();

-- Protect the original estimate on an already saved request; cancellation
-- updates do not touch these fields. Older rows retain their existing price
-- and null splits rather than inventing historical commissions.
create or replace function public.deligo_keep_test_price_snapshot()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if old.fare_dzd is distinct from new.fare_dzd
    or old.distance_m is distinct from new.distance_m
    or old.pricing_version_id is distinct from new.pricing_version_id
    or old.commission_dzd is distinct from new.commission_dzd
    or old.driver_net_dzd is distinct from new.driver_net_dzd
    then raise exception 'Saved test pricing is immutable'; end if;
  return new;
end;
$$;
revoke all on function public.deligo_keep_test_price_snapshot() from public, anon, authenticated;
drop trigger if exists deligo_keep_test_price on public.ride_requests;
create trigger deligo_keep_test_price before update of fare_dzd,distance_m,pricing_version_id,commission_dzd,driver_net_dzd
  on public.ride_requests for each row execute function public.deligo_keep_test_price_snapshot();

-- Snapshot for the rider's local preview, not a guaranteed quote. No admin ID.
create or replace function public.deligo_rider_test_pricing()
returns jsonb language plpgsql security definer set search_path='' stable
as $$
declare v_result jsonb;
begin
  if not exists(select 1 from public.ride_test_access r join auth.users u on u.id=r.rider_id
      where r.rider_id=auth.uid() and r.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.driver_test_access d where d.driver_id=r.rider_id)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=r.rider_id))
    then return jsonb_build_object('approved',false); end if;
  select jsonb_build_object('approved',true,'id',v.id,'base_dzd',v.base_dzd,'per_km_dzd',v.per_km_dzd,'minimum_dzd',v.minimum_dzd)
    into v_result from public.test_ride_pricing_current c
    join public.test_ride_pricing_versions v on v.id=c.version_id where c.singleton;
  return coalesce(v_result,jsonb_build_object('approved',false));
end;
$$;

create or replace function public.deligo_admin_pricing_snapshot()
returns jsonb language plpgsql security definer set search_path='' stable
as $$
declare v_current jsonb; v_history jsonb; v_totals jsonb;
begin
  if not public.deligo_is_test_admin() then return jsonb_build_object('approved',false); end if;
  select to_jsonb(v) into v_current from public.test_ride_pricing_current c
    join public.test_ride_pricing_versions v on v.id=c.version_id where c.singleton;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb)
    into v_history from (
      select * from public.test_ride_pricing_versions order by created_at desc,id limit 20
    ) q;
  select jsonb_build_object(
    'priced_completed',count(*),
    'commission_dzd',coalesce(sum(r.commission_dzd),0),
    'driver_net_dzd',coalesce(sum(r.driver_net_dzd),0))
  into v_totals from public.ride_requests r
    join public.driver_test_assignments a on a.ride_id=r.id and a.status='test_completed'
    where r.is_test and r.close_status is null and r.pricing_version_id is not null;
  return jsonb_build_object('approved',true,'current',v_current,'history',v_history,'totals',v_totals);
end;
$$;

-- Optimistic version check prevents an administrator overwriting a newer edit.
-- Insert immutable version + switch pointer in the same transaction.
create or replace function public.deligo_admin_set_test_pricing(
  p_expected_version uuid,p_base integer,p_per_km integer,p_minimum integer,p_commission_pct integer)
returns text language plpgsql security definer set search_path=''
as $$
declare v_admin uuid:=auth.uid();v_old public.test_ride_pricing_versions%rowtype;v_new uuid;
begin
  perform 1 from public.admin_test_access a where a.admin_id=v_admin and a.enabled for update;
  if not found or not public.deligo_is_test_admin() then return 'not_approved'; end if;
  if p_expected_version is null or p_base is null or p_base not between 50 and 300
    or p_per_km is null or p_per_km not between 20 and 100
    or p_minimum is null or p_minimum not between 100 and 500
    or p_commission_pct is null or p_commission_pct not between 0 and 30
    then return 'invalid_values'; end if;
  select v.* into v_old from public.test_ride_pricing_current c
    join public.test_ride_pricing_versions v on v.id=c.version_id where c.singleton for update of c;
  if not found then return 'not_configured'; end if;
  if v_old.id<>p_expected_version then return 'version_changed'; end if;
  if v_old.base_dzd=p_base and v_old.per_km_dzd=p_per_km and v_old.minimum_dzd=p_minimum
    and v_old.commission_pct=p_commission_pct then return 'no_change'; end if;
  insert into public.test_ride_pricing_versions(base_dzd,per_km_dzd,minimum_dzd,commission_pct,created_by)
    values(p_base,p_per_km,p_minimum,p_commission_pct,v_admin) returning id into v_new;
  update public.test_ride_pricing_current set version_id=v_new where singleton;
  return 'updated';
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
begin
  select d.available into v_available
  from public.driver_test_access d
  join auth.users u on u.id = d.driver_id
  where d.driver_id = v_driver and d.enabled
    and u.email_confirmed_at is not null
    and not exists (
      select 1 from public.ride_test_access r
      where r.rider_id = v_driver and r.enabled
    );
  if not found then
    return jsonb_build_object('approved', false, 'available', false,
      'active', null, 'last_completed', null, 'offers', '[]'::jsonb);
  end if;

  select jsonb_build_object(
    'id', r.id, 'distance_m', r.distance_m, 'duration_s', r.duration_s,
    'fare_dzd', r.fare_dzd, 'commission_dzd', r.commission_dzd, 'driver_net_dzd', r.driver_net_dzd, 'currency', r.currency, 'created_at', r.created_at,
    'pickup_lat', r.pickup_lat, 'pickup_lon', r.pickup_lon,
    'destination_lat', r.destination_lat, 'destination_lon', r.destination_lon,
    'assigned_at', a.assigned_at, 'assignment_id', a.id, 'dispatch_status', a.status
  ) into v_active
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
    and r.is_test and r.status = 'test_requested' and r.close_status is null;

  -- A completed summary has no coordinates and cannot be accepted again.
  select jsonb_build_object(
    'id', r.id, 'distance_m', r.distance_m, 'duration_s', r.duration_s,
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
      select r.id, r.distance_m, r.duration_s, r.fare_dzd, r.commission_dzd, r.driver_net_dzd, r.currency, r.created_at,
        a.id as assignment_id, a.status as dispatch_status, a.closed_by, a.close_reason,
        coalesce(a.closed_at,a.completed_at,a.released_at) as finished_at
      from public.driver_test_assignments a
      join public.ride_requests r on r.id = a.ride_id
      where a.driver_id = v_driver and r.is_test
        and a.status in ('test_released','test_completed','test_cancelled','test_ended_early')
      order by finished_at desc, a.id
      limit 20
    ) q;
  if v_available and v_active is null then
    -- Deliberately no customer ID, personal information, or coordinates.
    select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc), '[]'::jsonb)
    into v_offers
    from (
      select r.id, r.distance_m, r.duration_s, r.fare_dzd, r.commission_dzd, r.driver_net_dzd, r.currency, r.created_at
      from public.ride_requests r
      where r.is_test and r.status = 'test_requested' and r.close_status is null
        and r.rider_id <> v_driver
        and exists (
          select 1 from public.ride_test_access allowed
          where allowed.rider_id = r.rider_id and allowed.enabled
        )
        and not exists (
          select 1 from public.driver_test_assignments a
          where a.ride_id = r.id and a.status in ('test_accepted', 'test_arrived', 'test_in_progress', 'test_completed','test_cancelled','test_ended_early')
        )
      order by r.created_at desc, r.id
      limit 30
    ) q;
  end if;
  return jsonb_build_object('approved', true, 'available', v_available,
    'active', v_active, 'last_completed', v_completed, 'history', v_history, 'offers', v_offers);
end;
$$;

create or replace function public.deligo_admin_test_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = ''
stable
as $$
declare
  v_admin uuid := auth.uid();
  v_stats jsonb;
  v_riders jsonb;
  v_drivers jsonb;
  v_rides jsonb;
  v_audit jsonb;
begin
  if v_admin is null or not exists (
    select 1 from public.admin_test_access a
    join auth.users u on u.id = a.admin_id
    where a.admin_id = v_admin and a.enabled and u.email_confirmed_at is not null
      and not exists (select 1 from public.ride_test_access r where r.rider_id = v_admin)
      and not exists (select 1 from public.driver_test_access d where d.driver_id = v_admin)
  ) then
    return jsonb_build_object('approved', false);
  end if;

  -- The existing partial unique index guarantees at most one non-released
  -- assignment per request. Closure on the request takes priority.
  with ride_state as (
    select r.id, r.fare_dzd,
      coalesce(r.close_status, a.status, 'test_requested') as state
    from public.ride_requests r
    left join public.driver_test_assignments a on a.ride_id=r.id
      and a.status in ('test_accepted','test_arrived','test_in_progress','test_completed','test_cancelled','test_ended_early')
    where r.is_test and r.status='test_requested'
  )
  select jsonb_build_object(
    'riders_total', (select count(*) from public.ride_test_access),
    'riders_enabled', (select count(*) from public.ride_test_access where enabled),
    'drivers_total', (select count(*) from public.driver_test_access),
    'drivers_enabled', (select count(*) from public.driver_test_access where enabled),
    'drivers_available', (select count(*) from public.driver_test_access where enabled and available),
    'rides_total', count(*),
    'waiting', count(*) filter (where state='test_requested'),
    'active', count(*) filter (where state in ('test_accepted','test_arrived','test_in_progress')),
    'completed', count(*) filter (where state='test_completed'),
    'cancelled', count(*) filter (where state='test_cancelled'),
    'ended_early', count(*) filter (where state='test_ended_early'),
    'completed_test_fare_dzd', coalesce(sum(fare_dzd) filter (where state='test_completed'),0)
  ) into v_stats from ride_state;

  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb)
  into v_riders from (
    select x.rider_id as id, coalesce(p.display_name,'') as display_name,
      x.enabled, u.email_confirmed_at is not null as confirmed,
      u.created_at,
      (select count(*) from public.ride_requests r where r.rider_id=x.rider_id and r.is_test) as ride_count
    from public.ride_test_access x
    join auth.users u on u.id=x.rider_id
    left join public.profiles p on p.id=x.rider_id
    order by u.created_at desc,x.rider_id
    limit 50
  ) q;

  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb)
  into v_drivers from (
    select x.driver_id as id,coalesce(p.display_name,'') as display_name,
      x.enabled,u.email_confirmed_at is not null as confirmed,x.created_at,x.available,
      exists (select 1 from public.driver_test_assignments a
        join public.ride_requests r on r.id=a.ride_id
        where a.driver_id=x.driver_id and a.status in ('test_accepted','test_arrived','test_in_progress')
        and r.is_test and r.close_status is null) as active
    from public.driver_test_access x
    join auth.users u on u.id=x.driver_id
    left join public.profiles p on p.id=x.driver_id
    order by x.created_at desc,x.driver_id
    limit 50
  ) q;

  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb)
  into v_rides from (
    select r.id,r.rider_id,a.driver_id,r.distance_m,r.duration_s,r.fare_dzd,r.pricing_version_id,r.commission_dzd,r.driver_net_dzd,r.created_at,
      coalesce(r.close_status,a.status,'test_requested') as state,
      r.closed_by,r.close_reason
    from public.ride_requests r
    left join public.driver_test_assignments a on a.ride_id=r.id
      and a.status in ('test_accepted','test_arrived','test_in_progress','test_completed','test_cancelled','test_ended_early')
    where r.is_test and r.status='test_requested'
    order by r.created_at desc,r.id
    limit 50
  ) q;

  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc,q.id),'[]'::jsonb)
    into v_audit from (
      select id, admin_id, target_id, target_role, action, created_at
      from public.admin_test_audit
      order by created_at desc,id
      limit 50
    ) q;

  return jsonb_build_object('approved',true,'stats',v_stats,
    'riders',v_riders,'drivers',v_drivers,'rides',v_rides,'audit',v_audit);
end;
$$;

revoke all on function public.deligo_rider_test_pricing() from public, anon, authenticated;
grant execute on function public.deligo_rider_test_pricing() to authenticated;
revoke all on function public.deligo_admin_pricing_snapshot() from public, anon, authenticated;
grant execute on function public.deligo_admin_pricing_snapshot() to authenticated;
revoke all on function public.deligo_admin_set_test_pricing(uuid,integer,integer,integer,integer) from public, anon, authenticated;
grant execute on function public.deligo_admin_set_test_pricing(uuid,integer,integer,integer,integer) to authenticated;
revoke all on function public.deligo_driver_snapshot() from public, anon, authenticated;
grant execute on function public.deligo_driver_snapshot() to authenticated;
revoke all on function public.deligo_admin_test_snapshot() from public, anon, authenticated;
grant execute on function public.deligo_admin_test_snapshot() to authenticated;
commit;
