-- Deligo Step 46, additive development-only upgrade.
-- No orders, balances, accounts, keys, or role assignments are changed.
-- Public RPC entry points use the established authorization checks, not client metadata.
create or replace function public.deligo_partner_dashboard_v46(p_days integer default 7)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  p public.deligo_test_partners%rowtype;
  today date := (now() at time zone 'Africa/Algiers')::date;
  start_day date;
  counts jsonb;
  amounts jsonb;
  daily jsonb;
  flags jsonb;
begin
  if auth.uid() is null or not public.deligo_partner_user_allowed(auth.uid()) then
    return jsonb_build_object('allowed',false);
  end if;
  if p_days is null or p_days not in (1,7,30,90) then
    return jsonb_build_object('allowed',false,'result','invalid_values');
  end if;
  select * into p from public.deligo_test_partners where owner_id=auth.uid();
  if not found then return jsonb_build_object('allowed',false); end if;
  start_day := today - (p_days-1);
  select jsonb_build_object(
    'menu_count',(select count(*) from public.deligo_test_food_items m where m.partner_id=p.id),
    'available_meals',(select count(*) from public.deligo_test_food_items m where m.partner_id=p.id and m.available and m.admin_enabled),
    'pending_photos',(select count(*) from public.deligo_test_food_photos ph where ph.partner_id=p.id and ph.status='pending'),
    'approved_photos',(select count(*) from public.deligo_test_food_photos ph where ph.partner_id=p.id and ph.status='approved'),
    'submitted',(select count(*) from public.deligo_test_food_orders o where o.partner_id=p.id and o.status='submitted'),
    'preparing',(select count(*) from public.deligo_test_food_orders o where o.partner_id=p.id and o.status in ('accepted','preparing')),
    'delivering',(select count(*) from public.ride_requests r join public.deligo_test_food_orders o on o.id=r.food_order_id where o.partner_id=p.id and r.is_test and r.close_status is null)
  ) into counts;
  select jsonb_build_object('catalog_enabled',v.catalog_enabled,'ordering_enabled',v.ordering_enabled,
    'photos_enabled',f.photos_enabled,'hours_open',public.deligo_food_store_hours_open(p,now()))
  into flags from public.deligo_test_food_config c join public.deligo_test_food_tariff_versions v on v.id=c.version_id
  cross join public.deligo_test_food_features f where c.singleton and f.singleton;
  -- Historical estimates only: count once per order, only when test delivery actually completed.
  with completed as (
    select o.id,o.subtotal_dzd,o.merchant_commission_dzd,o.merchant_net_dzd,
      (r.closed_at at time zone 'Africa/Algiers')::date as civil_day
    from public.deligo_test_food_orders o
    join lateral (select rr.closed_at from public.ride_requests rr
      where rr.food_order_id=o.id and rr.is_test and rr.close_status='test_completed' and rr.closed_at is not null
      order by rr.closed_at desc limit 1) r on true
    where o.partner_id=p.id and (r.closed_at at time zone 'Africa/Algiers')::date between start_day and today
  ), totals as (
    select count(*) n,coalesce(sum(subtotal_dzd),0) gross,coalesce(sum(merchant_commission_dzd),0) commission,
      coalesce(sum(merchant_net_dzd),0) net from completed
  ), days as (
    select start_day+i as day from generate_series(0,p_days-1) as i
  ), per_day as (
    select d.day, count(c.id) n, coalesce(sum(c.merchant_net_dzd),0) net
    from days d left join completed c on c.civil_day=d.day group by d.day
  )
  select (select to_jsonb(t) from totals t),
    (select coalesce(jsonb_agg(to_jsonb(dd) order by dd.day),'[]'::jsonb) from per_day dd)
  into amounts,daily;
  return jsonb_build_object('allowed',true,'test_only',true,'status',p.status,'accepting_orders',p.accepting_orders,
    'counts',counts,'flags',coalesce(flags,'{}'::jsonb),'totals',amounts,'daily',daily,'days',p_days);
end $$;

-- Updating an approved store location requires re-review; preserve all orders/photos.
create or replace function public.deligo_partner_update_details_v46(p_expected uuid,p_name text,p_address text,p_lat double precision,p_lon double precision)
returns text language plpgsql security definer set search_path = '' as $$
declare p public.deligo_test_partners%rowtype;
begin
  if auth.uid() is null or not public.deligo_partner_user_allowed(auth.uid()) then return 'not_allowed';end if;
  if p_name is null or char_length(btrim(p_name)) not between 2 and 80
    or p_address is null or char_length(btrim(p_address)) not between 5 and 200
    or p_lat is null or p_lat not between 18 and 38 or p_lon is null or p_lon not between -9 and 13 then return 'invalid_values';end if;
  select * into p from public.deligo_test_partners where owner_id=auth.uid() for update;
  if not found or p.status<>'approved' then return 'not_allowed';end if;
  if p.revision is distinct from p_expected then return 'version_changed';end if;
  if (p.name,p.address_label,p.latitude,p.longitude) is not distinct from (btrim(p_name),btrim(p_address),p_lat,p_lon) then return 'no_change';end if;
  if exists(select 1 from public.deligo_test_food_orders o where o.partner_id=p.id and
    (o.status in ('submitted','accepted','preparing') or
      (o.status='ready' and exists(select 1 from public.ride_requests r where r.food_order_id=o.id and r.close_status is null)))) then
    return 'active_orders';
  end if;
  update public.deligo_test_partners set name=btrim(p_name),address_label=btrim(p_address),
    latitude=p_lat,longitude=p_lon,accepting_orders=false,status='pending',revision=gen_random_uuid() where id=p.id;
  return 'reapproval_required';
end $$;

create or replace function public.deligo_admin_platform_v46()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare restaurant_counts jsonb; services jsonb; flags jsonb; food_income jsonb;
begin
  if auth.uid() is null or not public.deligo_is_test_admin() then return jsonb_build_object('allowed',false);end if;
  select jsonb_build_object(
    'all',count(*),'approved',count(*) filter(where p.status='approved'),
    'open', count(*) filter(where p.status='approved' and p.accepting_orders and public.deligo_food_store_hours_open(p,now())
      and public.deligo_partner_user_allowed(p.owner_id) and exists(select 1 from public.deligo_test_food_items m where m.partner_id=p.id and m.available and m.admin_enabled)),
    'pending',count(*) filter(where p.status='pending'),'suspended',count(*) filter(where p.status='suspended'),
    'pending_photos',(select count(*) from public.deligo_test_food_photos where status='pending'),
    'pending_orders',(select count(*) from public.deligo_test_food_orders where status='submitted')
  ) into restaurant_counts from public.deligo_test_partners p;
  select coalesce(jsonb_agg(jsonb_build_object('code',s.code,'enabled',s.enabled) order by s.code),'[]'::jsonb)
  into services from public.deligo_test_special_services s;
  select jsonb_build_object('catalog_enabled',v.catalog_enabled,'ordering_enabled',v.ordering_enabled,'photos_enabled',f.photos_enabled,
    'promotions_enabled',f.promotions_enabled,'ratings_enabled',f.ratings_enabled)
  into flags from public.deligo_test_food_config c join public.deligo_test_food_tariff_versions v on v.id=c.version_id
  cross join public.deligo_test_food_features f where c.singleton and f.singleton;
  select jsonb_build_object('completed',count(*),'merchant_net',coalesce(sum(o.merchant_net_dzd),0),
    'merchant_commission_net',coalesce(sum(o.merchant_commission_dzd-o.coupon_discount_dzd),0),
    'delivery_commission',coalesce(sum(o.delivery_commission_dzd),0))
  into food_income from public.deligo_test_food_orders o
  where exists(select 1 from public.ride_requests r where r.food_order_id=o.id and r.is_test and r.close_status='test_completed');
  return jsonb_build_object('allowed',true,'test_only',true,'restaurants',restaurant_counts,'services',services,
    'flags',coalesce(flags,'{}'::jsonb),'food_income',food_income);
end $$;

revoke all on function public.deligo_partner_dashboard_v46(integer), public.deligo_partner_update_details_v46(uuid,text,text,double precision,double precision), public.deligo_admin_platform_v46() from public,anon,authenticated,service_role;
grant execute on function public.deligo_partner_dashboard_v46(integer), public.deligo_partner_update_details_v46(uuid,text,text,double precision,double precision), public.deligo_admin_platform_v46() to authenticated;

-- Keep approved restaurants browsable when closed; checkout remains disabled and the server still validates quotes.
CREATE OR REPLACE FUNCTION public.deligo_rider_food_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare enabled boolean; ordering boolean; rows jsonb; cats jsonb; f public.deligo_test_food_features%rowtype; ops public.deligo_test_food_ops_config%rowtype;
begin
 if not public.deligo_trip_rider_allowed(auth.uid()) then return jsonb_build_object('enabled',false,'partners','[]'::jsonb,'categories','[]'::jsonb);end if;
 select v.catalog_enabled,v.ordering_enabled into enabled,ordering from public.deligo_test_food_config c
 join public.deligo_test_food_tariff_versions v on v.id=c.version_id where c.singleton;
 if enabled is distinct from true then return jsonb_build_object('enabled',false,'partners','[]'::jsonb,'categories','[]'::jsonb);end if;
 select * into f from public.deligo_test_food_features where singleton;
 select * into ops from public.deligo_test_food_ops_config where singleton;
 select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'name_ar',c.name_ar,'name_fr',c.name_fr,'name_en',c.name_en) order by c.name_en,c.id),'[]'::jsonb) into cats
 from public.deligo_test_food_categories c where c.enabled;
 select coalesce(jsonb_agg(to_jsonb(q) order by q.name,q.id),'[]'::jsonb) into rows
 from (select p.id,p.name,p.address_label,p.latitude,p.longitude,p.accepting_orders,
   public.deligo_food_store_hours_open(p,clock_timestamp()) as hours_open,
   case when ops.enabled then p.prep_minutes else null end prep_minutes,
   case when ops.enabled and p.schedule_enabled then p.open_days else null end open_days,
   case when ops.enabled and p.schedule_enabled then p.open_minute else null end open_minute,
   case when ops.enabled and p.schedule_enabled then p.close_minute else null end close_minute,
   case when f.photos_enabled then ph.version else null end photo_version,
   case when f.ratings_enabled then rr.rating_avg else null end rating_avg,
   case when f.ratings_enabled then rr.rating_count else 0 end rating_count,
   (select coalesce(jsonb_agg(to_jsonb(m) order by m.name,m.id),'[]'::jsonb)
    from (select i.id,i.name,i.description,i.available,i.price_dzd base_price_dzd,
      case when ops.enabled then (select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'name',e.name,'price_dzd',e.price_dzd) order by e.name,e.id),'[]'::jsonb)
         from public.deligo_test_food_extras e where e.item_id=i.id and e.enabled and e.price_dzd<=ops.max_extra_dzd) else '[]'::jsonb end extras,
      public.deligo_food_effective_price(i.price_dzd,i.discount_approved_pct,f.promotions_enabled,f.max_discount_pct) price_dzd,
      case when c.enabled then i.category_id else null end category_id,
      case when f.photos_enabled then img.version else null end photo_version
      from public.deligo_test_food_items i left join public.deligo_test_food_categories c on c.id=i.category_id
      left join public.deligo_test_food_photos img on img.target_id=i.id and img.item_id=i.id and img.partner_id=p.id and img.status='approved'
      where i.partner_id=p.id and (i.available or ops.enabled) and i.admin_enabled order by i.available desc,i.name,i.id limit 100) m) menu
   from public.deligo_test_partners p
   left join public.deligo_test_food_photos ph on ph.target_id=p.id and ph.partner_id=p.id and ph.item_id is null and ph.status='approved'
   left join lateral (select round(avg(stars),1) rating_avg,count(*) rating_count
     from public.deligo_test_food_ratings where partner_id=p.id and status='approved') rr on true
   where p.status='approved' and public.deligo_partner_user_allowed(p.owner_id)
   and exists(select 1 from public.deligo_test_food_items i where i.partner_id=p.id and i.available and i.admin_enabled)
   order by p.name,p.id limit 100) q;
 return jsonb_build_object('enabled',true,'ordering_enabled',ordering,'partners',rows,'categories',cats);
end;
$function$
;
revoke all on function public.deligo_rider_food_catalog() from public,anon;
grant execute on function public.deligo_rider_food_catalog() to authenticated;
