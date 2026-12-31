-- Extend the existing authenticated, owner-scoped support API without changing ride support.
-- Constraint updates preserve all existing rows and extend permitted values.
alter table public.deligo_test_support_ticket
  drop constraint deligo_test_support_ticket_owner_role_check;
alter table public.deligo_test_support_ticket
  add constraint deligo_test_support_ticket_owner_role_check
  check (owner_role in ('rider','driver','partner'));
alter table public.deligo_test_support_ticket
  drop constraint deligo_test_support_ticket_category_check;
alter table public.deligo_test_support_ticket
  add constraint deligo_test_support_ticket_category_check
  check (category in ('trip','pricing','safety','account','other','restaurant','menu','orders'));

-- The existing private helper is only executable by its owner; preserve grants.
create or replace function public.deligo_support_role()
returns text language sql stable security definer set search_path to ''
as $$
  select case
    when public.deligo_trip_rider_allowed(auth.uid()) then 'rider'
    when public.deligo_trip_driver_allowed(auth.uid()) then 'driver'
    when auth.uid() is not null
      and public.deligo_partner_user_allowed(auth.uid())
      and exists (select 1 from public.deligo_test_partners p where p.owner_id=auth.uid())
      then 'partner'
  end
$$;

create or replace function public.deligo_support_create(p_client_id uuid,p_ride uuid,p_category text,p_body text)
returns text language plpgsql security definer set search_path to ''
as $$
declare
  v_uid uuid:=auth.uid();
  v_role text:=public.deligo_support_role();
  v_body text:=btrim(p_body);
begin
  if v_uid is null or v_role is null then return 'not_approved'; end if;
  if p_client_id is null or p_category is null or v_body is null or char_length(v_body) not between 5 and 600
    or (v_role='partner' and p_category not in ('restaurant','menu','orders','pricing','safety','account','other'))
    or (v_role<>'partner' and p_category not in ('trip','pricing','safety','account','other'))
    then return 'invalid_ticket'; end if;
  if v_role='rider' then perform 1 from public.ride_test_access where rider_id=v_uid for update;
  elsif v_role='driver' then perform 1 from public.driver_test_access where driver_id=v_uid for update;
  elsif v_role='partner' then perform 1 from public.deligo_test_partners where owner_id=v_uid for update;
  else return 'not_approved'; end if;
  if public.deligo_support_role() is distinct from v_role then return 'not_approved'; end if;
  if p_ride is not null and (v_role='partner' or not exists(
    select 1 from public.ride_requests r where r.id=p_ride and r.is_test and
    ((v_role='rider' and r.rider_id=v_uid) or (v_role='driver' and exists(
      select 1 from public.driver_test_assignments a where a.ride_id=r.id and a.driver_id=v_uid)))))
    then return 'invalid_ride'; end if;
  if exists(select 1 from public.deligo_test_support_ticket where owner_id=v_uid and client_id=p_client_id) then return 'created'; end if;
  if (select count(*) from public.deligo_test_support_ticket where owner_id=v_uid and created_at>clock_timestamp()-interval '1 hour')>=3 then return 'rate_limit'; end if;
  if (select count(*) from public.deligo_test_support_ticket where owner_id=v_uid and status<>'resolved')>=5 then return 'open_limit'; end if;
  insert into public.deligo_test_support_ticket(owner_id,owner_role,ride_id,client_id,category,body)
    values(v_uid,v_role,p_ride,p_client_id,p_category,v_body);
  return 'created';
end
$$;

create or replace function public.deligo_admin_support_list()
returns jsonb language plpgsql security definer set search_path to ''
as $$
declare v_rows jsonb;
begin
  if not public.deligo_is_test_admin() then return '{"approved":false,"tickets":[]}'::jsonb; end if;
  select coalesce(jsonb_agg(to_jsonb(t) order by t.sort_order,t.updated_at desc,t.id),'[]'::jsonb) into v_rows
  from (
    select s.id,s.ride_id,s.owner_role,s.category,s.body,s.status,s.reply,s.created_at,s.updated_at,s.revision,
      case when s.owner_role='partner' then coalesce(nullif(btrim(p.name),''),nullif(btrim(u.display_name),'')) else nullif(btrim(u.display_name),'') end as owner_name,
      case s.status when 'open' then 0 when 'in_review' then 1 else 2 end as sort_order
    from public.deligo_test_support_ticket s
    left join public.profiles u on u.id=s.owner_id
    left join public.deligo_test_partners p on p.owner_id=s.owner_id and s.owner_role='partner'
    order by sort_order,s.updated_at desc,s.id limit 80
  ) t;
  return jsonb_build_object('approved',true,'tickets',v_rows);
end
$$;
-- Do not widen access. Only existing guarded RPCs are exposed.
revoke all on function public.deligo_support_role() from public,anon,authenticated;
revoke all on function public.deligo_support_create(uuid,uuid,text,text) from public,anon;
grant execute on function public.deligo_support_create(uuid,uuid,text,text) to authenticated;
revoke all on function public.deligo_admin_support_list() from public,anon;
grant execute on function public.deligo_admin_support_list() to authenticated;
