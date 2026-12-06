-- 395 v3: two-session concurrency proof for platform credit checkout.
-- *** COMMITTED-FIXTURE STAGING TEST — NOT a rollback-only suite. ***
-- Real two-session races need committed rows, so every section commits.
-- Run section by section: setup -> race_same_1 & race_same_2 (parallel)
-- -> race_diff_1 & race_diff_2 (parallel) -> verify -> cleanup.
-- Extract a section with: awk '/-- == NAME ==/{f=1;next}/-- == /{if(f)exit}f'
-- Each race section is one explicit transaction so set_config(...,true)
-- covers the create_order call.
--
-- The winner sections call create_order first and sleep AFTER it, inside the
-- same transaction, so every lock the checkout took is still held when the
-- partner session arrives - the same shape 400_race_sale_winner.sql uses. The
-- order is the whole test: with the sleep before the call instead, the two
-- sessions reach create_order about a second apart, the first has already
-- committed by the time the second asks, the assertions pass on two serial
-- checkouts, and the race proves nothing. A sleep that is not holding the lock
-- is a sleep that proves nothing.
--
-- The sleep must come after the call rather than on a lock taken by hand: the
-- checkout takes several locks in its own order, and a session that grabs one of
-- them early and then waits for the rest is a deadlock waiting for the partner to
-- take them the other way round.

-- == setup ==
-- One transaction: a failure on the coupon or the credit grant used to leave the
-- users, the store and the products committed, and the runner read the failed exit
-- as "nothing was written". On a database that is reused, the next attempt then
-- failed on those rows and the race could never start.
begin;
-- A reserved fixture id that is already occupied is not ours to take over.
--
-- This used to be `on conflict (id) do nothing`, which adopted whatever account was
-- sitting at the id: the updates below then rewrote its profile, the race spent its
-- credit, and cleanup deleted the rows by user id - an account this run did not
-- create, changed and then removed. A reserved id that is occupied means somebody
-- else's state is in the way, and the right answer to that is a red here, not a
-- takeover. Nothing is adopted and nothing is deleted: the whole setup is one
-- transaction, so a refusal writes nothing at all.
do $$
declare taken text;
begin
  select string_agg(id::text, ', ' order by id::text) into taken
    from auth.users
   where id in ('face0000-0000-4000-8000-0000000000c2',
                'face0000-0000-4000-8000-0000000000c3',
                'face0000-0000-4000-8000-0000000000aa');
  assert taken is null,
    '395 race: reserved fixture id(s) already occupied: ' || taken
    || ' - refusing to adopt an account this run did not create';
end $$;
insert into auth.users(id,email) values
  ('face0000-0000-4000-8000-0000000000c2','zz-race-c2@example.invalid'),
  ('face0000-0000-4000-8000-0000000000c3','zz-race-c3@example.invalid'),
  ('face0000-0000-4000-8000-0000000000aa','zz-race-m@example.invalid');
-- 788: a delivery checkout needs a reachable recipient - a name that is not the
-- 'user' placeholder and a phone matching ^\+201[0125][0-9]{8}$ - read from the
-- profile when the call does not pass one. Without these two columns the first
-- create_order raises RECIPIENT_PHONE_REQUIRED and the race never reaches the
-- lock.
update public.users set role='customer', user_type='customer', verification_status='approved',
  full_name = case id when 'face0000-0000-4000-8000-0000000000c2' then 'zz Race C2' else 'zz Race C3' end,
  phone     = case id when 'face0000-0000-4000-8000-0000000000c2' then '+201000000002' else '+201000000003' end
where id in ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3');
update public.users set role='merchant', user_type='merchant', verification_status='approved'
where id = 'face0000-0000-4000-8000-0000000000aa';
insert into public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee,type)
values ('face0000-0000-4000-8000-000000000051','face0000-0000-4000-8000-0000000000aa',
        'zz-race-store','active',true,0,0,15,'restaurant');
insert into public.products(id,merchant_id,name,price,is_available,stock_quantity)
values ('face0000-0000-4000-8000-000000000061','face0000-0000-4000-8000-000000000051',
        'zz-race-product',25,true,100),
       ('face0000-0000-4000-8000-000000000062','face0000-0000-4000-8000-000000000051',
        'zz-race-product-2',25,true,100);
insert into public.coupons(code, description, discount_type, discount_value, minimum_order, usage_limit, is_active)
values ('ZZ-RACE5', 'zz race coupon', 'fixed', 5, 0, 10, true);
select public._platform_credit_grant('face0000-0000-4000-8000-0000000000c2', 20, null);
select public._platform_credit_grant('face0000-0000-4000-8000-0000000000c3', 20, null);
commit;

-- == race_same_1 ==
-- create_order takes the same-key advisory lock (403: hashtext(uid||':'||key)) and
-- holds it to commit; the sleep sits between the call and the commit so the lock
-- is still held when race_same_2 arrives.
begin;
select set_config('request.jwt.claim.sub','face0000-0000-4000-8000-0000000000c2',true);
select public.create_order('face0000-0000-4000-8000-000000000051',
  jsonb_build_array(jsonb_build_object('product_id','face0000-0000-4000-8000-000000000061','quantity',2)),
  'zz-race-address', 0.001, 0.001, 'cash', 'ZZ-RACE5', null, 'zz-race-same') as race_same_1_order;
select pg_sleep(3);
commit;

-- == race_same_2 ==
-- No sleep here: the point is to arrive while the winner still holds the lock.
begin;
select set_config('request.jwt.claim.sub','face0000-0000-4000-8000-0000000000c2',true);
select public.create_order('face0000-0000-4000-8000-000000000051',
  jsonb_build_array(jsonb_build_object('product_id','face0000-0000-4000-8000-000000000061','quantity',2)),
  'zz-race-address', 0.001, 0.001, 'cash', 'ZZ-RACE5', null, 'zz-race-same');
commit;

-- == race_diff_1 ==
-- Different keys, so there is no shared advisory lock; the row these two contend
-- for is the customer's platform-credit balance, which the checkout locks before
-- it reads (395: for update, then select balance). The sleep is after the call, so
-- that row - and the stock row - are still held when race_diff_2 arrives.
begin;
select set_config('request.jwt.claim.sub','face0000-0000-4000-8000-0000000000c3',true);
select public.create_order('face0000-0000-4000-8000-000000000051',
  jsonb_build_array(jsonb_build_object('product_id','face0000-0000-4000-8000-000000000062','quantity',2)),
  'zz-race-address', 0.001, 0.001, 'cash', null, null, 'zz-race-diff-1') as race_diff_1_order;
select pg_sleep(3);
commit;

-- == race_diff_2 ==
-- No sleep here either: it must reach the balance row while diff_1 holds it.
begin;
select set_config('request.jwt.claim.sub','face0000-0000-4000-8000-0000000000c3',true);
select public.create_order('face0000-0000-4000-8000-000000000051',
  jsonb_build_array(jsonb_build_object('product_id','face0000-0000-4000-8000-000000000062','quantity',2)),
  'zz-race-address', 0.001, 0.001, 'cash', null, null, 'zz-race-diff-2');
commit;

-- == verify ==
do $$
declare
  v_orders int; v_applied numeric; v_spends int; v_same int;
  v_stock numeric; v_used int; v_redemptions int;
begin
  -- Same-key race: exactly one order, one gift spend, one stock
  -- decrement, one coupon redemption — the loser's side effects must not
  -- commit (the advisory lock replays it before any mutation).
  select count(*) into v_same from public.orders
   where user_id='face0000-0000-4000-8000-0000000000c2' and idempotency_key='zz-race-same';
  assert v_same = 1, 'same-key race must create exactly one order, got ' || v_same;
  select count(*) into v_spends from public.platform_credit_ledger l
   join public.orders o on o.id = l.order_id
   where o.user_id='face0000-0000-4000-8000-0000000000c2' and l.kind='spend';
  assert v_spends = 1, 'same-key race must spend exactly once, got ' || v_spends;
  assert (select balance from public.platform_credit_accounts
           where user_id='face0000-0000-4000-8000-0000000000c2') = 0,
    'same-key race must spend the 20 once';
  select stock_quantity into v_stock from public.products
   where id='face0000-0000-4000-8000-000000000061';
  assert v_stock = 98, 'same-key race must decrement stock once (2 units), stock=' || v_stock;
  select used_count into v_used from public.coupons where code='ZZ-RACE5';
  assert v_used = 1, 'same-key race must redeem the coupon once, used_count=' || v_used;
  select count(*) into v_redemptions from public.coupon_redemptions cr
   join public.coupons cp on cp.id = cr.coupon_id
   where cp.code='ZZ-RACE5' and cr.user_id='face0000-0000-4000-8000-0000000000c2';
  assert v_redemptions = 1, 'same-key race must write one redemption row, got ' || v_redemptions;

  -- Different-key race: one customer, two keys, and the 20 covers only one of
  -- them. One customer is the correct shape and two would be wrong: the balance
  -- that serializes these two sessions is per customer, so two customers would
  -- never contend at all and the assertions below would prove nothing.
  select count(*), coalesce(sum(platform_credit_applied),0) into v_orders, v_applied
    from public.orders
   where user_id='face0000-0000-4000-8000-0000000000c3'
     and idempotency_key in ('zz-race-diff-1','zz-race-diff-2');
  assert v_orders = 2, 'diff-key race must create two orders, got ' || v_orders;
  assert v_applied = 20, 'diff-key race must spend exactly 20 across both orders, got ' || v_applied;
  assert (select balance from public.platform_credit_accounts
           where user_id='face0000-0000-4000-8000-0000000000c3') = 0,
    'diff-key race leaves balance 0';
  assert (select count(*) from public.platform_credit_ledger l
           join public.orders o on o.id = l.order_id
           where o.user_id='face0000-0000-4000-8000-0000000000c3' and l.kind='spend') = 1,
    'diff-key race: only the lock winner writes a spend row';
  assert (select greatest(max(total_amount), 0) from public.orders
           where user_id='face0000-0000-4000-8000-0000000000c3'
             and idempotency_key in ('zz-race-diff-1','zz-race-diff-2')) = 65,
    'diff-key race: the loser pays full price (no negative, no over-spend)';
end $$;
select 'PASS: same-key race -> single order/spend/stock decrement/coupon redemption; diff-key race -> balance spent exactly once' as race_result;

-- == cleanup ==
-- Every delete is scoped to the two fixture customers as well as the key prefix.
-- A prefix alone reaches any row anyone wrote with that prefix, which is not the
-- same thing as removing this fixture's rows.
delete from public.notifications where data->>'order_id' in
  (select id::text from public.orders where idempotency_key like 'zz-race-%'
     and user_id in ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3'));
delete from public.platform_subsidies where order_id in
  (select id from public.orders where idempotency_key like 'zz-race-%'
     and user_id in ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3'));
delete from public.platform_credit_ledger where user_id in
  ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3');
delete from public.platform_credit_accounts where user_id in
  ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3');
delete from public.activity_logs where user_id in
  ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3',
   'face0000-0000-4000-8000-0000000000aa');
delete from public.audit_log where actor in
  ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3',
   'face0000-0000-4000-8000-0000000000aa');
delete from public.coupon_redemptions where user_id in
  ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3');
delete from public.coupons where code='ZZ-RACE5';
delete from public.order_items where order_id in
  (select id from public.orders where idempotency_key like 'zz-race-%'
     and user_id in ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3'));
delete from public.orders where idempotency_key like 'zz-race-%'
  and user_id in ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3');
delete from public.products where id in ('face0000-0000-4000-8000-000000000061','face0000-0000-4000-8000-000000000062');
delete from public.merchants where id='face0000-0000-4000-8000-000000000051';
-- By id, and the email is only a second condition. An email pattern is a claim
-- about a naming convention, not about ownership: it also matches a user another
-- run created, and deleting it would remove a live run's fixtures.
delete from auth.users
 where id in ('face0000-0000-4000-8000-0000000000c2','face0000-0000-4000-8000-0000000000c3',
              'face0000-0000-4000-8000-0000000000aa')
   and email like 'zz-race-%@example.invalid';
select 'zz-race fixtures removed' as cleanup;
