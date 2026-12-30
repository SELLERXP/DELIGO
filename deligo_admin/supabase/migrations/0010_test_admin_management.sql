-- Deligo DEV 11B: controlled test account administration. Requires 0009.
-- Keep all role, payment and location tables private. Stop apps during migration.
begin;

create table if not exists public.admin_test_audit (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null,
  target_id uuid not null,
  target_role text not null check (target_role in ('rider','driver')),
  action text not null check (action in ('approved','enabled','disabled')),
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists deligo_admin_test_audit_time
  on public.admin_test_audit (created_at desc,id);
alter table public.admin_test_audit enable row level security;
revoke all on table public.admin_test_audit from public, anon, authenticated;

-- Close the race with the booking Edge Function. A new request and disabling
-- its rider serialize on the same allowlist row. The Edge function itself is
-- unchanged; its service-role INSERT must also pass this check.
create or replace function public.deligo_check_test_rider_on_insert()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.is_test is distinct from true or new.status is distinct from 'test_requested' then
    raise exception 'Only development ride requests are supported' using errcode='42501';
  end if;
  perform 1 from public.ride_test_access r
  join auth.users u on u.id=r.rider_id
  where r.rider_id=new.rider_id and r.enabled and u.email_confirmed_at is not null
    and not exists (select 1 from public.driver_test_access d where d.driver_id=new.rider_id)
    and not exists (select 1 from public.admin_test_access a where a.admin_id=new.rider_id)
  for update of r;
  if not found then raise exception 'Rider test access disabled or invalid' using errcode='42501'; end if;
  return new;
end;
$$;
revoke all on function public.deligo_check_test_rider_on_insert() from public, anon, authenticated;
drop trigger if exists deligo_verify_test_rider_insert on public.ride_requests;
create trigger deligo_verify_test_rider_insert before insert on public.ride_requests
  for each row execute function public.deligo_check_test_rider_on_insert();

-- No Auth password management, no role escalation to admin, no account
-- deletion. Grant only approved test rider/driver access to a separate,
-- confirmed account selected by an exact UUID in a trusted admin session.
create or replace function public.deligo_admin_manage_test_account(
  p_target_id uuid, p_role text, p_action text)
returns text language plpgsql security definer set search_path = ''
as $$
declare
  v_admin uuid := auth.uid();
  v_confirmed boolean;
  v_current boolean;
  v_exists boolean;
  v_new boolean;
  v_audit_action text;
begin
  -- Hold the admin permission row throughout the mutation.
  perform 1 from public.admin_test_access a
    join auth.users u on u.id=a.admin_id
    where a.admin_id=v_admin and a.enabled and u.email_confirmed_at is not null
    and not exists (select 1 from public.ride_test_access r where r.rider_id=v_admin)
    and not exists (select 1 from public.driver_test_access d where d.driver_id=v_admin)
    for update of a;
  if not found then return 'not_approved'; end if;
  if p_target_id is null or p_role is null or p_role not in ('rider','driver')
    or p_action is null or p_action not in ('approve','enable','disable') then
    return 'invalid_request';
  end if;
  if p_target_id=v_admin then return 'role_conflict'; end if;

  -- Serialize grants for the same target across distinct admins and roles.
  -- NO KEY UPDATE is compatible with ordinary foreign-key key-share locks.
  select email_confirmed_at is not null into v_confirmed from auth.users
    where id=p_target_id for no key update;
  if not found then return 'account_not_found'; end if;
  if exists (select 1 from public.admin_test_access a where a.admin_id=p_target_id)
    or (p_role='rider' and exists (select 1 from public.driver_test_access d where d.driver_id=p_target_id))
    or (p_role='driver' and exists (select 1 from public.ride_test_access r where r.rider_id=p_target_id))
    then return 'role_conflict'; end if;
  if p_action<>'disable' and v_confirmed is distinct from true then
    return 'account_not_confirmed';
  end if;

  if p_role='rider' then
    select enabled into v_current from public.ride_test_access
      where rider_id=p_target_id for update;
    v_exists:=found;
  else
    select enabled into v_current from public.driver_test_access
      where driver_id=p_target_id for update;
    v_exists:=found;
  end if;

  if p_action='approve' then
    if v_exists then return 'already_registered'; end if;
    if p_role='rider' then
      insert into public.ride_test_access(rider_id,enabled) values(p_target_id,true);
    else
      insert into public.driver_test_access(driver_id,enabled,available) values(p_target_id,true,false);
    end if;
    v_audit_action:='approved';
  else
    if not v_exists then return 'not_registered'; end if;
    v_new:=p_action='enable';
    if v_current=v_new then return 'no_change'; end if;
    if not v_new then
      -- A waiting test request is open, as are all three assigned stages.
      -- 0008 leaves base status test_requested; completed assignments close it.
      if p_role='rider' and exists (
        select 1 from public.ride_requests r
        where r.rider_id=p_target_id and r.is_test and r.status='test_requested'
          and r.close_status is null
          and not exists (select 1 from public.driver_test_assignments a
            where a.ride_id=r.id and a.status in ('test_completed','test_cancelled','test_ended_early'))
      ) then return 'has_open_ride'; end if;
      if p_role='driver' and exists (
        select 1 from public.driver_test_assignments a
        join public.ride_requests r on r.id=a.ride_id
        where a.driver_id=p_target_id and r.is_test
          and a.status in ('test_accepted','test_arrived','test_in_progress')
      ) then return 'has_open_ride'; end if;
    end if;

    if p_role='rider' then
      update public.ride_test_access set enabled=v_new where rider_id=p_target_id;
    else
      -- Never re-enable availability automatically.
      update public.driver_test_access set enabled=v_new,available=false where driver_id=p_target_id;
    end if;
    v_audit_action:=case when v_new then 'enabled' else 'disabled' end;
  end if;

  -- Atomic: either both the role change and audit row commit, or neither does.
  insert into public.admin_test_audit(admin_id,target_id,target_role,action)
    values(v_admin,p_target_id,p_role,v_audit_action);
  return v_audit_action;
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
revoke all on function public.deligo_admin_manage_test_account(uuid,text,text) from public, anon, authenticated;
grant execute on function public.deligo_admin_manage_test_account(uuid,text,text) to authenticated;
revoke all on function public.deligo_admin_test_snapshot() from public, anon, authenticated;
grant execute on function public.deligo_admin_test_snapshot() to authenticated;
commit;
