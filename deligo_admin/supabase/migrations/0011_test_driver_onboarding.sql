-- Deligo DEV 12: confirmed self-registration and PRIVATE demo-document onboarding.
-- Requires 0010. No real identity documents, production verification or payments.
begin;
create table if not exists public.driver_test_applications (
  driver_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check(char_length(display_name) between 2 and 60),
  status text not null default 'waiting' check(status in ('waiting','draft','submitted','approved','rejected')),
  created_at timestamptz not null default now(),
  opened_at timestamptz,
  opened_by uuid,
  submitted_at timestamptz,
  reviewed_at timestamptz,
  reviewed_by uuid
);
alter table public.driver_test_applications enable row level security;
revoke all on table public.driver_test_applications from public, anon, authenticated;
alter table public.admin_test_audit drop constraint if exists admin_test_audit_action_check;
alter table public.admin_test_audit drop constraint if exists deligo_admin_audit_action_check;
alter table public.admin_test_audit add constraint deligo_admin_audit_action_check check (
  action in ('approved','enabled','disabled','upload_allowed','application_rejected')
);

-- Unique private bucket. Fail rather than silently reuse a differently configured bucket.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('deligo-driver-demo-docs','deligo-driver-demo-docs',false,262144,array['image/png']::text[])
on conflict(id) do nothing;
do $$
begin
  if not exists(select 1 from storage.buckets where id='deligo-driver-demo-docs'
    and public=false and file_size_limit=262144 and allowed_mime_types=array['image/png']::text[])
  then raise exception 'Demo bucket exists with unexpected settings'; end if;
end;
$$;

create or replace function public.deligo_is_test_admin()
returns boolean language sql security definer set search_path='' stable
as $$
  select exists(
    select 1 from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.admin_id=auth.uid() and a.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
      and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id)
  );
$$;

-- The only allowed upload names are three immutable PNG slots in the
-- authenticated applicant's own folder. No upsert or delete access.
-- Lock draft row to serialize file insertion with submission/review.
create or replace function public.deligo_can_upload_test_doc(p_name text)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null or p_name is null or p_name not in(
    v_uid::text||'/license.png',v_uid::text||'/vehicle.png',v_uid::text||'/insurance.png'
  ) then return false; end if;
  perform 1 from public.driver_test_applications a
    join auth.users u on u.id=a.driver_id
    where a.driver_id=v_uid and a.status='draft' and u.email_confirmed_at is not null
    and not exists(select 1 from public.ride_test_access r where r.rider_id=v_uid)
    and not exists(select 1 from public.driver_test_access d where d.driver_id=v_uid)
    and not exists(select 1 from public.admin_test_access x where x.admin_id=v_uid)
    for update of a;
  return found;
end;
$$;
create or replace function public.deligo_can_read_test_doc(p_name text)
returns boolean language sql security definer set search_path='' stable
as $$
  select exists(
    select 1 from public.driver_test_applications a
      join auth.users u on u.id=a.driver_id
    where p_name in(a.driver_id::text||'/license.png',a.driver_id::text||'/vehicle.png',a.driver_id::text||'/insurance.png')
      and u.email_confirmed_at is not null
      and (a.driver_id=auth.uid() or (public.deligo_is_test_admin() and a.status in('submitted','approved','rejected')))
  );
$$;
revoke all on function public.deligo_is_test_admin() from public, anon, authenticated;
revoke all on function public.deligo_can_upload_test_doc(text) from public, anon, authenticated;
revoke all on function public.deligo_can_read_test_doc(text) from public, anon, authenticated;
grant execute on function public.deligo_is_test_admin() to authenticated;
grant execute on function public.deligo_can_upload_test_doc(text) to authenticated;
grant execute on function public.deligo_can_read_test_doc(text) to authenticated;

drop policy if exists deligo_demo_doc_insert on storage.objects;
create policy deligo_demo_doc_insert on storage.objects for insert to authenticated
  with check(bucket_id='deligo-driver-demo-docs' and public.deligo_can_upload_test_doc(name));
drop policy if exists deligo_demo_doc_select on storage.objects;
create policy deligo_demo_doc_select on storage.objects for select to authenticated
  using(bucket_id='deligo-driver-demo-docs' and public.deligo_can_read_test_doc(name));
-- Restrictive guards protect this bucket even if future broad permissive
-- storage policies are added elsewhere. Other buckets are unchanged.
drop policy if exists deligo_demo_doc_insert_guard on storage.objects;
create policy deligo_demo_doc_insert_guard on storage.objects as restrictive for insert to authenticated
  with check(bucket_id<>'deligo-driver-demo-docs' or
    (auth.uid() is not null and public.deligo_can_upload_test_doc(name)));
drop policy if exists deligo_demo_doc_select_guard on storage.objects;
create policy deligo_demo_doc_select_guard on storage.objects as restrictive for select to authenticated
  using(bucket_id<>'deligo-driver-demo-docs' or
    (auth.uid() is not null and public.deligo_can_read_test_doc(name)));
drop policy if exists deligo_demo_doc_anon_insert_guard on storage.objects;
create policy deligo_demo_doc_anon_insert_guard on storage.objects as restrictive for insert to anon
  with check(bucket_id<>'deligo-driver-demo-docs');
drop policy if exists deligo_demo_doc_anon_select_guard on storage.objects;
create policy deligo_demo_doc_anon_select_guard on storage.objects as restrictive for select to anon
  using(bucket_id<>'deligo-driver-demo-docs');
drop policy if exists deligo_demo_doc_update_guard on storage.objects;
create policy deligo_demo_doc_update_guard on storage.objects as restrictive for update to public
  using(bucket_id<>'deligo-driver-demo-docs') with check(bucket_id<>'deligo-driver-demo-docs');
drop policy if exists deligo_demo_doc_delete_guard on storage.objects;
create policy deligo_demo_doc_delete_guard on storage.objects as restrictive for delete to public
  using(bucket_id<>'deligo-driver-demo-docs');

-- Only metadata is inspected. Storage API owns the object writes.
create or replace function public.deligo_test_doc_slots(p_driver uuid)
returns jsonb language sql security definer set search_path='' stable
as $$
  select coalesce(jsonb_agg(q.slot order by q.slot),'[]'::jsonb) from (
    select unnest(array['license','vehicle','insurance']) as slot
  ) q
  where exists(select 1 from storage.objects o where o.bucket_id='deligo-driver-demo-docs'
    and o.name=p_driver::text||'/'||q.slot||'.png'
    and o.metadata->>'mimetype'='image/png'
    and case when coalesce(o.metadata->>'size','') ~ '^[0-9]{1,9}$'
      then (o.metadata->>'size')::bigint between 1 and 262144 else false end)
$$;
revoke all on function public.deligo_test_doc_slots(uuid) from public, anon, authenticated;

create or replace function public.deligo_driver_application_status()
returns jsonb language plpgsql security definer set search_path='' stable
as $$
declare v_uid uuid:=auth.uid(); v_app public.driver_test_applications%rowtype;
begin
  if v_uid is null or not exists(select 1 from auth.users u where u.id=v_uid and u.email_confirmed_at is not null)
    or exists(select 1 from public.admin_test_access a where a.admin_id=v_uid)
    or exists(select 1 from public.ride_test_access r where r.rider_id=v_uid)
  then return jsonb_build_object('status','unavailable'); end if;
  if exists(select 1 from public.driver_test_access d where d.driver_id=v_uid)
    then return jsonb_build_object('status','existing_driver'); end if;
  select * into v_app from public.driver_test_applications a where a.driver_id=v_uid;
  if not found then return jsonb_build_object('status','none'); end if;
  return jsonb_build_object('status',v_app.status,'display_name',v_app.display_name,
    'slots',public.deligo_test_doc_slots(v_uid));
end;
$$;

-- A confirmed account can file one small request, but cannot consume storage
-- until an authorized admin explicitly opens its upload slots.
create or replace function public.deligo_driver_request_application(p_name text)
returns text language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid();
begin
  if v_uid is null or p_name is null or char_length(btrim(p_name)) not between 2 and 60
    then return 'invalid_request'; end if;
  perform 1 from auth.users u where u.id=v_uid and u.email_confirmed_at is not null for no key update;
  if not found then return 'not_confirmed'; end if;
  if exists(select 1 from public.admin_test_access a where a.admin_id=v_uid)
    or exists(select 1 from public.ride_test_access r where r.rider_id=v_uid)
    or exists(select 1 from public.driver_test_access d where d.driver_id=v_uid)
    then return 'role_conflict'; end if;
  insert into public.driver_test_applications(driver_id,display_name)
    values(v_uid,btrim(p_name)) on conflict(driver_id) do nothing;
  if not found then return 'already_requested'; end if;
  return 'requested';
end;
$$;

create or replace function public.deligo_driver_submit_application()
returns text language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_status text;
begin
  if v_uid is null or not exists(select 1 from auth.users u where u.id=v_uid and u.email_confirmed_at is not null)
    then return 'not_confirmed'; end if;
  if exists(select 1 from public.admin_test_access a where a.admin_id=v_uid)
    or exists(select 1 from public.ride_test_access r where r.rider_id=v_uid)
    or exists(select 1 from public.driver_test_access d where d.driver_id=v_uid)
    then return 'role_conflict'; end if;
  select status into v_status from public.driver_test_applications where driver_id=v_uid for update;
  if not found then return 'unavailable'; end if;
  if v_status='submitted' then return 'submitted'; end if;
  if v_status<>'draft' then return 'stage_changed'; end if;
  if jsonb_array_length(public.deligo_test_doc_slots(v_uid))<>3 then return 'missing_documents'; end if;
  update public.driver_test_applications set status='submitted',submitted_at=clock_timestamp() where driver_id=v_uid;
  return 'submitted';
end;
$$;

create or replace function public.deligo_admin_applications()
returns jsonb language plpgsql security definer set search_path='' stable
as $$
declare v_result jsonb;
begin
  if not public.deligo_is_test_admin() then return jsonb_build_object('approved',false); end if;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.priority,q.created_at desc,q.driver_id),'[]'::jsonb)
    into v_result from (
      select a.driver_id,a.display_name,a.status,a.created_at,a.submitted_at,a.reviewed_at,
        public.deligo_test_doc_slots(a.driver_id) as slots,
        case a.status when 'waiting' then 0 when 'submitted' then 1 when 'draft' then 2 else 3 end as priority
      from public.driver_test_applications a
      order by priority,a.created_at desc,a.driver_id limit 50
    ) q;
  return jsonb_build_object('approved',true,'applications',v_result);
end;
$$;

create or replace function public.deligo_admin_review_application(p_driver uuid,p_action text)
returns text language plpgsql security definer set search_path=''
as $$
declare v_admin uuid:=auth.uid(); v_status text; v_name text; v_audit text;
begin
  perform 1 from public.admin_test_access a where a.admin_id=v_admin and a.enabled for update;
  if not found or not public.deligo_is_test_admin() then return 'not_approved'; end if;
  if p_driver is null or p_action is null or p_action not in('allow_upload','approve','reject')
    then return 'invalid_request'; end if;
  perform 1 from auth.users u where u.id=p_driver and u.email_confirmed_at is not null for no key update;
  if not found then return 'not_confirmed'; end if;
  if exists(select 1 from public.admin_test_access a where a.admin_id=p_driver)
    or exists(select 1 from public.ride_test_access r where r.rider_id=p_driver)
    or exists(select 1 from public.driver_test_access d where d.driver_id=p_driver)
    then return 'role_conflict'; end if;
  select status,display_name into v_status,v_name from public.driver_test_applications where driver_id=p_driver for update;
  if not found then return 'unavailable'; end if;
  if p_action='allow_upload' then
    if v_status<>'waiting' then return 'stage_changed'; end if;
    update public.driver_test_applications set status='draft',opened_at=clock_timestamp(),opened_by=v_admin where driver_id=p_driver;
    v_audit:='upload_allowed';
  elsif p_action='approve' then
    if v_status<>'submitted' then return 'stage_changed'; end if;
    if jsonb_array_length(public.deligo_test_doc_slots(p_driver))<>3 then return 'missing_documents'; end if;
    insert into public.driver_test_access(driver_id,enabled,available) values(p_driver,true,false);
    update public.profiles set display_name=v_name where id=p_driver;
    update public.driver_test_applications set status='approved',reviewed_at=clock_timestamp(),reviewed_by=v_admin where driver_id=p_driver;
    v_audit:='approved';
  else
    if v_status not in('waiting','draft','submitted') then return 'stage_changed'; end if;
    update public.driver_test_applications set status='rejected',reviewed_at=clock_timestamp(),reviewed_by=v_admin where driver_id=p_driver;
    v_audit:='application_rejected';
  end if;
  insert into public.admin_test_audit(admin_id,target_id,target_role,action) values(v_admin,p_driver,'driver',v_audit);
  return v_audit;
end;
$$;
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
  -- An application must follow its own review path, not manual approval.
  if p_action='approve' and exists (
    select 1 from public.driver_test_applications a where a.driver_id=p_target_id
  ) then return 'use_application_review'; end if;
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
revoke all on function public.deligo_driver_application_status() from public, anon, authenticated;
grant execute on function public.deligo_driver_application_status() to authenticated;
revoke all on function public.deligo_driver_request_application(text) from public, anon, authenticated;
grant execute on function public.deligo_driver_request_application(text) to authenticated;
revoke all on function public.deligo_driver_submit_application() from public, anon, authenticated;
grant execute on function public.deligo_driver_submit_application() to authenticated;
revoke all on function public.deligo_admin_applications() from public, anon, authenticated;
grant execute on function public.deligo_admin_applications() to authenticated;
revoke all on function public.deligo_admin_review_application(uuid,text) from public, anon, authenticated;
grant execute on function public.deligo_admin_review_application(uuid,text) to authenticated;
revoke all on function public.deligo_admin_manage_test_account(uuid,text,text) from public, anon, authenticated;
grant execute on function public.deligo_admin_manage_test_account(uuid,text,text) to authenticated;
commit;
