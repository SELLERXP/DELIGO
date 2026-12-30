-- Deligo private development, after 0007. Stop both apps during migration.
-- The base request status stays test_requested for the deployed booking RPC.
-- close_status + terminal assignments represent cancellation and early end.
begin;
alter table public.ride_requests
  add column if not exists close_status text,
  add column if not exists closed_at timestamptz,
  add column if not exists closed_by text,
  add column if not exists close_reason text;
alter table public.driver_test_assignments
  add column if not exists closed_at timestamptz,
  add column if not exists closed_by text,
  add column if not exists close_reason text;

alter table public.ride_requests drop constraint if exists deligo_ride_close_check;
alter table public.ride_requests add constraint deligo_ride_close_check check (
  (close_status is null and closed_at is null and closed_by is null and close_reason is null)
  or (close_status is not null and close_status in ('test_cancelled','test_ended_early')
      and closed_at is not null and closed_by is not null and closed_by in ('rider','driver')
      and close_reason is not null and close_reason in ('change_of_plan','waiting','pickup','vehicle','other')
      and (close_status <> 'test_cancelled' or closed_by = 'rider'))
);
alter table public.driver_test_assignments drop constraint if exists deligo_assignment_lifecycle_check;
alter table public.driver_test_assignments add constraint deligo_assignment_lifecycle_check check (
    (status = 'test_accepted' and arrived_at is null and started_at is null
      and completed_at is null and released_at is null and closed_at is null)
    or (status = 'test_arrived' and arrived_at is not null and started_at is null
      and completed_at is null and released_at is null and closed_at is null)
    or (status = 'test_in_progress' and arrived_at is not null and started_at is not null
      and completed_at is null and released_at is null and closed_at is null)
    or (status = 'test_completed' and arrived_at is not null and started_at is not null
      and completed_at is not null and released_at is null and closed_at is null)
    or (status = 'test_released' and started_at is null and completed_at is null and released_at is not null)
    or (status = 'test_cancelled' and started_at is null and completed_at is null and released_at is null
      and closed_at is not null and closed_by = 'rider')
    or (status = 'test_ended_early' and arrived_at is not null and started_at is not null
      and completed_at is null and released_at is null and closed_at is not null)
);
alter table public.driver_test_assignments drop constraint if exists deligo_assignment_close_metadata_check;
alter table public.driver_test_assignments add constraint deligo_assignment_close_metadata_check check (
  (closed_at is null and closed_by is null and close_reason is null and status not in ('test_cancelled','test_ended_early'))
  or (closed_at is not null and closed_by is not null and closed_by in ('rider','driver')
    and close_reason is not null and close_reason in ('change_of_plan','waiting','pickup','vehicle','other')
    and status in ('test_cancelled','test_ended_early','test_released')
    and (status <> 'test_released' or closed_by = 'driver'))
);
drop index if exists public.deligo_test_one_driver_per_ride;
create unique index deligo_test_one_driver_per_ride on public.driver_test_assignments(ride_id)
  where status in ('test_accepted','test_arrived','test_in_progress','test_completed','test_cancelled','test_ended_early');

-- Authorization, lock the request first, then the assignment. Driver operations
-- acquire their role lock before the request. Existing advance/location operations
-- lock the driver and assignment only; never acquire a request lock afterward.
create or replace function public.deligo_rider_close_test_ride(
  p_ride_id uuid, p_reason text, p_end_early boolean)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_closed text;
  v_assignment uuid;
  v_status text;
  v_target text;
  v_time timestamptz;
begin
  if p_ride_id is null or p_end_early is null or p_reason is null
    or p_reason not in ('change_of_plan','waiting','pickup','vehicle','other') then
    return 'invalid_request';
  end if;
  if v_actor is null or not exists (
    select 1 from public.ride_test_access x join auth.users u on u.id = x.rider_id
    where x.rider_id = v_actor and x.enabled and u.email_confirmed_at is not null
  ) then return 'not_approved'; end if;
  select r.close_status into v_closed from public.ride_requests r
    where r.id = p_ride_id and r.rider_id = v_actor and r.is_test and r.status = 'test_requested'
    for update;
  if not found then return 'unavailable'; end if;
  if v_closed is not null then return v_closed; end if;
  select a.id, a.status into v_assignment, v_status from public.driver_test_assignments a
    where a.ride_id = p_ride_id and a.status in ('test_accepted','test_arrived','test_in_progress','test_completed')
    for update;
  if v_status = 'test_completed' then return 'stage_changed'; end if;
  if p_end_early then
    if v_status is distinct from 'test_in_progress' then return 'stage_changed'; end if;
    v_target := 'test_ended_early';
  else
    if v_status = 'test_in_progress' then return 'stage_changed'; end if;
    v_target := 'test_cancelled';
  end if;
  v_time := clock_timestamp();
  if v_assignment is not null then
    update public.driver_test_assignments set status = v_target, closed_at = v_time,
      closed_by = 'rider', close_reason = p_reason where id = v_assignment;
  end if;
  update public.ride_requests set close_status = v_target, closed_at = v_time,
    closed_by = 'rider', close_reason = p_reason where id = p_ride_id;
  -- The 0007 assignment trigger atomically removes the location and lease.
  return v_target;
end;
$$;

create or replace function public.deligo_driver_close_test_ride(
  p_ride_id uuid, p_assignment_id uuid, p_reason text, p_end_early boolean)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
  v_closed text;
  v_status text;
  v_target text;
  v_time timestamptz;
begin
  if p_ride_id is null or p_assignment_id is null or p_end_early is null or p_reason is null
    or p_reason not in ('change_of_plan','waiting','pickup','vehicle','other') then return 'invalid_request'; end if;
  perform 1 from public.driver_test_access d where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r where r.rider_id = v_driver and r.enabled)
    for update;
  if not found then return 'not_approved'; end if;
  select r.close_status into v_closed from public.ride_requests r
    where r.id = p_ride_id and r.is_test and r.status = 'test_requested' for update;
  if not found then return 'unavailable'; end if;
  -- Exact assignment ID avoids a replay releasing a newly assigned ride.
  select a.status into v_status from public.driver_test_assignments a
    where a.id = p_assignment_id and a.ride_id = p_ride_id and a.driver_id = v_driver for update;
  if not found then return 'unavailable'; end if;
  if v_status = 'test_released' then return 'released'; end if;
  if v_status in ('test_cancelled','test_ended_early') then return v_status; end if;
  if v_closed is not null or v_status = 'test_completed' then return 'stage_changed'; end if;
  if p_end_early then
    if v_status <> 'test_in_progress' then return 'stage_changed'; end if;
    v_target := 'test_ended_early';
  else
    if v_status not in ('test_accepted','test_arrived') then return 'stage_changed'; end if;
    v_target := 'test_released';
  end if;
  v_time := clock_timestamp();
  update public.driver_test_assignments set status = v_target, closed_at = v_time,
    closed_by = 'driver', close_reason = p_reason,
    released_at = case when v_target = 'test_released' then v_time else released_at end
    where id = p_assignment_id;
  if p_end_early then
    update public.ride_requests set close_status = v_target, closed_at = v_time,
      closed_by = 'driver', close_reason = p_reason where id = p_ride_id;
    return v_target;
  end if;
  return 'released';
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

  -- Serialize new assignments with rider cancellation on the request row.
  perform 1 from public.ride_requests r
  where r.id = p_ride_id and r.is_test and r.status = 'test_requested'
    and r.close_status is null and r.rider_id <> v_driver
  for update;
  if not found then return 'unavailable'; end if;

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
    'assigned_at', a.assigned_at, 'assignment_id', a.id, 'dispatch_status', a.status
  ) into v_active
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status in ('test_accepted', 'test_arrived', 'test_in_progress')
    and r.is_test and r.status = 'test_requested' and r.close_status is null;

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

  -- Last 20 terminal assignments of this driver; no endpoints or rider identity.
  select coalesce(jsonb_agg(to_jsonb(q) order by q.finished_at desc, q.assignment_id), '[]'::jsonb)
    into v_history from (
      select r.id, r.distance_m, r.duration_s, r.fare_dzd, r.currency, r.created_at,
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
      select r.id, r.distance_m, r.duration_s, r.fare_dzd, r.currency, r.created_at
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
      r.closed_by, r.close_reason,
      coalesce(r.close_status, (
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

-- Retire the old reason-less release RPC for app users; use exact-assignment close.
revoke all on function public.deligo_driver_release(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_close_test_ride(uuid,uuid,text,boolean) from public, anon, authenticated;
revoke all on function public.deligo_rider_close_test_ride(uuid,text,boolean) from public, anon, authenticated;
grant execute on function public.deligo_driver_close_test_ride(uuid,uuid,text,boolean) to authenticated;
grant execute on function public.deligo_rider_close_test_ride(uuid,text,boolean) to authenticated;
-- CREATE OR REPLACE preserves existing RPC ACLs; re-assert explicitly.
revoke all on function public.deligo_driver_accept(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_snapshot() from public, anon, authenticated;
revoke all on function public.deligo_rider_test_history() from public, anon, authenticated;
grant execute on function public.deligo_driver_accept(uuid) to authenticated;
grant execute on function public.deligo_driver_snapshot() to authenticated;
grant execute on function public.deligo_rider_test_history() to authenticated;
-- Fail instead of silently deploying without the tracking cleanup trigger.
do $$
begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.driver_test_assignments'::regclass
      and tgname = 'deligo_clear_location_after_status' and tgenabled <> 'D')
    then raise exception 'Missing active tracking cleanup trigger; apply 0007 first'; end if;
end;
$$;
commit;
