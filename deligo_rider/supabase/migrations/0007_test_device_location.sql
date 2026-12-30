-- Deligo DEV. Explicit foreground device-location consent after 0006.
-- Device locations may come from browser Wi-Fi or Chrome Sensors; NOT verified GPS.
-- CRON is used only to remove expired samples, not to record history.
begin;

create extension if not exists pg_cron with schema pg_catalog;
grant usage on schema cron to postgres;

alter table public.driver_test_locations
  add column if not exists accuracy_m double precision,
  alter column progress_percent drop not null,
  drop constraint if exists driver_test_locations_source_check,
  drop constraint if exists deligo_tracking_source_check;

alter table public.driver_test_locations
  add constraint deligo_tracking_source_check check (
    (source = 'simulation' and progress_percent is not null and accuracy_m is null)
    or (source = 'device' and progress_percent is null and accuracy_m is not null
      and accuracy_m between 0 and 10000)
  );

create table if not exists public.driver_test_device_shares (
  assignment_id uuid primary key references public.driver_test_assignments(id) on delete cascade,
  share_token uuid not null,
  valid_until timestamptz not null
);
alter table public.driver_test_device_shares enable row level security;
revoke all on table public.driver_test_device_shares, public.driver_test_locations
  from public, anon, authenticated;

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
  -- Never let an old simulation tab replace an active device-location session.
  if exists (select 1 from public.driver_test_device_shares s
      where s.assignment_id = v_assignment and s.valid_until > v_time) then
    return jsonb_build_object('result', 'device_share_active');
  end if;
  delete from public.driver_test_device_shares
    where assignment_id = v_assignment and valid_until <= v_time;
  select updated_at into v_last from public.driver_test_locations
    where assignment_id = v_assignment;
  if found and v_time - v_last < interval '2 seconds' then
    return jsonb_build_object('result', 'too_fast');
  end if;

  v_lat := v_pickup_lat + (v_destination_lat - v_pickup_lat) * (p_progress / 100.0);
  v_lon := v_pickup_lon + (v_destination_lon - v_pickup_lon) * (p_progress / 100.0);

  insert into public.driver_test_locations
    (assignment_id, progress_percent, latitude, longitude, source, accuracy_m, updated_at)
  values (v_assignment, p_progress, v_lat, v_lon, 'simulation', null, v_time)
  on conflict (assignment_id) do update set
    progress_percent = excluded.progress_percent, latitude = excluded.latitude,
    longitude = excluded.longitude, source = 'simulation', accuracy_m = null,
    updated_at = excluded.updated_at;

  return jsonb_build_object('result', 'published',
    'location', jsonb_build_object('latitude', v_lat, 'longitude', v_lon,
      'progress_percent', p_progress, 'source', 'simulation', 'updated_at', v_time));
end;
$$;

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
  where l.assignment_id = a.id and a.ride_id = p_ride_id and a.driver_id = v_driver
    and l.source = 'simulation';
  return 'stopped';
end;
$$;

-- After explicit user consent and successful device permission, start a short lease.
-- An old token cannot publish after stop or after another device starts sharing.
create or replace function public.deligo_driver_start_device_share(p_ride_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_assignment uuid;
  v_token uuid;
  v_time timestamptz;
begin
  if p_ride_id is null then return jsonb_build_object('result', 'invalid_request'); end if;
  perform 1 from public.driver_test_access d
  where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r where r.rider_id = v_driver and r.enabled)
  for update;
  if not found then return jsonb_build_object('result', 'not_approved'); end if;

  select a.id into v_assignment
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
  v_token := gen_random_uuid();
  insert into public.driver_test_device_shares (assignment_id, share_token, valid_until)
    values (v_assignment, v_token, v_time + interval '35 seconds')
    on conflict (assignment_id) do update set share_token = excluded.share_token,
      valid_until = excluded.valid_until;
  delete from public.driver_test_locations where assignment_id = v_assignment;
  return jsonb_build_object('result', 'started', 'share_token', v_token);
end;
$$;

-- Publish one current approximate device sample, never a history.
-- Scope to own active, test-only assignment and a current consent lease.
create or replace function public.deligo_driver_publish_device_location(
  p_ride_id uuid, p_share_token uuid, p_latitude double precision,
  p_longitude double precision, p_accuracy_m double precision)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_assignment uuid;
  v_time timestamptz;
  v_last timestamptz;
  v_lease timestamptz;
  v_lat double precision;
  v_lon double precision;
begin
  -- Coarse Algeria test envelope, NOT a national-border check.
  if p_ride_id is null or p_share_token is null or p_latitude is null
      or p_longitude is null or p_accuracy_m is null
      or p_latitude not between 18 and 38 or p_longitude not between -9 and 13
      or p_accuracy_m not between 0 and 10000 then
    return jsonb_build_object('result', 'invalid_location');
  end if;
  perform 1 from public.driver_test_access d
  where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r where r.rider_id = v_driver and r.enabled)
  for update;
  if not found then return jsonb_build_object('result', 'not_approved'); end if;

  select a.id into v_assignment
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.ride_id = p_ride_id
    and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
    and r.is_test and r.status = 'test_requested'
    and exists (select 1 from public.ride_test_access allowed
      where allowed.rider_id = r.rider_id and allowed.enabled)
  for update of a;
  if not found then return jsonb_build_object('result', 'unavailable'); end if;

  select valid_until into v_lease from public.driver_test_device_shares
  where assignment_id = v_assignment and share_token = p_share_token for update;
  v_time := clock_timestamp();
  if v_lease is null or v_lease <= v_time then
    return jsonb_build_object('result', 'share_expired');
  end if;

  select updated_at into v_last from public.driver_test_locations
    where assignment_id = v_assignment;
  if found and v_time - v_last < interval '2 seconds' then
    return jsonb_build_object('result', 'too_fast');
  end if;

  -- Round the test sample to ~1-meter coordinate precision; source is unverified.
  v_lat := round(p_latitude::numeric, 5)::double precision;
  v_lon := round(p_longitude::numeric, 5)::double precision;

  update public.driver_test_device_shares
  set valid_until = v_time + interval '35 seconds'
  where assignment_id = v_assignment and share_token = p_share_token;

  insert into public.driver_test_locations (
    assignment_id, progress_percent, latitude, longitude, source, accuracy_m, updated_at
  ) values (v_assignment, null, v_lat, v_lon, 'device', p_accuracy_m, v_time)
  on conflict (assignment_id) do update set
    progress_percent = null, latitude = excluded.latitude, longitude = excluded.longitude,
    source = 'device', accuracy_m = excluded.accuracy_m, updated_at = excluded.updated_at;

  return jsonb_build_object('result', 'published',
    'location', jsonb_build_object('latitude', v_lat, 'longitude', v_lon,
      'source', 'device', 'accuracy_m', p_accuracy_m, 'updated_at', v_time));
end;
$$;

-- Token-specific stop cannot revoke a new consent session in another tab.
create or replace function public.deligo_driver_stop_device_share(p_ride_id uuid, p_share_token uuid)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_assignment uuid;
begin
  if v_driver is null or p_ride_id is null or p_share_token is null then return 'invalid_request'; end if;

  -- Allow the actual owner to stop even if the administrator has revoked driver access.
  perform 1 from public.driver_test_access d where d.driver_id = v_driver for update;
  if not found then return 'stopped'; end if;
  delete from public.driver_test_device_shares s
  using public.driver_test_assignments a
  where s.assignment_id = a.id and s.share_token = p_share_token
    and a.driver_id = v_driver and a.ride_id = p_ride_id
  returning s.assignment_id into v_assignment;
  if found then
    delete from public.driver_test_locations where assignment_id = v_assignment and source = 'device';
  end if;
  return 'stopped';
end;
$$;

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
        'accuracy_m', l.accuracy_m, 'updated_at', l.updated_at) end)
  into v_result
  from public.ride_requests r
  join public.driver_test_assignments a on a.ride_id = r.id
    and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
  join public.driver_test_access d on d.driver_id = a.driver_id and d.enabled
  left join public.driver_test_locations l on l.assignment_id = a.id
    and l.updated_at > clock_timestamp() - interval '45 seconds'
    and (l.source = 'simulation' or exists (
      select 1 from public.driver_test_device_shares s
      where s.assignment_id = a.id and s.valid_until > clock_timestamp()
    ))
  where r.id = p_ride_id and r.rider_id = v_rider
    and r.is_test and r.status = 'test_requested';

  return coalesce(v_result, jsonb_build_object('available', false));
end;
$$;

create or replace function public.deligo_clear_location_on_end()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status not in ('test_accepted', 'test_arrived', 'test_in_progress') then
    delete from public.driver_test_device_shares where assignment_id = new.id;
    delete from public.driver_test_locations where assignment_id = new.id;
  end if;
  return new;
end;
$$;

-- Periodic physical cleanup of expired rows from the live database.
-- The read RPC already hides positions at lease expiry / after 45 seconds.
create or replace function public.deligo_purge_expired_tracking()
returns void language plpgsql security definer set search_path = ''
as $$
begin
  delete from public.driver_test_device_shares where valid_until <= clock_timestamp();
  delete from public.driver_test_locations where updated_at < clock_timestamp() - interval '60 seconds';
end;
$$;

-- Explicitly lock down all public RPCs and maintenance functions.
revoke all on function public.deligo_driver_simulate_location(uuid, integer) from public, anon, authenticated;
revoke all on function public.deligo_driver_stop_simulation(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_start_device_share(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_publish_device_location(uuid, uuid, double precision, double precision, double precision) from public, anon, authenticated;
revoke all on function public.deligo_driver_stop_device_share(uuid, uuid) from public, anon, authenticated;
revoke all on function public.deligo_rider_test_tracking(uuid) from public, anon, authenticated;
revoke all on function public.deligo_clear_location_on_end() from public, anon, authenticated;
revoke all on function public.deligo_purge_expired_tracking() from public, anon, authenticated;
grant execute on function public.deligo_driver_simulate_location(uuid, integer) to authenticated;
grant execute on function public.deligo_driver_stop_simulation(uuid) to authenticated;
grant execute on function public.deligo_driver_start_device_share(uuid) to authenticated;
grant execute on function public.deligo_driver_publish_device_location(uuid, uuid, double precision, double precision, double precision) to authenticated;
grant execute on function public.deligo_driver_stop_device_share(uuid, uuid) to authenticated;
grant execute on function public.deligo_rider_test_tracking(uuid) to authenticated;

-- Named job makes rerun replace this job rather than duplicate it.
-- Schedule only a database cleanup, not an external API or chargeable service.
do $$
begin
  perform cron.schedule(
    'deligo-clean-test-location', '*/5 * * * *',
    'select public.deligo_purge_expired_tracking()');
end;
$$;

commit;
