begin;
DO $verify$
declare v_partner uuid; v_admin uuid; v_rider uuid; v_driver uuid; v_nonce uuid:=gen_random_uuid(); v_ticket uuid; v_revision uuid; v_result text;
begin
  select p.owner_id into v_partner from public.deligo_test_partners p where public.deligo_partner_user_allowed(p.owner_id)
    and (select count(*) from public.deligo_test_support_ticket s where s.owner_id=p.owner_id and s.status<>'resolved')<5
    and (select count(*) from public.deligo_test_support_ticket s where s.owner_id=p.owner_id and s.created_at>clock_timestamp()-interval '1 hour')<3 limit 1;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id where a.enabled and u.email_confirmed_at is not null and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id) and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id) limit 1;
  select rider_id into v_rider from public.ride_test_access where public.deligo_trip_rider_allowed(rider_id) limit 1;
  select driver_id into v_driver from public.driver_test_access where public.deligo_trip_driver_allowed(driver_id) limit 1;
  if v_partner is null or v_admin is null then raise exception 'Eligible existing test partner or admin missing'; end if;
  if has_function_privilege('anon','public.deligo_support_create(uuid,uuid,text,text)','EXECUTE') or has_function_privilege('anon','public.deligo_admin_support_list()','EXECUTE') or has_function_privilege('authenticated','public.deligo_support_role()','EXECUTE') then raise exception 'Unexpected public permissions'; end if;
  perform set_config('request.jwt.claim.sub',v_partner::text,true);
  if public.deligo_support_role() is distinct from 'partner' then raise exception 'Partner denied'; end if;
  if public.deligo_support_create(v_nonce,gen_random_uuid(),'restaurant','temporary verification ticket') is distinct from 'invalid_ride' then raise exception 'Partner ride ID not rejected'; end if;
  if public.deligo_support_create(v_nonce,null,'restaurant','temporary verification ticket') is distinct from 'created' then raise exception 'Create failed'; end if;
  if public.deligo_support_create(v_nonce,null,'restaurant','temporary verification ticket') is distinct from 'created' then raise exception 'Idempotency failed'; end if;
  select id,revision into v_ticket,v_revision from public.deligo_test_support_ticket where owner_id=v_partner and client_id=v_nonce;
  if v_ticket is null or not (public.deligo_support_my_tickets() @> jsonb_build_array(jsonb_build_object('id',v_ticket))) then raise exception 'Owner listing failed'; end if;
  if (public.deligo_admin_support_list()->>'approved')::boolean is distinct from false then raise exception 'Partner reached admin'; end if;
  if public.deligo_admin_support_update(v_ticket,v_revision,'resolved','temporary reply') is distinct from 'not_approved' then raise exception 'Partner could update admin'; end if;
  if v_rider is not null then
    perform set_config('request.jwt.claim.sub',v_rider::text,true);
    if public.deligo_support_role() is distinct from 'rider' or public.deligo_support_my_tickets() @> jsonb_build_array(jsonb_build_object('id',v_ticket)) then raise exception 'Rider regression or cross-owner leak'; end if;
  end if;
  if v_driver is not null then
    perform set_config('request.jwt.claim.sub',v_driver::text,true);
    if public.deligo_support_role() is distinct from 'driver' or public.deligo_support_my_tickets() @> jsonb_build_array(jsonb_build_object('id',v_ticket)) then raise exception 'Driver regression or cross-owner leak'; end if;
  end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  if (public.deligo_admin_support_list()->>'approved')::boolean is distinct from true then raise exception 'Admin denied'; end if;
  if not (public.deligo_admin_support_list()->'tickets' @> jsonb_build_array(jsonb_build_object('id',v_ticket,'owner_role','partner'))) then raise exception 'Admin list failed'; end if;
  if public.deligo_admin_support_update(v_ticket,v_revision,'resolved','temporary reply') is distinct from 'updated' then raise exception 'Admin update failed'; end if;
  perform set_config('request.jwt.claim.sub',v_partner::text,true);
  if not (public.deligo_support_my_tickets() @> jsonb_build_array(jsonb_build_object('id',v_ticket,'status','resolved','reply','temporary reply'))) then raise exception 'Reply not visible'; end if;
end $verify$;
rollback;
select 'step49 support checks passed (test data rolled back)' as result;
