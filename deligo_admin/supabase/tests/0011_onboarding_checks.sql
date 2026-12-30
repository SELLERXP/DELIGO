-- Optional DEV test: requires a separate confirmed new Auth user with no roles
-- or application, plus a confirmed approved admin. Uses no direct object writes.
-- All application/audit mutations roll back.
begin;
do $$
declare
  v_admin uuid;
  v_candidate uuid;
  v_path text;
begin
  if has_table_privilege('authenticated','public.driver_test_applications','SELECT')
     or has_table_privilege('authenticated','public.driver_test_applications','INSERT')
     or has_table_privilege('authenticated','public.driver_test_applications','UPDATE')
     or has_function_privilege('anon','public.deligo_driver_request_application(text)','EXECUTE')
     or has_function_privilege('anon','public.deligo_admin_review_application(uuid,text)','EXECUTE')
     or has_function_privilege('authenticated','public.deligo_test_doc_slots(uuid)','EXECUTE')
     then raise exception 'Unsafe onboarding grants'; end if;
  if not exists(select 1 from storage.buckets where id='deligo-driver-demo-docs'
      and public=false and file_size_limit=262144 and allowed_mime_types=array['image/png']::text[])
    then raise exception 'Demo bucket settings mismatch'; end if;
  select a.admin_id into v_admin from public.admin_test_access a join auth.users u on u.id=a.admin_id
    where a.enabled and u.email_confirmed_at is not null
    and not exists(select 1 from public.ride_test_access r where r.rider_id=a.admin_id)
    and not exists(select 1 from public.driver_test_access d where d.driver_id=a.admin_id)
    limit 1;
  select u.id into v_candidate from auth.users u where u.email_confirmed_at is not null
    and not exists(select 1 from public.admin_test_access a where a.admin_id=u.id)
    and not exists(select 1 from public.ride_test_access r where r.rider_id=u.id)
    and not exists(select 1 from public.driver_test_access d where d.driver_id=u.id)
    and not exists(select 1 from public.driver_test_applications a where a.driver_id=u.id)
    limit 1;
  if v_admin is null or v_candidate is null then raise exception 'Create a separate confirmed candidate before running the optional test'; end if;
  v_path:=v_candidate::text||'/license.png';
  perform set_config('request.jwt.claim.sub',v_candidate::text,true);
  if public.deligo_admin_applications() is distinct from '{"approved":false}'::jsonb
    then raise exception 'Applicant read admin queue'; end if;
  if public.deligo_driver_request_application('Test candidate') is distinct from 'requested'
    then raise exception 'Request failed'; end if;
  if public.deligo_driver_request_application('Other test name') is distinct from 'already_requested'
    then raise exception 'Duplicate application allowed'; end if;
  if public.deligo_can_upload_test_doc(v_path) then raise exception 'Waiting candidate can upload'; end if;
  if public.deligo_admin_review_application(v_candidate,'allow_upload') is distinct from 'not_approved'
    then raise exception 'Applicant reviewed own request'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  if public.deligo_admin_manage_test_account(v_candidate,'driver','approve') is distinct from 'use_application_review'
    then raise exception 'Manual approval bypassed review'; end if;
  if public.deligo_admin_review_application(v_candidate,'approve') is distinct from 'stage_changed'
    then raise exception 'Premature approval'; end if;
  if public.deligo_admin_review_application(v_candidate,'allow_upload') is distinct from 'upload_allowed'
    then raise exception 'Upload permission failed'; end if;
  if public.deligo_can_read_test_doc(v_path) then raise exception 'Draft readable by admin unexpectedly'; end if;
  perform set_config('request.jwt.claim.sub',v_candidate::text,true);
  if not public.deligo_can_upload_test_doc(v_path) then raise exception 'Draft upload unavailable'; end if;
  if public.deligo_can_upload_test_doc(v_candidate::text||'/arbitrary.png') or
     public.deligo_can_upload_test_doc(v_admin::text||'/license.png')
    then raise exception 'Arbitrary filename or cross-account upload'; end if;
  if public.deligo_driver_submit_application() is distinct from 'missing_documents'
    then raise exception 'Empty application accepted'; end if;
  perform set_config('request.jwt.claim.sub',v_admin::text,true);
  if public.deligo_admin_review_application(v_candidate,'reject') is distinct from 'application_rejected'
    then raise exception 'Rejection failed'; end if;
  perform set_config('request.jwt.claim.sub',v_candidate::text,true);
  if public.deligo_can_upload_test_doc(v_path) then raise exception 'Rejected candidate can upload'; end if;
end;
$$;
rollback;
select 'onboarding_checks_ok' as verification;
