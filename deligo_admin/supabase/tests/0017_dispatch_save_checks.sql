-- Rollback-only in Deligo-Dev; stop driver location sharing before testing.
begin;
do $$
declare a uuid; r uuid; c jsonb; first_revision uuid; result_text text;
begin
  if has_function_privilege('anon','public.deligo_admin_set_dispatch(uuid,boolean,integer,integer,integer)','EXECUTE')
    or not has_function_privilege('authenticated','public.deligo_admin_set_dispatch(uuid,boolean,integer,integer,integer)','EXECUTE')
    or has_table_privilege('authenticated','public.deligo_test_dispatch_config','UPDATE') then
    raise exception 'Unexpected dispatch permissions';
  end if;
  select x.admin_id into a from public.admin_test_access x join auth.users u on u.id=x.admin_id
    where x.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.driver_test_access d where d.driver_id=x.admin_id)
    and not exists(select 1 from public.ride_test_access y where y.rider_id=x.admin_id)
    limit 1;
  select x.rider_id into r from public.ride_test_access x where x.enabled
    and not exists(select 1 from public.admin_test_access y where y.admin_id=x.rider_id)
    limit 1;
  if a is null or r is null then raise exception 'Need separate test admin and rider'; end if;
  perform set_config('request.jwt.claim.sub',r::text,true);
  if public.deligo_admin_set_dispatch(gen_random_uuid(),true,3,12,30) is distinct from 'not_approved' then
    raise exception 'Unauthorized save accepted';
  end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  c:=public.deligo_admin_dispatch_settings();
  first_revision:=(c->>'revision')::uuid;
  result_text:=public.deligo_admin_set_dispatch(first_revision,true,3,12,30);
  if result_text is distinct from 'updated' then raise exception 'Enable: %',result_text; end if;
  if public.deligo_admin_set_dispatch(first_revision,false,3,12,30) is distinct from 'version_changed' then
    raise exception 'Stale revision accepted';
  end if;
  c:=public.deligo_admin_dispatch_settings();
  if c->>'enabled' is distinct from 'true' then raise exception 'Enable not persisted'; end if;
  result_text:=public.deligo_admin_set_dispatch((c->>'revision')::uuid,false,3,12,30);
  if result_text is distinct from 'updated' then raise exception 'Disable: %',result_text; end if;
  if public.deligo_admin_dispatch_settings()->>'enabled' is distinct from 'false'
    or exists(select 1 from public.deligo_test_driver_presence) then
    raise exception 'Disable not persisted or positions remain';
  end if;
end;
$$;
rollback;
select 'STEP19_ADMIN_SAVE_OK' as verification;
