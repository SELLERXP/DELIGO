-- Optional rollback-only SQL regression on Deligo-Dev; no actual FCM send.
begin;
do $$
declare u uuid; driver uuid; f text:='fictional-test-'||gen_random_uuid()::text; v_notice uuid;
  v_delivery uuid; v_claim uuid; jobs jsonb; found_target jsonb;
begin
  if has_table_privilege('authenticated','public.deligo_test_push_devices','SELECT')
    or has_table_privilege('authenticated','public.deligo_test_push_deliveries','INSERT')
    or has_function_privilege('authenticated','public.deligo_claim_test_push()','EXECUTE')
    or has_function_privilege('anon','public.deligo_register_test_push(text,text,integer)','EXECUTE')
    then raise exception 'Unsafe push grants';end if;
  select r.rider_id into u from public.ride_test_access r
    where r.enabled and public.deligo_push_account_allowed(r.rider_id,'rider','account_approved') limit 1;
  select d.driver_id into driver from public.driver_test_access d
    where d.enabled and public.deligo_push_account_allowed(d.driver_id,'driver','account_approved') limit 1;
  if u is null or driver is null then raise exception 'Need approved rider and driver';end if;
  perform set_config('request.jwt.claim.sub',u::text,true);
  if public.deligo_register_test_push('driver',f,0)<>'not_approved' then raise exception 'Role escalation';end if;
  if public.deligo_register_test_push('rider',f,0)<>'registered' then raise exception 'Rider enrollment failed';end if;
  if public.deligo_register_test_push('rider',f,1)<>'registered' then raise exception 'Refresh failed';end if;
  if (select count(*) from public.deligo_test_push_devices where fid=f)<>1 then raise exception 'Duplicate device';end if;
  update public.deligo_test_push_config set enabled=true where singleton;
  -- Isolated fake account event; transaction rolls back before pg_net can send.
  insert into public.deligo_test_notifications(recipient_id,recipient_role,event_key,event_type)
    values(u,'rider','dev-push-check:'||gen_random_uuid(),'account_approved') returning id into v_notice;
  select q.id into v_delivery from public.deligo_test_push_deliveries q
    join public.deligo_test_push_devices d on d.id=q.device_id where q.notice_id=v_notice and d.fid=f;
  if v_delivery is null then raise exception 'No queued delivery';end if;
  -- Claim may take other queued rows too, but all updates roll back.
  jobs:=public.deligo_claim_test_push();
  -- Direct fixture claim is deterministic even if queue contains more than 5 existing jobs.
  if not exists(select 1 from jsonb_array_elements(jobs) x where x->>'id'=v_delivery::text) then
    update public.deligo_test_push_deliveries set status='processing',attempts=1,
      claim_key=gen_random_uuid(),lease_until=clock_timestamp()+interval '60 seconds' where id=v_delivery;
  end if;
  select claim_key into v_claim from public.deligo_test_push_deliveries where id=v_delivery;
  found_target:=public.deligo_validate_test_push(v_delivery,v_claim);
  if found_target->>'fid' is distinct from f then raise exception 'Claim validation failed';end if;
  if public.deligo_finish_test_push(v_delivery,gen_random_uuid(),'sent')<>'not_found' then raise exception 'Wrong claim accepted';end if;
  if public.deligo_finish_test_push(v_delivery,v_claim,'retry')<>'finished'
    or not exists(select 1 from public.deligo_test_push_deliveries where id=v_delivery and status='pending' and attempts=1)
    then raise exception 'Retry failed';end if;
  perform set_config('request.jwt.claim.sub',driver::text,true);
  perform public.deligo_unregister_test_push('rider',f);
  if not exists(select 1 from public.deligo_test_push_devices where fid=f and recipient_id=u) then raise exception 'Cross-account deletion';end if;
  perform set_config('request.jwt.claim.sub',u::text,true);
  if public.deligo_unregister_test_push('rider',f)<>'unregistered' then raise exception 'Unregister failed';end if;
  if exists(select 1 from public.deligo_test_push_devices where fid=f)
    or exists(select 1 from public.deligo_test_push_deliveries where id=v_delivery)
    then raise exception 'Revoked device retained';end if;
end;
$$;
rollback;
select 'push_checks_ok' as verification;
