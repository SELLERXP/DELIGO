-- Deligo DEV: test lifecycle, after 0001 through 0004. Keep existing bookings.
-- Stop both apps while migrating; deploy their updates together.
begin;

alter table public.driver_test_assignments
  add column if not exists arrived_at timestamptz,
  add column if not exists started_at timestamptz,
  add column if not exists completed_at timestamptz;

-- These are the two generated check names from migration 0003.
alter table public.driver_test_assignments
  drop constraint if exists driver_test_assignments_status_check,
  drop constraint if exists driver_test_assignments_check,
  drop constraint if exists deligo_assignment_lifecycle_check;

alter table public.driver_test_assignments
  add constraint deligo_assignment_lifecycle_check check (
    (status = 'test_accepted' and arrived_at is null and started_at is null
      and completed_at is null and released_at is null)
    or (status = 'test_arrived' and arrived_at is not null and started_at is null
      and completed_at is null and released_at is null)
    or (status = 'test_in_progress' and arrived_at is not null and started_at is not null
      and completed_at is null and released_at is null)
    or (status = 'test_completed' and arrived_at is not null and started_at is not null
      and completed_at is not null and released_at is null)
    or (status = 'test_released' and started_at is null and completed_at is null
      and released_at is not null)
  );

-- Protect against an unexpected legacy constraint name; fail the migration
-- rather than claim success while later transitions would be blocked.
do $$
begin
  if exists (
    select 1 from pg_constraint
    where conrelid = 'public.driver_test_assignments'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) like '%test_accepted%'
      and pg_get_constraintdef(oid) like '%test_released%'
      and pg_get_constraintdef(oid) not like '%test_arrived%'
  ) then raise exception 'Legacy assignment constraint still exists; contact developer'; end if;
end;
$$;

-- All non-released assignments are exclusive per ride, INCLUDING completed.
-- Only the three active stages block a driver from accepting another ride.
drop index if exists public.deligo_test_one_driver_per_ride;
drop index if exists public.deligo_test_one_ride_per_driver;
create unique index deligo_test_one_driver_per_ride on public.driver_test_assignments (ride_id)
  where status in ('test_accepted', 'test_arrived', 'test_in_progress', 'test_completed');
create unique index deligo_test_one_ride_per_driver on public.driver_test_assignments (driver_id)
  where status in ('test_accepted', 'test_arrived', 'test_in_progress');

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
    'fare_dzd', r.fare_dzd, 'currency', r.currency, 'created_at', r.created_at,
    'pickup_lat', r.pickup_lat, 'pickup_lon', r.pickup_lon,
    'destination_lat', r.destination_lat, 'destination_lon', r.destination_lon,
    'assigned_at', a.assigned_at, 'dispatch_status', a.status
  ) into v_active
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
    and r.is_test and r.status = 'test_requested';

  -- A completed summary has no coordinates and cannot be accepted again.
  select jsonb_build_object(
    'id', r.id, 'distance_m', r.distance_m, 'duration_s', r.duration_s,
    'fare_dzd', r.fare_dzd, 'currency', r.currency, 'created_at', r.created_at,
    'dispatch_status', a.status
  ) into v_completed
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status = 'test_completed'
    and r.is_test and r.status = 'test_requested'
  order by a.completed_at desc, a.id
  limit 1;

  if v_available and v_active is null then
    -- Deliberately no customer ID, personal information, or coordinates.
    select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc), '[]'::jsonb)
    into v_offers
    from (
      select r.id, r.distance_m, r.duration_s, r.fare_dzd, r.currency, r.created_at
      from public.ride_requests r
      where r.is_test and r.status = 'test_requested'
        and r.rider_id <> v_driver
        and exists (
          select 1 from public.ride_test_access allowed
          where allowed.rider_id = r.rider_id and allowed.enabled
        )
        and not exists (
          select 1 from public.driver_test_assignments a
          where a.ride_id = r.id and a.status in ('test_accepted', 'test_arrived', 'test_in_progress', 'test_completed')
        )
      order by r.created_at desc, r.id
      limit 30
    ) q;
  end if;
  return jsonb_build_object('approved', true, 'available', v_available,
    'active', v_active, 'last_completed', v_completed, 'offers', v_offers);
end;
$$;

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
begin
  if p_ride_id is null then return 'invalid_request'; end if;
  -- Serialize accept / release / availability changes for the same driver.
  select d.available into v_available
  from public.driver_test_access d
  join auth.users u on u.id = d.driver_id
  where d.driver_id = v_driver and d.enabled
    and u.email_confirmed_at is not null
    and not exists (select 1 from public.ride_test_access r
      where r.rider_id = v_driver and r.enabled)
  for update of d;
  if not found then return 'not_approved'; end if;

  select a.ride_id into v_existing from public.driver_test_assignments a
  where a.driver_id = v_driver and a.status in ('test_accepted', 'test_arrived', 'test_in_progress');
  if found then
    if v_existing = p_ride_id then return 'accepted'; end if;
    return 'has_active';
  end if;
  if not v_available then return 'not_available'; end if;

  -- Only valid development rides from approved, different rider accounts.
  -- The unique partial indexes close the concurrency race, including retries.
  insert into public.driver_test_assignments (ride_id, driver_id)
  select r.id, v_driver from public.ride_requests r
  where r.id = p_ride_id and r.is_test and r.status = 'test_requested'
    and r.rider_id <> v_driver
    and exists (select 1 from public.ride_test_access a
      where a.rider_id = r.rider_id and a.enabled)
    and not exists (select 1 from public.driver_test_assignments prior
      where prior.ride_id = r.id and prior.status = 'test_completed')
  on conflict do nothing
  returning id into v_inserted;
  if v_inserted is null then return 'unavailable'; end if;
  return 'accepted';
end;
$$;

-- Development-only release: return a test request to the offer list,
-- keep an audit row, and allow the driver to test another request.
create or replace function public.deligo_driver_release(p_ride_id uuid)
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
    and exists (select 1 from auth.users u where u.id = v_driver
      and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r
      where r.rider_id = v_driver and r.enabled)
  for update;
  if not found then return 'not_approved'; end if;

  update public.driver_test_assignments
  set status = 'test_released', released_at = clock_timestamp()
  where driver_id = v_driver and ride_id = p_ride_id and status in ('test_accepted', 'test_arrived');
  if not found then return 'unavailable'; end if;
  return 'released';
end;
$$;

-- A driver may advance only their OWN assigned ride, one stage at a time.
-- Repeated requests for the same stage return success, including completion.
create or replace function public.deligo_driver_advance(p_ride_id uuid, p_next_status text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_assignment uuid;
  v_status text;
  v_time timestamptz;
begin
  if p_ride_id is null or p_next_status is null or
      p_next_status not in ('test_arrived', 'test_in_progress', 'test_completed') then
    return 'invalid_request';
  end if;

  -- Same role row lock as accept/release, serializing operations for the driver.
  perform 1 from public.driver_test_access d
  where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver
      and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r
      where r.rider_id = v_driver and r.enabled)
  for update;
  if not found then return 'not_approved'; end if;

  select a.id, a.status into v_assignment, v_status
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.ride_id = p_ride_id
    and a.status in ('test_accepted', 'test_arrived', 'test_in_progress', 'test_completed')
    and r.is_test and r.status = 'test_requested'
  for update of a;
  if not found then return 'unavailable'; end if;
  if v_status = p_next_status then return 'stage_updated'; end if;

  if not (
    (v_status = 'test_accepted' and p_next_status = 'test_arrived')
    or (v_status = 'test_arrived' and p_next_status = 'test_in_progress')
    or (v_status = 'test_in_progress' and p_next_status = 'test_completed')
  ) then
    return 'invalid_transition';
  end if;

  v_time := clock_timestamp();
  update public.driver_test_assignments
  set status = p_next_status,
      arrived_at = case when p_next_status = 'test_arrived' then v_time else arrived_at end,
      started_at = case when p_next_status = 'test_in_progress' then v_time else started_at end,
      completed_at = case when p_next_status = 'test_completed' then v_time else completed_at end
  where id = v_assignment and driver_id = v_driver;
  return 'stage_updated';
end;
$$;

create or replace function public.deligo_rider_test_history()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_rider uuid := auth.uid();
  v_rows jsonb;
begin
  if v_rider is null or not exists (
    select 1 from public.ride_test_access a
    join auth.users u on u.id = a.rider_id
    where a.rider_id = v_rider and a.enabled and u.email_confirmed_at is not null
  ) then
    return '[]'::jsonb;
  end if;

  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc, q.id), '[]'::jsonb)
  into v_rows
  from (
    select r.id, r.distance_m, r.duration_s, r.fare_dzd, r.currency, r.created_at,
      coalesce((
        select a.status from public.driver_test_assignments a
        where a.ride_id = r.id
          and a.status in ('test_accepted', 'test_arrived', 'test_in_progress', 'test_completed')
      ), 'test_requested') as dispatch_status
    from public.ride_requests r
    where r.rider_id = v_rider and r.is_test and r.status = 'test_requested'
    order by r.created_at desc, r.id
    limit 30
  ) q;

  return v_rows;
end;
$$;

-- Re-assert function access; no new direct table access is granted.
revoke all on function public.deligo_driver_snapshot() from public, anon, authenticated;
revoke all on function public.deligo_driver_accept(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_release(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_advance(uuid, text) from public, anon, authenticated;
revoke all on function public.deligo_rider_test_history() from public, anon, authenticated;
grant execute on function public.deligo_driver_snapshot() to authenticated;
grant execute on function public.deligo_driver_accept(uuid) to authenticated;
grant execute on function public.deligo_driver_release(uuid) to authenticated;
grant execute on function public.deligo_driver_advance(uuid, text) to authenticated;
grant execute on function public.deligo_rider_test_history() to authenticated;

commit;
