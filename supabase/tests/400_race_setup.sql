-- Committed fixtures for the two-session pos_create_sale race test (#96).
-- Cleaned up by 400_race_verify_cleanup.sql.
insert into auth.users(id,email,raw_user_meta_data)
values('40000000-0000-0000-0000-0000000000a1','zz-test-400-race-owner@example.invalid','{"full_name":"zz-test-400-race","user_type":"merchant"}'::jsonb);
-- 475: signup metadata no longer picks a role. Promote fixtures as the
-- admin-approved flow would (role update, plus the storefront for merchants).
update public.users u set role=a.raw_user_meta_data->>'user_type', user_type=a.raw_user_meta_data->>'user_type', verification_status='approved'
  from auth.users a where a.id=u.id and a.email like 'zz%@example.invalid' and a.raw_user_meta_data->>'user_type' in ('merchant','provider','driver');
insert into public.merchants(owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating,latitude,longitude)
  select a.id,coalesce(nullif(a.raw_user_meta_data->>'full_name',''),'User'),coalesce(a.email,''),null,'restaurant','active',true,15,0,30,5.0 30.0444,31.2357 from auth.users a where a.email like 'zz%@example.invalid' and a.raw_user_meta_data->>'user_type'='merchant'
  and not exists (select 1 from public.merchants m where m.owner_user_id=a.id);
insert into products(merchant_id,name,price,stock_quantity)
select m.id,'zz-test-400-race-prod',10,50 from merchants m
where m.owner_user_id='40000000-0000-0000-0000-0000000000a1';
select 'SETUP400RACE ok' result;
