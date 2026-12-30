-- Deligo DEV only. Requires migrations 0001, 0002 and 0003.
-- Return only the authenticated rider's own test ride summaries, with dispatch
-- status derived from the current assignment. No driver identity or location.
begin;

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
      case when exists (
        select 1 from public.driver_test_assignments a
        where a.ride_id = r.id and a.status = 'test_accepted'
      ) then 'test_accepted' else 'test_requested' end as dispatch_status
    from public.ride_requests r
    where r.rider_id = v_rider and r.is_test and r.status = 'test_requested'
    order by r.created_at desc, r.id
    limit 30
  ) q;

  return v_rows;
end;
$$;

-- This function has no arguments (no way to request another user's history).
-- Security definer is necessary to check assignment existence without granting
-- authenticated users direct access to the private assignment table.
revoke all on function public.deligo_rider_test_history() from public, anon, authenticated;
grant execute on function public.deligo_rider_test_history() to authenticated;

commit;
