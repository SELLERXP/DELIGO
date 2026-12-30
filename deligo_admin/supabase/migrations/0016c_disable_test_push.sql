-- Emergency pause. Existing in-app notices and rides are unaffected.
begin;
update public.deligo_test_push_config set enabled=false where singleton;
update public.deligo_test_push_deliveries set status='expired',finished_at=clock_timestamp(),claim_key=null,lease_until=null
  where status in ('pending','processing');
select cron.unschedule(jobid) from cron.job where jobname='deligo-dev-push-retry';
commit;
