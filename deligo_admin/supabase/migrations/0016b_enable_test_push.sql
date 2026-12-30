-- Run only AFTER deploying the worker, setting Edge and Vault secrets,
-- and testing registrations on both phones. Requires pg_net and pg_cron.
begin;
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;
-- Vault is preinstalled on hosted Supabase; fail closed if secrets missing.
do $$
begin
  if not exists(select 1 from vault.decrypted_secrets where name='deligo_push_url'
      and decrypted_secret like 'https://%.supabase.co/functions/v1/deligo-push-worker')
    or not exists(select 1 from vault.decrypted_secrets where name='deligo_push_wake_secret' and length(decrypted_secret)>=48)
  then raise exception 'Set the two Deligo push Vault secrets first';end if;
end;
$$;
create or replace function public.deligo_push_kick()
returns void language plpgsql security definer set search_path=''
as $$
declare target text; secret text;
begin
  if not (select enabled from public.deligo_test_push_config where singleton) then return;end if;
  if not exists(select 1 from public.deligo_test_push_deliveries q
    where q.expires_at>clock_timestamp() and q.attempts<3
      and ((q.status='pending' and q.next_attempt_at<=clock_timestamp())
        or (q.status='processing' and q.lease_until<=clock_timestamp()))) then return;end if;
  select decrypted_secret into target from vault.decrypted_secrets where name='deligo_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name='deligo_push_wake_secret';
  if target is null or target not like 'https://%.supabase.co/functions/v1/deligo-push-worker'
      or secret is null or length(secret)<48 then return;end if;
  perform net.http_post(url=>target,body=>'{}'::jsonb,
    headers=>jsonb_build_object('Content-Type','application/json','x-deligo-push-secret',secret),
    timeout_milliseconds=>60000);
end;
$$;
revoke all on function public.deligo_push_kick() from public,anon,authenticated;
-- Named jobs are updated on rerun. Cron wakes the Edge Function ONLY if jobs need processing.
select cron.schedule('deligo-dev-push-retry','* * * * *','select public.deligo_maintain_test_push();');
update public.deligo_test_push_config set enabled=true where singleton;
commit;
