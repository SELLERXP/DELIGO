-- Deligo DEV ONLY: foundation for authenticated customer profiles.
-- Run this in a NEW Deligo-Dev Supabase project, in SQL Editor.
-- No driver or admin privileges are grantable by client apps.
begin;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 80),
  preferred_language text not null default 'ar' check (preferred_language in ('ar', 'fr', 'en')),
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

-- Least privilege: clients cannot insert, delete or change the identity.
revoke all on table public.profiles from anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (display_name, preferred_language) on table public.profiles to authenticated;

drop policy if exists deligo_profiles_read_own on public.profiles;
create policy deligo_profiles_read_own
  on public.profiles
  for select
  to authenticated
  using ((select auth.uid()) = id);

drop policy if exists deligo_profiles_update_own on public.profiles;
create policy deligo_profiles_update_own
  on public.profiles
  for update
  to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- Create a profile automatically when an Auth user is created.
-- Never trust user metadata for permissions or approval status.
create or replace function public.deligo_create_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, left(coalesce(new.raw_user_meta_data ->> 'display_name', ''), 80))
  on conflict (id) do nothing;
  return new;
end;
$$;

revoke all on function public.deligo_create_profile() from public, anon, authenticated;

drop trigger if exists deligo_on_auth_user_created on auth.users;
create trigger deligo_on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.deligo_create_profile();

-- Backfill profiles for test users created before this migration.
insert into public.profiles (id, display_name)
select id, left(coalesce(raw_user_meta_data ->> 'display_name', ''), 80)
from auth.users
on conflict (id) do nothing;

commit;
