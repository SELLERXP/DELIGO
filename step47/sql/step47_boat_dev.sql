-- Applied on Deligo-Dev only. Manual quote service, not live maritime dispatch.
-- Do not reapply to production without operator approval.
update public.deligo_test_special_services
set enabled=true, revision=gen_random_uuid()
where code='boat' and enabled=false;
