-- Deligo DEV: simulated tracking only. No actual GPS inputs are accepted.
-- Requires 0001 through 0005. No changes to existing rides or lifecycle RPCs.
begin;

create table if not exists public.driver_test_locations (
  assignment_id uuid primary key references public.driver_test_assignments(id) on delete cascade,
  progress_percent integer not null check (progress_percent between 0 and 100),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  source text not null default 'simulation' check (source = 'simulation'),
  updated_at timestamptz not null default clock_timestamp()
);

alter table public.driver_test_locations enable row level security;
revoke all on table public.driver_test_locations from public, anon, authenticated;

-- Only one current test position is stored per assignment; no position history.
-- Driver provides progress, NOT arbitrary latitude/longitude; the server
-- interpolates from the existing test route endpoints.
create or replace function public.deligo_driver_simulate_location(p_ride_id uuid, p_progress integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_assignment uuid;
  v_pickup_lat double precision;
  v_pickup_lon double precision;
  v_destination_lat double precision;
  v_destination_lon double precision;
  v_lat double precision;
  v_lon double precision;
  v_last timestamptz;
  v_time timestamptz;
begin
  if p_ride_id is null or p_progress is null or p_progress not between 0 and 100 then
    return jsonb_build_object('result', 'invalid_request');
  end if;

  -- Same driver lock as the lifecycle functions. Completion/release and
  -- location writes cannot race for an approved driver.
  perform 1 from public.driver_test_access d
  where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r where r.rider_id = v_driver and r.enabled)
  for update;
  if not found then return jsonb_build_object('result', 'not_approved'); end if;

  select a.id, r.pickup_lat, r.pickup_lon, r.destination_lat, r.destination_lon
  into v_assignment, v_pickup_lat, v_pickup_lon, v_destination_lat, v_destination_lon
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.ride_id = p_ride_id
    and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
    and r.is_test and r.status = 'test_requested'
    and exists (select 1 from public.ride_test_access allowed
      where allowed.rider_id = r.rider_id and allowed.enabled)
  for update of a;
  if not found then return jsonb_build_object('result', 'unavailable'); end if;

  v_time := clock_timestamp();
  select updated_at into v_last from public.driver_test_locations
    where assignment_id = v_assignment;
  if found and v_time - v_last < interval '2 seconds' then
    return jsonb_build_object('result', 'too_fast');
  end if;

  v_lat := v_pickup_lat + (v_destination_lat - v_pickup_lat) * (p_progress / 100.0);
  v_lon := v_pickup_lon + (v_destination_lon - v_pickup_lon) * (p_progress / 100.0);

  insert into public.driver_test_locations
    (assignment_id, progress_percent, latitude, longitude, updated_at)
  values (v_assignment, p_progress, v_lat, v_lon, v_time)
  on conflict (assignment_id) do update set
    progress_percent = excluded.progress_percent, latitude = excluded.latitude,
    longitude = excluded.longitude, updated_at = excluded.updated_at;

  return jsonb_build_object('result', 'published',
    'location', jsonb_build_object('latitude', v_lat, 'longitude', v_lon,
      'progress_percent', p_progress, 'source', 'simulation', 'updated_at', v_time));
end;
$$;

-- Stop sharing instantly when the driver explicitly stops.
create or replace function public.deligo_driver_stop_simulation(p_ride_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
begin
  if p_ride_id is null then return 'invalid_request'; end if;
  perform 1 from public.driver_test_access d
  where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver and u.email_confirmed_at is not null)
  for update;
  if not found then return 'not_approved'; end if;

  delete from public.driver_test_locations l
  using public.driver_test_assignments a
  where l.assignment_id = a.id and a.ride_id = p_ride_id and a.driver_id = v_driver;
  return 'stopped';
end;
$$;

-- Only the rider who owns the specific active test ride may view tracking.
-- Stale samples (older than 45 seconds) and disabled drivers are never returned.
create or replace function public.deligo_rider_test_tracking(p_ride_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rider uuid := auth.uid();
  v_result jsonb;
begin
  if p_ride_id is null or v_rider is null or not exists (
    select 1 from public.ride_test_access x
    join auth.users u on u.id = x.rider_id
    where x.rider_id = v_rider and x.enabled and u.email_confirmed_at is not null
  ) then return jsonb_build_object('available', false); end if;

  select jsonb_build_object('available', true,
    'pickup_lat', r.pickup_lat, 'pickup_lon', r.pickup_lon,
    'destination_lat', r.destination_lat, 'destination_lon', r.destination_lon,
    'location', case when l.assignment_id is null then null else
      jsonb_build_object('latitude', l.latitude, 'longitude', l.longitude,
        'progress_percent', l.progress_percent, 'source', l.source,
        'updated_at', l.updated_at) end)
  into v_result
  from public.ride_requests r
  join public.driver_test_assignments a on a.ride_id = r.id
    and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
  join public.driver_test_access d on d.driver_id = a.driver_id and d.enabled
  left join public.driver_test_locations l on l.assignment_id = a.id
    and l.updated_at > clock_timestamp() - interval '45 seconds'
  where r.id = p_ride_id and r.rider_id = v_rider
    and r.is_test and r.status = 'test_requested';

  return coalesce(v_result, jsonb_build_object('available', false));
end;
$$;

-- Remove latest sample when its assignment is completed or released.
create or replace function public.deligo_clear_location_on_end()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status not in ('test_accepted', 'test_arrived', 'test_in_progress') then
    delete from public.driver_test_locations where assignment_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists deligo_clear_location_after_status on public.driver_test_assignments;
create trigger deligo_clear_location_after_status
after update of status on public.driver_test_assignments
for each row execute function public.deligo_clear_location_on_end();

revoke all on function public.deligo_driver_simulate_location(uuid, integer) from public, anon, authenticated;
revoke all on function public.deligo_driver_stop_simulation(uuid) from public, anon, authenticated;
revoke all on function public.deligo_rider_test_tracking(uuid) from public, anon, authenticated;
revoke all on function public.deligo_clear_location_on_end() from public, anon, authenticated;
grant execute on function public.deligo_driver_simulate_location(uuid, integer) to authenticated;
grant execute on function public.deligo_driver_stop_simulation(uuid) to authenticated;
grant execute on function public.deligo_rider_test_tracking(uuid) to authenticated;

commit;
