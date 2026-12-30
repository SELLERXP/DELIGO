-- Deligo development: server-validated test ride requests.
-- These rows are never real bookings, dispatches or payment obligations.
begin;

create table if not exists public.ride_requests (
  id uuid primary key default gen_random_uuid(),
  rider_id uuid not null references auth.users(id) on delete cascade,
  client_request_id uuid not null,
  status text not null default 'test_requested' check (status = 'test_requested'),
  is_test boolean not null default true check (is_test = true),
  pickup_lat double precision not null check (pickup_lat between -90 and 90),
  pickup_lon double precision not null check (pickup_lon between -180 and 180),
  destination_lat double precision not null check (destination_lat between -90 and 90),
  destination_lon double precision not null check (destination_lon between -180 and 180),
  distance_m integer not null check (distance_m > 0 and distance_m <= 500000),
  duration_s integer not null check (duration_s >= 0 and duration_s <= 86400),
  fare_dzd integer not null check (fare_dzd >= 150 and fare_dzd <= 20100),
  currency text not null default 'DZD' check (currency = 'DZD'),
  created_at timestamptz not null default now(),
  unique (rider_id, client_request_id)
);

create index if not exists ride_requests_rider_created_idx
  on public.ride_requests (rider_id, created_at desc);

alter table public.ride_requests enable row level security;
revoke all on table public.ride_requests from public, anon, authenticated;
grant select on table public.ride_requests to authenticated;
grant select, insert on table public.ride_requests to service_role;

drop policy if exists deligo_ride_requests_read_own on public.ride_requests;
create policy deligo_ride_requests_read_own
  on public.ride_requests for select to authenticated
  using ((select auth.uid()) = rider_id);

-- The client has no INSERT, UPDATE or DELETE rights.
-- Only the authenticated, validated server function writes a request.


-- Allow only the confirmed development accounts already created by the project owner.
-- New public signups are not automatically allowed to consume the routing quota.
create table if not exists public.ride_test_access (
  rider_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default true
);
alter table public.ride_test_access enable row level security;
revoke all on table public.ride_test_access from public, anon, authenticated;
grant select on table public.ride_test_access to service_role;

insert into public.ride_test_access (rider_id)
select id from auth.users where email_confirmed_at is not null
on conflict (rider_id) do nothing;

create table if not exists public.ride_test_limits (
  rider_id uuid not null references auth.users(id) on delete cascade,
  window_day date not null,
  attempts integer not null default 0 check (attempts between 0 and 20),
  primary key (rider_id, window_day)
);

alter table public.ride_test_limits enable row level security;
revoke all on table public.ride_test_limits from public, anon, authenticated;
grant select, insert, update on table public.ride_test_limits to service_role;

-- Atomic per-user development quota, checked before calling the external API.
create or replace function public.deligo_reserve_test_ride_attempt(p_rider_id uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_attempts integer;
begin
  insert into public.ride_test_limits as quota (rider_id, window_day, attempts)
  values (p_rider_id, (now() at time zone 'UTC')::date, 1)
  on conflict (rider_id, window_day)
  do update set attempts = quota.attempts + 1
  where quota.attempts < 20
  returning attempts into v_attempts;

  return v_attempts is not null;
end;
$$;

revoke all on function public.deligo_reserve_test_ride_attempt(uuid) from public, anon, authenticated;
grant execute on function public.deligo_reserve_test_ride_attempt(uuid) to service_role;

commit;
