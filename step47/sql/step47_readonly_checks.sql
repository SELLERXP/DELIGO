-- Read-only checks; no user data or secrets.
select count(*) as public_tables,count(*) filter(where relrowsecurity) as rls_enabled from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and relkind in ('r','p');
select count(*) as security_definers,count(*) filter(where has_function_privilege('anon',p.oid,'execute')) as anon_callable,count(*) filter(where has_function_privilege('authenticated',p.oid,'execute')) as authenticated_callable from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prosecdef;
select public.deligo_release_public() is not distinct from (select to_jsonb(c)-'singleton'-'revision' from public.deligo_test_release_config c where singleton) as public_config_matches_known_fields;
select code,enabled from public.deligo_test_special_services order by code;
