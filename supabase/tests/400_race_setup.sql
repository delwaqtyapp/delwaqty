-- Committed fixtures for the two-session pos_create_sale race test (#96).
-- Cleaned up by 400_pos_sale_race.sh.
--
-- One transaction, so a setup that fails on its last statement leaves none of its
-- earlier ones behind. Run as separate statements they each committed, and the
-- runner treated a failed setup exit as "nothing was written": the next attempt
-- then failed on the leftover rows, and on a database somebody reuses that is a
-- run that can never start.
--
-- Every predicate names the fixture user by id. A LIKE over the fixture email
-- pattern also matched rows a previous run of another fixture left behind, so this
-- setup could approve accounts and create storefronts it had not created.
begin;
-- A reserved fixture id that is already occupied is a red, not a takeover: the
-- updates below would rewrite that account's profile and the runner's cleanup would
-- delete it by id, so an occupied id means someone else's state is in the way.
do $$
begin
  assert not exists(select 1 from auth.users
                     where id = '40000000-0000-0000-0000-0000000000a1'),
    '400 race: the reserved fixture id 40000000-0000-0000-0000-0000000000a1 is already occupied - refusing to adopt an account this run did not create';
end $$;
insert into auth.users(id,email,raw_user_meta_data)
values('40000000-0000-0000-0000-0000000000a1','zz-test-400-race-owner@example.invalid','{"full_name":"zz-test-400-race","user_type":"merchant"}'::jsonb);
-- 475: signup metadata no longer picks a role. Promote fixtures as the
-- admin-approved flow would (role update, plus the storefront for merchants).
update public.users u set role=a.raw_user_meta_data->>'user_type', user_type=a.raw_user_meta_data->>'user_type', verification_status='approved'
  from auth.users a
 where a.id = u.id
   and a.id = '40000000-0000-0000-0000-0000000000a1'
   and a.raw_user_meta_data->>'user_type' in ('merchant','provider','driver');
insert into public.merchants(owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating)
  select a.id,coalesce(nullif(a.raw_user_meta_data->>'full_name',''),'User'),coalesce(a.email,''),null,'restaurant','active',true,15,0,30,5.0
  from auth.users a
 where a.id = '40000000-0000-0000-0000-0000000000a1'
   and a.raw_user_meta_data->>'user_type'='merchant'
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
commit;
