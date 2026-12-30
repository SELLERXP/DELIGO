create or replace function public.deligo_release_public() returns jsonb
language sql stable security definer set search_path to ''
as $function$
  select jsonb_build_object(
    'email_registration',c.email_registration,
    'google_login',c.google_login,
    'recovery_enabled',c.recovery_enabled,
    'email_change_enabled',c.email_change_enabled,
    'extra_services_enabled',c.extra_services_enabled,
    'announcement_ar',c.announcement_ar,
    'announcement_fr',c.announcement_fr,
    'announcement_en',c.announcement_en
  ) from public.deligo_test_release_config c where c.singleton;
$function$;
revoke all on function public.deligo_release_public() from public;
grant execute on function public.deligo_release_public() to anon, authenticated;
