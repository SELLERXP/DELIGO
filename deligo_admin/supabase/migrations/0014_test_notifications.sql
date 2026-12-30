-- DELIGO DEV 15: persistent private in-app notifications + Supabase Realtime.
-- Requires 0013. Does not replace booking, pricing, lifecycle or onboarding RPCs.
begin;
create table if not exists public.deligo_test_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references auth.users(id) on delete cascade,
  recipient_role text not null check(recipient_role in ('rider','driver','admin')),
  event_key text not null check(char_length(event_key) between 1 and 180),
  event_type text not null check(event_type in (
    'request_saved','new_offer','accepted','arrived','in_progress','completed','released',
    'cancelled','ended_early','application_waiting','application_submitted',
    'upload_allowed','account_approved','account_enabled','account_disabled','application_rejected'
  )),
  service_kind text check(service_kind in ('ride','parcel')),
  -- No ride FK: advancing already holds the assignment lock, and cancellation
  -- locks request then assignment. A FK key-share lock here would invert that order.
  request_id uuid,
  created_at timestamptz not null default clock_timestamp(),
  read_at timestamptz,
  unique(recipient_id,recipient_role,event_key),
  check((request_id is null and service_kind is null) or (request_id is not null and service_kind is not null))
);
create index if not exists deligo_test_notifications_inbox_idx
  on public.deligo_test_notifications(recipient_id,recipient_role,created_at desc,id);
alter table public.deligo_test_notifications enable row level security;
revoke all on public.deligo_test_notifications from public, anon, authenticated;
grant select on public.deligo_test_notifications to authenticated;

-- Only the authentic recipient can see the row. Role conflicts fail closed.
-- Account notices remain visible to a confirmed disabled/applicant account;
-- order notices require current approved access.
create or replace function public.deligo_can_read_test_notification(p_recipient uuid,p_role text,p_event text)
returns boolean language sql stable security definer set search_path=''
as $$
  select coalesce(p_recipient=auth.uid() and exists(
    select 1 from auth.users u where u.id=p_recipient and u.email_confirmed_at is not null
  ) and case p_role
    when 'admin' then public.deligo_is_test_admin()
    when 'rider' then not exists(select 1 from public.driver_test_access d where d.driver_id=p_recipient)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=p_recipient)
      and exists(select 1 from public.ride_test_access r where r.rider_id=p_recipient
        and (r.enabled or p_event in ('account_approved','account_enabled','account_disabled')))
    when 'driver' then not exists(select 1 from public.ride_test_access r where r.rider_id=p_recipient)
      and not exists(select 1 from public.admin_test_access a where a.admin_id=p_recipient)
      and (
        exists(select 1 from public.driver_test_access d where d.driver_id=p_recipient and d.enabled)
        or (p_event in ('upload_allowed','account_approved','account_enabled','account_disabled','application_rejected')
          and (exists(select 1 from public.driver_test_access d where d.driver_id=p_recipient)
            or exists(select 1 from public.driver_test_applications a where a.driver_id=p_recipient)))
      )
    else false end,false);
$$;
revoke all on function public.deligo_can_read_test_notification(uuid,text,text) from public,anon,authenticated;
grant execute on function public.deligo_can_read_test_notification(uuid,text,text) to authenticated;
drop policy if exists deligo_notification_owner_read on public.deligo_test_notifications;
create policy deligo_notification_owner_read on public.deligo_test_notifications
  for select to authenticated using(public.deligo_can_read_test_notification(recipient_id,recipient_role,event_type));
-- Explicit restrictive guard protects against future additional permissive policies.
drop policy if exists deligo_notification_read_guard on public.deligo_test_notifications;
create policy deligo_notification_read_guard on public.deligo_test_notifications
  as restrictive for select to authenticated using(public.deligo_can_read_test_notification(recipient_id,recipient_role,event_type));

-- Grant only a narrow mark-read RPC, never arbitrary updates.
create or replace function public.deligo_mark_test_notifications_read(p_role text,p_ids uuid[])
returns integer language plpgsql security definer set search_path=''
as $$
declare v_count integer;
begin
  if auth.uid() is null or p_role is null or p_role not in ('rider','driver','admin')
    or p_ids is null or cardinality(p_ids) not between 1 and 50 then return 0; end if;
  update public.deligo_test_notifications n
    set read_at=clock_timestamp()
    where n.recipient_id=auth.uid() and n.recipient_role=p_role and n.id=any(p_ids)
      and n.read_at is null and public.deligo_can_read_test_notification(n.recipient_id,n.recipient_role,n.event_type);
  get diagnostics v_count=row_count;
  return v_count;
end;
$$;
revoke all on function public.deligo_mark_test_notifications_read(text,uuid[]) from public,anon,authenticated;
grant execute on function public.deligo_mark_test_notifications_read(text,uuid[]) to authenticated;

-- Internal helpers: only SQL triggers can publish. No client-controlled title,
-- recipient address, phone, location, amount, or recipient metadata is included.
create or replace function public.deligo_emit_test_notice(
  p_recipient uuid,p_role text,p_key text,p_event text,p_service text,p_request uuid)
returns void language sql security definer set search_path=''
as $$
  insert into public.deligo_test_notifications(recipient_id,recipient_role,event_key,event_type,service_kind,request_id)
    values(p_recipient,p_role,p_key,p_event,p_service,p_request)
    on conflict(recipient_id,recipient_role,event_key) do nothing;
$$;
revoke all on function public.deligo_emit_test_notice(uuid,text,text,text,text,uuid) from public,anon,authenticated;

-- A new offer is an informational event, not a reservation or a dispatch.
-- Drivers becoming available later still see the existing normal offers list.
create or replace function public.deligo_notify_test_offer(p_request uuid,p_key text,p_exclude uuid)
returns void language sql security definer set search_path=''
as $$
  insert into public.deligo_test_notifications(recipient_id,recipient_role,event_key,event_type,service_kind,request_id)
  select d.driver_id,'driver',p_key,'new_offer',r.service_kind,r.id
    from public.ride_requests r
    join public.ride_test_access allowed on allowed.rider_id=r.rider_id and allowed.enabled
    cross join public.driver_test_access d
    join auth.users u on u.id=d.driver_id
    where r.id=p_request and r.is_test and r.status='test_requested' and r.close_status is null
      and d.enabled and d.available and u.email_confirmed_at is not null and d.driver_id<>r.rider_id
      and (p_exclude is null or d.driver_id<>p_exclude)
      and not exists(select 1 from public.ride_test_access x where x.rider_id=d.driver_id)
      and not exists(select 1 from public.admin_test_access x where x.admin_id=d.driver_id)
      and not exists(select 1 from public.driver_test_assignments a where a.driver_id=d.driver_id
        and a.status in ('test_accepted','test_arrived','test_in_progress'))
      and not exists(select 1 from public.driver_test_assignments a where a.ride_id=r.id
        and a.status in ('test_accepted','test_arrived','test_in_progress','test_completed','test_cancelled','test_ended_early'))
    on conflict(recipient_id,recipient_role,event_key) do nothing;
$$;
revoke all on function public.deligo_notify_test_offer(uuid,text,uuid) from public,anon,authenticated;

create or replace function public.deligo_notify_test_request()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_key text;v_event text;v_driver uuid;
begin
  if new.is_test is distinct from true then return new; end if;
  if tg_op='INSERT' then
    perform public.deligo_emit_test_notice(new.rider_id,'rider','request:'||new.id||':saved',
      'request_saved',new.service_kind,new.id);
    perform public.deligo_notify_test_offer(new.id,'offer:'||new.id||':created',null);
  elsif new.close_status is distinct from old.close_status and new.close_status in ('test_cancelled','test_ended_early') then
    v_key:='request:'||new.id||':'||new.close_status;
    v_event:=case new.close_status when 'test_cancelled' then 'cancelled' else 'ended_early' end;
    perform public.deligo_emit_test_notice(new.rider_id,'rider',v_key,v_event,new.service_kind,new.id);
    select a.driver_id into v_driver from public.driver_test_assignments a
      where a.ride_id=new.id and a.status=new.close_status limit 1;
    if v_driver is not null then
      perform public.deligo_emit_test_notice(v_driver,'driver',v_key,v_event,new.service_kind,new.id);
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.deligo_notify_test_request() from public,anon,authenticated;
drop trigger if exists deligo_notify_test_request on public.ride_requests;
create trigger deligo_notify_test_request after insert or update of close_status on public.ride_requests
  for each row execute function public.deligo_notify_test_request();

-- Status UPDATE triggers ignore retries that do not change state.
-- Cancellation/early-end are emitted once by the request trigger, after
-- the assignment has moved to its terminal state in the same transaction.
create or replace function public.deligo_notify_test_assignment()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_request public.ride_requests%rowtype;v_key text;v_event text;
begin
  if tg_op='UPDATE' then
    if new.status is not distinct from old.status then return new; end if;
  end if;
  v_event:=case new.status
    when 'test_accepted' then 'accepted'
    when 'test_arrived' then 'arrived'
    when 'test_in_progress' then 'in_progress'
    when 'test_completed' then 'completed'
    when 'test_released' then 'released'
    else null end;
  if v_event is null then return new; end if;
  select * into v_request from public.ride_requests where id=new.ride_id and is_test;
  if not found then return new; end if;
  v_key:='assignment:'||new.id||':'||new.status;
  perform public.deligo_emit_test_notice(v_request.rider_id,'rider',v_key,v_event,v_request.service_kind,v_request.id);
  perform public.deligo_emit_test_notice(new.driver_id,'driver',v_key,v_event,v_request.service_kind,v_request.id);
  if new.status='test_released' then
    perform public.deligo_notify_test_offer(v_request.id,'offer:'||v_request.id||':'||new.id,new.driver_id);
  end if;
  return new;
end;
$$;
revoke all on function public.deligo_notify_test_assignment() from public,anon,authenticated;
drop trigger if exists deligo_notify_test_assignment on public.driver_test_assignments;
create trigger deligo_notify_test_assignment after insert or update of status on public.driver_test_assignments
  for each row execute function public.deligo_notify_test_assignment();

-- Admin notice: new driver application or submitted documents. The event
-- contains no name, document path or document contents. The internal dedup key
-- contains the application ID, already visible to authorized administrators.
create or replace function public.deligo_notify_test_application()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_event text;
begin
  if tg_op='UPDATE' then
    if new.status is not distinct from old.status then return new; end if;
  end if;
  v_event:=case new.status when 'waiting' then 'application_waiting'
    when 'submitted' then 'application_submitted' else null end;
  if v_event is null then return new;end if;
  insert into public.deligo_test_notifications(recipient_id,recipient_role,event_key,event_type)
    select a.admin_id,'admin','application:'||new.driver_id||':'||new.status,v_event
    from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.enabled and u.email_confirmed_at is not null
      and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
      and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id)
    on conflict(recipient_id,recipient_role,event_key) do nothing;
  return new;
end;
$$;
revoke all on function public.deligo_notify_test_application() from public,anon,authenticated;
drop trigger if exists deligo_notify_test_application on public.driver_test_applications;
create trigger deligo_notify_test_application after insert or update of status on public.driver_test_applications
  for each row execute function public.deligo_notify_test_application();

-- Existing authorized admin actions already write an audit record. Hook
-- that record rather than duplicating onboarding or management business logic.
create or replace function public.deligo_notify_test_audit()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_event text;
begin
  if new.target_role not in ('rider','driver') then return new; end if;
  v_event:=case new.action when 'approved' then 'account_approved'
    when 'enabled' then 'account_enabled' when 'disabled' then 'account_disabled'
    when 'upload_allowed' then 'upload_allowed'
    when 'application_rejected' then 'application_rejected' else null end;
  if v_event is not null then
    perform public.deligo_emit_test_notice(new.target_id,new.target_role,'audit:'||new.id,
      v_event,null,null);
  end if;
  return new;
end;
$$;
revoke all on function public.deligo_notify_test_audit() from public,anon,authenticated;
drop trigger if exists deligo_notify_test_audit on public.admin_test_audit;
create trigger deligo_notify_test_audit after insert on public.admin_test_audit
  for each row execute function public.deligo_notify_test_audit();

-- Realtime clients receive only INSERT/UPDATE records readable under RLS.
-- Do not subscribe to DELETE or enable replica identity FULL.
do $$
begin
  if not exists(select 1 from pg_publication where pubname='supabase_realtime') then
    raise exception 'Missing Supabase Realtime publication';
  end if;
  if not exists(select 1 from pg_publication_tables
      where pubname='supabase_realtime' and schemaname='public' and tablename='deligo_test_notifications') then
    alter publication supabase_realtime add table public.deligo_test_notifications;
  end if;
end;
$$;
commit;
