-- Deligo DEV 18B: private device registrations + short-lived push outbox.
-- Requires 0014/0015. Existing notification inbox and trip operations remain.
-- Starts OFF; register devices first, enable only after worker/secrets test.
begin;
create table if not exists public.deligo_test_push_config (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false
);
insert into public.deligo_test_push_config(singleton) values(true) on conflict do nothing;
create table if not exists public.deligo_test_push_devices (
  id uuid primary key default gen_random_uuid(),
  recipient_id uuid not null references auth.users(id) on delete cascade,
  role text not null check(role in ('rider','driver')),
  fid text not null check(char_length(fid) between 10 and 256),
  language integer not null check(language between 0 and 2),
  binding uuid not null default gen_random_uuid(),
  updated_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  unique(role,fid)
);
create index if not exists deligo_push_device_owner_idx
  on public.deligo_test_push_devices(recipient_id,role,expires_at);
create table if not exists public.deligo_test_push_deliveries (
  id uuid primary key default gen_random_uuid(),
  notice_id uuid not null references public.deligo_test_notifications(id) on delete cascade,
  device_id uuid not null references public.deligo_test_push_devices(id) on delete cascade,
  binding uuid not null,
  status text not null default 'pending' check(status in ('pending','processing','sent','failed','expired')),
  attempts integer not null default 0 check(attempts between 0 and 3),
  next_attempt_at timestamptz not null default clock_timestamp(),
  lease_until timestamptz,
  claim_key uuid,
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  finished_at timestamptz,
  unique(notice_id,device_id,binding)
);
create index if not exists deligo_push_pending_idx
 on public.deligo_test_push_deliveries(status,next_attempt_at,lease_until) where status in ('pending','processing');
alter table public.deligo_test_push_config enable row level security;
alter table public.deligo_test_push_devices enable row level security;
alter table public.deligo_test_push_deliveries enable row level security;
revoke all on public.deligo_test_push_config,public.deligo_test_push_devices,public.deligo_test_push_deliveries from public,anon,authenticated;

-- Mirror 0014 eligibility without auth.uid(): used ONLY by trusted worker/trigger.
create or replace function public.deligo_push_account_allowed(p_uid uuid,p_role text,p_event text)
returns boolean language sql stable security definer set search_path=''
as $$
  select coalesce(exists(select 1 from auth.users u where u.id=p_uid and u.email_confirmed_at is not null)
    and not exists(select 1 from public.admin_test_access a where a.admin_id=p_uid)
    and case p_role
    when 'rider' then not exists(select 1 from public.driver_test_access d where d.driver_id=p_uid)
      and exists(select 1 from public.ride_test_access r where r.rider_id=p_uid
        and (r.enabled or p_event in ('account_approved','account_enabled','account_disabled')))
    when 'driver' then not exists(select 1 from public.ride_test_access r where r.rider_id=p_uid)
      and (exists(select 1 from public.driver_test_access d where d.driver_id=p_uid and d.enabled)
        or (p_event in ('upload_allowed','account_approved','account_enabled','account_disabled','application_rejected')
          and (exists(select 1 from public.driver_test_access d where d.driver_id=p_uid)
            or exists(select 1 from public.driver_test_applications a where a.driver_id=p_uid))))
    else false end,false);
$$;
-- FIDs are opaque; never infer identity from them. A signed-in approved user
-- can enroll their current installation. Device consent is renewable for 30 d.
-- One current owner per installation+role, max five active installations/account.
create or replace function public.deligo_register_test_push(p_role text,p_fid text,p_language integer)
returns text language plpgsql security definer set search_path=''
as $$
declare u uuid:=auth.uid(); n integer; existing public.deligo_test_push_devices%rowtype;
begin
  if u is null or not public.deligo_push_account_allowed(u,p_role,'account_approved') then return 'not_approved'; end if;
  if p_fid is null or char_length(p_fid) not between 10 and 256
    or p_fid ~ '[[:space:][:cntrl:]]' or p_language is null or p_language not between 0 and 2 then return 'invalid_values'; end if;
  perform pg_advisory_xact_lock(hashtextextended(u::text,16));
  select * into existing from public.deligo_test_push_devices where role=p_role and fid=p_fid;
  if existing.id is null or existing.recipient_id<>u or existing.expires_at<=clock_timestamp() then
    select count(*) into n from public.deligo_test_push_devices
     where recipient_id=u and role=p_role and expires_at>clock_timestamp();
    if n>=5 then return 'limit_reached';end if;
  end if;
  insert into public.deligo_test_push_devices(recipient_id,role,fid,language,expires_at)
    values(u,p_role,p_fid,p_language,clock_timestamp()+interval '30 days')
    on conflict(role,fid) do update set recipient_id=excluded.recipient_id,language=excluded.language,
      binding=case when deligo_test_push_devices.recipient_id=excluded.recipient_id
        and deligo_test_push_devices.expires_at>clock_timestamp() then deligo_test_push_devices.binding else gen_random_uuid() end,
      updated_at=clock_timestamp(),expires_at=excluded.expires_at;
  return 'registered';
end;
$$;
create or replace function public.deligo_unregister_test_push(p_role text,p_fid text)
returns text language plpgsql security definer set search_path=''
as $$
begin
  if auth.uid() is null or p_role is null or p_role not in ('rider','driver') or p_fid is null then return 'invalid_values';end if;
  delete from public.deligo_test_push_devices where recipient_id=auth.uid() and role=p_role and fid=p_fid;
  return 'unregistered';
end;
$$;

-- No-op until secrets and actual wake function are configured. Do not reset
-- a real kick function on a migration rerun.
do $install$
begin
  if to_regprocedure('public.deligo_push_kick()') is null then
    execute $ddl$
      create function public.deligo_push_kick()
      returns void language plpgsql security definer set search_path=''
      as $stub$ begin return; end; $stub$
    $ddl$;
  end if;
end;
$install$;
revoke all on function public.deligo_push_kick() from public,anon,authenticated;

-- Only existing trusted notification inserts enqueue deliveries. No historic backfill.
-- Keep notification + booking safe even if the optional push transport fails.
create or replace function public.deligo_queue_test_push()
returns trigger language plpgsql security definer set search_path=''
as $$
declare inserted integer;
begin
  if new.recipient_role not in ('rider','driver')
    or not (select enabled from public.deligo_test_push_config where singleton)
    or not public.deligo_push_account_allowed(new.recipient_id,new.recipient_role,new.event_type) then return new;end if;
  insert into public.deligo_test_push_deliveries(notice_id,device_id,binding,expires_at)
    select new.id,d.id,d.binding,clock_timestamp()+interval '5 minutes'
    from public.deligo_test_push_devices d
    where d.recipient_id=new.recipient_id and d.role=new.recipient_role and d.expires_at>clock_timestamp()
    on conflict(notice_id,device_id,binding) do nothing;
  get diagnostics inserted=row_count;
  if inserted>0 then
    -- Installed by activation SQL only. Failure never prevents a ride event.
    begin perform public.deligo_push_kick();exception when others then null;end;
  end if;
  return new;
exception when others then
  -- The existing durable in-app inbox still records the event.
  return new;
end;
$$;
drop trigger if exists deligo_queue_test_push on public.deligo_test_notifications;
create trigger deligo_queue_test_push after insert on public.deligo_test_notifications
  for each row execute function public.deligo_queue_test_push();

-- Worker-only RPC. SKIP LOCKED prevents multiple workers from taking same job.
-- Return a claim, not a free-form send capability. 90 s lease, max 3 attempts.
create or replace function public.deligo_claim_test_push()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare result jsonb;
begin
  if not (select enabled from public.deligo_test_push_config where singleton) then return '[]'::jsonb;end if;
  with picked as (
    select q.id
    from public.deligo_test_push_deliveries q
    join public.deligo_test_notifications n on n.id=q.notice_id
    join public.deligo_test_push_devices d on d.id=q.device_id and d.binding=q.binding
      and d.recipient_id=n.recipient_id and d.role=n.recipient_role
    where q.expires_at>clock_timestamp() and d.expires_at>clock_timestamp() and q.attempts<3
      and ((q.status='pending' and q.next_attempt_at<=clock_timestamp())
        or (q.status='processing' and q.lease_until<=clock_timestamp()))
      and public.deligo_push_account_allowed(n.recipient_id,n.recipient_role,n.event_type)
    order by q.created_at,q.id limit 5 for update of q skip locked
  ), claimed as (
    update public.deligo_test_push_deliveries q set status='processing',attempts=q.attempts+1,
      claim_key=gen_random_uuid(),lease_until=clock_timestamp()+interval '90 seconds'
      from picked where q.id=picked.id returning q.id,q.claim_key
  )
  select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
  return result;
end;
$$;
-- Revalidate recipient, binding, account access and expiry immediately before sending.
create or replace function public.deligo_validate_test_push(p_id uuid,p_claim uuid)
returns jsonb language sql security definer set search_path=''
as $$
  select coalesce((
    select jsonb_build_object('fid',d.fid,'role',d.role,'language',d.language)
    from public.deligo_test_push_deliveries q
    join public.deligo_test_notifications n on n.id=q.notice_id
    join public.deligo_test_push_devices d on d.id=q.device_id and d.binding=q.binding
      and d.recipient_id=n.recipient_id and d.role=n.recipient_role
    where q.id=p_id and q.claim_key=p_claim and q.status='processing'
      and q.lease_until>clock_timestamp() and q.expires_at>clock_timestamp() and d.expires_at>clock_timestamp()
      and (select enabled from public.deligo_test_push_config where singleton)
      and public.deligo_push_account_allowed(n.recipient_id,n.recipient_role,n.event_type)
  ),'{}'::jsonb);
$$;
create or replace function public.deligo_finish_test_push(p_id uuid,p_claim uuid,p_result text)
returns text language plpgsql security definer set search_path=''
as $$
declare q public.deligo_test_push_deliveries%rowtype;
begin
  if p_result is null or p_result not in ('sent','retry','failed','invalid','expired') then return 'invalid_values';end if;
  if p_result='invalid' then
    -- Lock device first, the same order as user unenrollment (FK cascade).
    perform 1 from public.deligo_test_push_devices d
      join public.deligo_test_push_deliveries j on j.device_id=d.id and j.binding=d.binding
      where j.id=p_id and j.claim_key=p_claim and j.status='processing' for update of d;
  end if;
  select * into q from public.deligo_test_push_deliveries
    where id=p_id and claim_key=p_claim and status='processing' for update;
  if not found then return 'not_found';end if;
  if p_result='invalid' then
    -- Only explicit FCM UNREGISTERED errors; never revoke a newer binding.
    delete from public.deligo_test_push_devices where id=q.device_id and binding=q.binding;
    -- Device may have rebound after claim; retain a terminal state if not deleted.
    update public.deligo_test_push_deliveries set status='failed',finished_at=clock_timestamp(),claim_key=null,lease_until=null where id=p_id;
  elsif p_result='retry' and q.attempts<3 and q.expires_at>clock_timestamp()+interval '30 seconds' then
    update public.deligo_test_push_deliveries set status='pending',next_attempt_at=clock_timestamp()+make_interval(secs=>q.attempts*30),
      claim_key=null,lease_until=null where id=p_id;
  else
    update public.deligo_test_push_deliveries set status=case p_result when 'sent' then 'sent' when 'expired' then 'expired' else 'failed' end,
      finished_at=clock_timestamp(),claim_key=null,lease_until=null where id=p_id;
  end if;
  return 'finished';
end;
$$;
-- Private maintenance; separate activation schedules it after secrets are set.
create or replace function public.deligo_maintain_test_push()
returns void language plpgsql security definer set search_path=''
as $$
begin
  update public.deligo_test_push_deliveries set status='expired',finished_at=clock_timestamp(),claim_key=null,lease_until=null
    where status in ('pending','processing') and (expires_at<=clock_timestamp()
      or (attempts>=3 and (status='pending' or lease_until<=clock_timestamp())));
  delete from public.deligo_test_push_deliveries where finished_at<clock_timestamp()-interval '7 days';
  delete from public.deligo_test_push_devices where expires_at<=clock_timestamp();
  begin perform public.deligo_push_kick();exception when others then null;end;
end;
$$;
-- Internal and worker RPCs do NOT grant execute to ordinary clients.
revoke all on function public.deligo_push_account_allowed(uuid,text,text) from public,anon,authenticated;
revoke all on function public.deligo_register_test_push(text,text,integer) from public,anon,authenticated;
revoke all on function public.deligo_unregister_test_push(text,text) from public,anon,authenticated;
revoke all on function public.deligo_queue_test_push() from public,anon,authenticated;
revoke all on function public.deligo_claim_test_push() from public,anon,authenticated;
revoke all on function public.deligo_validate_test_push(uuid,uuid) from public,anon,authenticated;
revoke all on function public.deligo_finish_test_push(uuid,uuid,text) from public,anon,authenticated;
revoke all on function public.deligo_maintain_test_push() from public,anon,authenticated;
grant execute on function public.deligo_register_test_push(text,text,integer) to authenticated;
grant execute on function public.deligo_unregister_test_push(text,text) to authenticated;
grant execute on function public.deligo_claim_test_push() to service_role;
grant execute on function public.deligo_validate_test_push(uuid,uuid) to service_role;
grant execute on function public.deligo_finish_test_push(uuid,uuid,text) to service_role;
commit;
