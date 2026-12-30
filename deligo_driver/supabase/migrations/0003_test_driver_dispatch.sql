-- Deligo DEV only, after 0002_test_ride_requests.sql.
-- Does not change ride_requests or the existing create-ride / smooth-service function.
begin;

create table if not exists public.driver_test_access (
  driver_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  available boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.driver_test_assignments (
  id uuid primary key default gen_random_uuid(),
  ride_id uuid not null references public.ride_requests(id) on delete cascade,
  driver_id uuid not null references public.driver_test_access(driver_id) on delete cascade,
  status text not null default 'test_accepted'
    check (status in ('test_accepted', 'test_released')),
  assigned_at timestamptz not null default now(),
  released_at timestamptz,
  check ((status = 'test_accepted' and released_at is null)
      or (status = 'test_released' and released_at is not null))
);

-- Even concurrent transactions cannot assign the same ride twice,
-- or assign two active rides to one test driver.
create unique index if not exists deligo_test_one_driver_per_ride
  on public.driver_test_assignments (ride_id) where status = 'test_accepted';
create unique index if not exists deligo_test_one_ride_per_driver
  on public.driver_test_assignments (driver_id) where status = 'test_accepted';

alter table public.driver_test_access enable row level security;
alter table public.driver_test_assignments enable row level security;
revoke all on table public.driver_test_access, public.driver_test_assignments
  from public, anon, authenticated;
-- No direct access via the app. The project owner grants/revokes access from
-- the dashboard; narrowly scoped RPCs are the only authenticated entry points.

-- Read status + a minimal, privacy-preserving list of unassigned test rides.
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
      'active', null, 'offers', '[]'::jsonb);
  end if;

  select jsonb_build_object(
    'id', r.id, 'distance_m', r.distance_m, 'duration_s', r.duration_s,
    'fare_dzd', r.fare_dzd, 'currency', r.currency, 'created_at', r.created_at,
    'pickup_lat', r.pickup_lat, 'pickup_lon', r.pickup_lon,
    'destination_lat', r.destination_lat, 'destination_lon', r.destination_lon,
    'assigned_at', a.assigned_at
  ) into v_active
  from public.driver_test_assignments a
  join public.ride_requests r on r.id = a.ride_id
  where a.driver_id = v_driver and a.status = 'test_accepted'
    and r.is_test and r.status = 'test_requested';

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
          where a.ride_id = r.id and a.status = 'test_accepted'
        )
      order by r.created_at desc, r.id
      limit 30
    ) q;
  end if;
  return jsonb_build_object('approved', true, 'available', v_available,
    'active', v_active, 'offers', v_offers);
end;
$$;

create or replace function public.deligo_driver_set_available(p_available boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_driver uuid := auth.uid();
begin
  if p_available is null then return 'invalid_request'; end if;
  update public.driver_test_access d
  set available = p_available
  where d.driver_id = v_driver and d.enabled
    and exists (select 1 from auth.users u where u.id = v_driver
      and u.email_confirmed_at is not null)
    and not exists (select 1 from public.ride_test_access r
      where r.rider_id = v_driver and r.enabled);
  if not found then return 'not_approved'; end if;
  return 'updated';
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
  where a.driver_id = v_driver and a.status = 'test_accepted';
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
  set status = 'test_released', released_at = now()
  where driver_id = v_driver and ride_id = p_ride_id and status = 'test_accepted';
  if not found then return 'unavailable'; end if;
  return 'released';
end;
$$;

revoke all on function public.deligo_driver_snapshot() from public, anon, authenticated;
revoke all on function public.deligo_driver_set_available(boolean) from public, anon, authenticated;
revoke all on function public.deligo_driver_accept(uuid) from public, anon, authenticated;
revoke all on function public.deligo_driver_release(uuid) from public, anon, authenticated;
grant execute on function public.deligo_driver_snapshot() to authenticated;
grant execute on function public.deligo_driver_set_available(boolean) to authenticated;
grant execute on function public.deligo_driver_accept(uuid) to authenticated;
grant execute on function public.deligo_driver_release(uuid) to authenticated;

commit;
