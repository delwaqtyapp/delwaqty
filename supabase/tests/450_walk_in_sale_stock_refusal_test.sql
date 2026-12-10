-- A walk-in sale of more than the stock on hand must RAISE, and must leave the
-- number alone. This file asserts that by run, not by reading the body.
--
-- The guard in staff_create_walk_in_sale is an UPDATE with the condition in its
-- WHERE ("stock_quantity >= qty") and a NOT FOUND raise behind it. That shape
-- is one statement away from dying silently: any statement landed between the
-- UPDATE and the IF NOT FOUND resets FOUND, the raise never fires, the sale
-- records stock it does not have and the shop keeps selling. Two statements
-- did land there once (a pair of set_config calls, for a ledger marker the
-- trigger reads) and nothing in the suite noticed, because nothing in the
-- suite ever sold more than it had.
--
-- So the subject here is the raise itself: 3 against 2 must refuse, name the
-- product, leave 2 on the shelf and leave no sale row behind. The exact-stock
-- case is the control - 2 against 2 must succeed - because a guard that
-- refuses everything also "passes" an oversell test.
--
-- Runs on master with no migration applied, which is the point: it pins
-- production's behaviour, so a later surgery on this block that no-ops turns
-- this file red instead of turning the shop's stock negative.
--
-- DISPOSABLE-DATABASE-ONLY. Synthetic fixtures only: @example.invalid emails,
-- zz442s* usernames, no real accounts.

BEGIN;

create temporary table zz442s(
  owner uuid, cashier uuid, merchant uuid, branch uuid, rice uuid
);
insert into zz442s select
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid();
grant select on table zz442s to authenticated;

insert into auth.users(id, email)
select u, 'zz442s.' || n || '@example.invalid'
from (values ((select owner from zz442s), 'owner'),
             ((select cashier from zz442s), 'cashier')) as x(u, n);

insert into public.users(id, email, role, user_type, verification_status, username, account_status)
select u, 'zz442s.' || n || '@example.invalid', 'customer', 'customer', 'approved',
       'zz442s' || n, 'active'
from (values ((select owner from zz442s), 'owner'),
             ((select cashier from zz442s), 'cashier')) as x(u, n)
on conflict (id) do update set username = excluded.username, account_status = 'active';

insert into public.merchants(id, name, owner_user_id, type, status) values
  ((select merchant from zz442s), 'zz442s-shop', (select owner from zz442s), 'food', 'active');

insert into public.branches(id, merchant_id, name, is_primary) values
  ((select branch from zz442s), (select merchant from zz442s), 'zz442s-b1', true);

-- Stock 2, tracked. This is the only number the file cares about.
insert into public.products(id, merchant_id, name, name_ar, price, stock_quantity) values
  ((select rice from zz442s), (select merchant from zz442s), 'zz442s-rice', 'أرز', 120, 2);

insert into public.merchant_staff(merchant_id, user_id, username, full_name, phone, role, branch_id, must_change_password) values
  ((select merchant from zz442s), (select cashier from zz442s), 'zz442scashier', 'zz442s Cashier',
   '01055550101', 'cashier', (select branch from zz442s), false);

-- The suite runs as the DB owner; staff RPCs stay dark until the flag is on.
UPDATE public.platform_settings
   SET feature_flags = feature_flags || '{"staff_accounts":true,"cashier_mode_mobile":true}'::jsonb
 WHERE id = 'default';

-- ============ 1) 3 against 2 must refuse, and say so ============
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', jsonb_build_object('sub', (SELECT cashier FROM zz442s))::text, true);
SELECT public.staff_shift_open(50, gen_random_uuid());

DO $$
DECLARE
  v_op uuid := '44250000-0000-4000-8000-000000000001';
BEGIN
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      ('[{"product_id":"' || (SELECT rice FROM zz442s) || '","qty":3}]')::jsonb,
      '[{"method":"cash","amount":360}]', v_op);
    RAISE EXCEPTION 'zz442s sentinel: a sale of 3 against stock 2 was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz442s sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE 'insufficient stock for%',
      'the oversell did not refuse as a stock shortage: ' || SQLERRM;
    ASSERT SQLERRM LIKE '%أرز%',
      'the refusal does not name the product it refused: ' || SQLERRM;
  END;
END $$;
RESET ROLE;

-- ============ 2) and the refusal left nothing behind ============
DO $$
DECLARE
  v_stock int;
BEGIN
  SELECT stock_quantity INTO v_stock FROM public.products
   WHERE id = (SELECT rice FROM zz442s);
  ASSERT v_stock = 2,
    format('the refused sale still moved the number: %s where it was 2', v_stock);
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_sales
     WHERE idempotency_key = '44250000-0000-4000-8000-000000000001'),
    'the refused sale left a pos_sales row behind; the decrement is not the only thing that did not roll back';
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.pos_stock_moves
     WHERE product_id = (SELECT rice FROM zz442s) AND kind = 'sale'),
    'the refused sale left a sale movement behind; the decrement is not the only thing that did not roll back';
END $$;

-- ============ 3) the control: exactly the stock on hand still sells ============
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public.staff_create_walk_in_sale(
    ('[{"product_id":"' || (SELECT rice FROM zz442s) || '","qty":2}]')::jsonb,
    '[{"method":"cash","amount":240}]', '44250000-0000-4000-8000-000000000002');
  ASSERT (v_res ->> 'id') IS NOT NULL, format('the exact-stock sale did not return a sale: %s', v_res);
  ASSERT (v_res ->> 'total')::numeric = 240,
    format('the exact-stock sale charged %s where it should charge 240', v_res ->> 'total');
END $$;
RESET ROLE;

DO $$
DECLARE
  v_stock int;
BEGIN
  SELECT stock_quantity INTO v_stock FROM public.products
   WHERE id = (SELECT rice FROM zz442s);
  ASSERT v_stock = 0,
    format('selling exactly the stock on hand left %s where it should leave 0', v_stock);
END $$;

-- ============ 4) an empty shelf refuses the next one ============
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      ('[{"product_id":"' || (SELECT rice FROM zz442s) || '","qty":1}]')::jsonb,
      '[{"method":"cash","amount":120}]', '44250000-0000-4000-8000-000000000003');
    RAISE EXCEPTION 'zz442s sentinel: a sale of 1 against stock 0 was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz442s sentinel:%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE 'insufficient stock for%',
      'the empty-shelf sale did not refuse as a stock shortage: ' || SQLERRM;
  END;
END $$;
RESET ROLE;

ROLLBACK;
