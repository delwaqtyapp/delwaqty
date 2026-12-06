-- Committed fixtures for the two-session pos_create_sale race test (#96).
-- Cleaned up by 400_race_verify_cleanup.sql.
insert into auth.users(id,email,raw_user_meta_data)
values('40000000-0000-0000-0000-0000000000a1','zz-test-400-race-owner@example.invalid','{"full_name":"zz-test-400-race","user_type":"merchant"}'::jsonb);
-- 475: signup metadata no longer picks a role. Promote fixtures as the
-- admin-approved flow would (role update, plus the storefront for merchants).
update public.users u set role=a.raw_user_meta_data->>'user_type', user_type=a.raw_user_meta_data->>'user_type', verification_status='approved'
  from auth.users a where a.id=u.id and a.email like 'zz%@example.invalid' and a.raw_user_meta_data->>'user_type' in ('merchant','provider','driver');
insert into public.merchants(owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating)
  select a.id,coalesce(nullif(a.raw_user_meta_data->>'full_name',''),'User'),coalesce(a.email,''),null,'restaurant','active',true,15,0,30,5.0
  from auth.users a where a.email like 'zz%@example.invalid' and a.raw_user_meta_data->>'user_type'='merchant'
  and not exists (select 1 from public.merchants m where m.owner_user_id=a.id);
-- 691/693: pos_create_sale refuses a shop with no eligible cashier licence
-- (CASHIER_LICENSE_REQUIRED), and 612's exemption covers a platform-owner user,
-- not a fixture whose role is 'merchant'. Without this row the winner session
-- dies inside pos_create_sale, before the advisory lock is ever taken: the test
-- would fail for a reason that has nothing to do with idempotency, and a race
-- that never reaches the lock proves nothing about it. short_code is filled by
-- _cashier_license_fill_short_code (454) and the delete is in the race script.
insert into public.cashier_licenses(merchant_id, license_key, plan, status, grace_days)
select m.id, 'zz-400-race-license', 'trial', 'issued', 3 from merchants m
where m.owner_user_id='40000000-0000-0000-0000-0000000000a1'
on conflict (license_key) do nothing;
insert into products(merchant_id,name,price,stock_quantity)
select m.id,'zz-test-400-race-prod',10,50 from merchants m
where m.owner_user_id='40000000-0000-0000-0000-0000000000a1';
select 'SETUP400RACE ok' result;
