-- Deligo DEV — read-only administrative dashboard. Requires migration 0008.
-- No automatically approved administrators. Provision a distinct confirmed
-- Auth account manually in the trusted Supabase dashboard.
begin;

create table if not exists public.admin_test_access (
  admin_id uuid primary key references auth.users(id) on delete cascade,
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.admin_test_access enable row level security;
revoke all on table public.admin_test_access from public, anon, authenticated;

-- All data is test-only. A single bounded, role-checked response powers the
-- dashboard. No email addresses, coordinates, tokens or auth metadata.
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
    select r.id,r.rider_id,a.driver_id,r.distance_m,r.duration_s,r.fare_dzd,r.created_at,
      coalesce(r.close_status,a.status,'test_requested') as state,
      r.closed_by,r.close_reason
    from public.ride_requests r
    left join public.driver_test_assignments a on a.ride_id=r.id
      and a.status in ('test_accepted','test_arrived','test_in_progress','test_completed','test_cancelled','test_ended_early')
    where r.is_test and r.status='test_requested'
    order by r.created_at desc,r.id
    limit 50
  ) q;

  return jsonb_build_object('approved',true,'stats',v_stats,
    'riders',v_riders,'drivers',v_drivers,'rides',v_rides);
end;
$$;

revoke all on function public.deligo_admin_test_snapshot() from public, anon, authenticated;
grant execute on function public.deligo_admin_test_snapshot() to authenticated;
commit;
