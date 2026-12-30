-- DEV only. Keep the existing setting; no change to FCM, ride or payment logic.
begin;
create or replace function public.deligo_admin_set_dispatch(
  p_revision uuid,p_enabled boolean,p_initial integer,p_max integer,p_expand integer)
returns text language plpgsql security definer
set search_path=''
set lock_timeout='4s'
as $$
begin
  if not public.deligo_is_test_admin() then return 'not_approved'; end if;
  if p_revision is null or p_enabled is null or p_initial is null or p_max is null
    or p_expand is null or p_initial not between 1 and 10 or p_max not between p_initial and 30
    or p_expand not between 15 and 120 then return 'invalid_values'; end if;
  -- Serialize writes, do not overwrite a changed revision. If a driver location
  -- transaction holds a necessary lock, return a retry status. The exception
  -- subtransaction rolls back BOTH the update and any position deletions.
  update public.deligo_test_dispatch_config
    set enabled=p_enabled,initial_km=p_initial,max_km=p_max,
        expand_seconds=p_expand,revision=gen_random_uuid()
    where singleton and revision=p_revision;
  if not found then return 'version_changed'; end if;
  if not p_enabled then
    delete from public.deligo_test_driver_presence;
  end if;
  return 'updated';
exception
  when lock_not_available or deadlock_detected or serialization_failure then
    return 'busy_retry';
end;
$$;
revoke all on function public.deligo_admin_set_dispatch(uuid,boolean,integer,integer,integer)
from public,anon,authenticated;
grant execute on function public.deligo_admin_set_dispatch(uuid,boolean,integer,integer,integer)
to authenticated;
notify pgrst, 'reload schema';
commit;
