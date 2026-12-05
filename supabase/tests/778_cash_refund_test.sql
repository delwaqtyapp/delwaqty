-- pgTAP for migration 778: a settled cash order is refundable, the money comes
-- out of the merchant's goods cash, and the commission is reversed from what
-- was actually charged (never recomputed).
-- Synthetic fixtures only (@example.invalid), everything rolls back.
BEGIN;
SELECT plan(14);

SELECT lives_ok($setup$
DO $do$
DECLARE
  mo uuid := gen_random_uuid(); du uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid(); o1 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu]) z;
  INSERT INTO public.users(id,email,full_name,role)
  SELECT z, z::text||'@example.invalid','778 fixture','customer' FROM unnest(ARRAY[mo,du,cu]) z
  ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type,status,is_open,latitude,longitude,delivery_fee)
  VALUES (m1,mo,'778 shop','grocery','active',true,0,0,15);
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status)
  VALUES (d1,du,'778 captain',true,true,'verified');
  -- subtotal 90, discount 9, delivery 15, customer paid 96 cash
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,
                            payment_method,subtotal,delivery_fee,discount,total_amount)
  VALUES (o1,cu,m1,'778 shop',d1,'delivered','pending','cash',90,15,9,96);
  CREATE TEMP TABLE _778_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _778_fx VALUES ('mo',mo),('du',du),('cu',cu),('m1',m1),('d1',d1),('o1',o1);
END $do$;
$setup$, '778 SETUP');

SELECT lives_ok($t2$
DO $do$
DECLARE o1 uuid := (SELECT v FROM _778_fx WHERE k='o1'); v numeric;
BEGIN
  v := public._order_goods_paid(o1);
  IF v IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '778: goods paid is %, expected 81.00', v;
  END IF;
END $do$;
$t2$, '778 the cap is goods actually paid (81 on a 90 order with a 9 discount)');

SELECT lives_ok($t3$
DO $do$
DECLARE o1 uuid := (SELECT v FROM _778_fx WHERE k='o1');
BEGIN
  IF public._order_cash_settled(o1) THEN
    RAISE EXCEPTION '778: an order with no settled obligation reads as settled';
  END IF;
END $do$;
$t3$, '778 a cash order is not settled before remittance');

SELECT lives_ok($t4$
DO $do$
DECLARE cu uuid := (SELECT v FROM _778_fx WHERE k='cu'); o1 uuid := (SELECT v FROM _778_fx WHERE k='o1');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  v := public.request_refund(o1, 'wrong_item', 'wrong thing', NULL);
  IF (v ->> 'code') IS DISTINCT FROM 'CASH_NOT_SETTLED' THEN
    RAISE EXCEPTION '778: request_refund on an unsettled cash order returned %', v;
  END IF;
END $do$;
$t4$, '778 request_refund refuses a cash order before the cash is settled');

SELECT lives_ok($t5$
DO $do$
DECLARE cu uuid := (SELECT v FROM _778_fx WHERE k='cu'); o1 uuid := (SELECT v FROM _778_fx WHERE k='o1');
  du uuid := (SELECT v FROM _778_fx WHERE k='du'); m1 uuid := (SELECT v FROM _778_fx WHERE k='m1');
  v jsonb; v_amt numeric;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, status, due_at, settled_at, settled_via)
  VALUES ((SELECT id FROM public.drivers WHERE user_id = du), o1, m1, 'goods', 81, 'merchant', 'settled', now(), now(), 'qr_scan');
  IF NOT public._order_cash_settled(o1) THEN
    RAISE EXCEPTION '778: a settled obligation does not make the order refundable';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  v := public.request_refund(o1, 'wrong_item', 'wrong thing', 96);
  IF (v ->> 'code') IS DISTINCT FROM 'INVALID_AMOUNT' THEN
    RAISE EXCEPTION '778: asking for the delivery fee too returned %', v;
  END IF;
  v := public.request_refund(o1, 'wrong_item', 'wrong thing', NULL);
  IF COALESCE((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '778: the request failed after settlement: %', v;
  END IF;
  v_amt := (v ->> 'amount')::numeric;
  IF v_amt IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '778: the default amount is %, expected 81.00 (goods only)', v_amt;
  END IF;
  IF (SELECT funded_by FROM public.refund_requests WHERE id = (v ->> 'request_id')::uuid)
     IS DISTINCT FROM 'merchant_cash' THEN
    RAISE EXCEPTION '778: a cash refund is not funded by the merchant cash balance';
  END IF;
END $do$;
$t5$, '778 after settlement the request is accepted at goods only, funded by merchant cash');

SELECT lives_ok($t6$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _778_fx WHERE k='m1'); o1 uuid := (SELECT v FROM _778_fx WHERE k='o1');
  v jsonb;
BEGIN
  v := public._refund_debit_merchant(m1, o1, 81, NULL, '778 test');
  IF (v ->> 'debited')::numeric IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '778: debited % from an empty balance', v ->> 'debited';
  END IF;
  IF (v ->> 'owed')::numeric IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '778: owed is %, expected 81.00', v ->> 'owed';
  END IF;
  IF (SELECT balance FROM public.merchant_cash_balances WHERE merchant_id = m1) <> 0 THEN
    RAISE EXCEPTION '778: the balance moved below zero without a floor';
  END IF;
END $do$;
$t6$, '778 a refund the balance cannot cover is recorded as owed, not blocked');

SELECT lives_ok($t7$
DO $do$
DECLARE m1 uuid := (SELECT v FROM _778_fx WHERE k='m1'); b numeric; w numeric;
BEGIN
  PERFORM public._merchant_cash_credit(m1, 100, NULL, 'adjust', '778 top-up', NULL);
  SELECT balance, owed INTO b, w FROM public.merchant_cash_balances WHERE merchant_id = m1;
  IF b IS DISTINCT FROM 19.00 THEN
    RAISE EXCEPTION '778: balance after paying the debt is %, expected 19.00', b;
  END IF;
  IF w IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '778: owed is %, expected 0', w;
  END IF;
END $do$;
$t7$, '778 a credit pays the owed refund debt before it becomes balance');

SELECT lives_ok($t8$
DO $do$
DECLARE o1 uuid := (SELECT v FROM _778_fx WHERE k='o1'); v jsonb;
BEGIN
  v := public._refund_reverse_commission(o1, NULL);
  IF (v ->> 'merchant_reversed')::numeric <> 0 OR (v ->> 'driver_reversed')::numeric <> 0 THEN
    RAISE EXCEPTION '778: reversed money that was never charged: %', v;
  END IF;
END $do$;
$t8$, '778 an order with no commission charge produces no reversal credit');

SELECT lives_ok($t9$
DO $do$
DECLARE mo uuid := (SELECT v FROM _778_fx WHERE k='mo'); cu uuid := (SELECT v FROM _778_fx WHERE k='cu');
  m1 uuid := (SELECT v FROM _778_fx WHERE k='m1'); o1 uuid := (SELECT v FROM _778_fx WHERE k='o1');
  rid uuid; v jsonb; b numeric; cr numeric;
BEGIN
  SELECT id INTO rid FROM public.refund_requests WHERE order_id = o1 AND status IN ('pending','escalated');
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_review_refund(rid, true, 'ok', NULL);
  IF COALESCE((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '778: merchant approval failed: %', v;
  END IF;
  SELECT COALESCE(balance, 0) INTO cr FROM public.platform_credit_accounts WHERE user_id = cu;
  IF cr IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '778: the customer credit is %, expected 81.00', cr;
  END IF;
  SELECT balance INTO b FROM public.merchant_cash_balances WHERE merchant_id = m1;
  IF b IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '778: the merchant balance is %, expected 0 (19 taken, 62 owed)', b;
  END IF;
  IF (SELECT owed FROM public.merchant_cash_balances WHERE merchant_id = m1) IS DISTINCT FROM 62.00 THEN
    RAISE EXCEPTION '778: owed after the refund is %, expected 62.00',
      (SELECT owed FROM public.merchant_cash_balances WHERE merchant_id = m1);
  END IF;
  IF (SELECT payment_status FROM public.orders WHERE id = o1) IS DISTINCT FROM 'refunded' THEN
    RAISE EXCEPTION '778: a full goods refund did not mark the order refunded';
  END IF;
END $do$;
$t9$, '778 merchant approval credits platform credit and debits the merchant cash balance');

SELECT lives_ok($t10$
DO $do$
DECLARE mo uuid := (SELECT v FROM _778_fx WHERE k='mo'); cu uuid := (SELECT v FROM _778_fx WHERE k='cu');
  o1 uuid := (SELECT v FROM _778_fx WHERE k='o1'); rid uuid; v jsonb; cr numeric;
BEGIN
  SELECT id INTO rid FROM public.refund_requests WHERE order_id = o1 AND status = 'approved';
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_review_refund(rid, true, 'again', NULL);
  IF (v ->> 'code') NOT IN ('INVALID_STATUS','ALREADY_CREDITED') THEN
    RAISE EXCEPTION '778: a second approval was accepted: %', v;
  END IF;
  SELECT COALESCE(balance, 0) INTO cr FROM public.platform_credit_accounts WHERE user_id = cu;
  IF cr IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '778: the customer was credited twice (balance %)', cr;
  END IF;
END $do$;
$t10$, '778 a second approval on the same request cannot double-credit');

-- t11: the statement shows the refund as its own negative line and the reversal as reversed
SELECT lives_ok($t11$
DO $do$
DECLARE mo uuid := (SELECT v FROM _778_fx WHERE k='mo'); m1 uuid := (SELECT v FROM _778_fx WHERE k='m1');
  o1 uuid := (SELECT v FROM _778_fx WHERE k='o1'); d date := (now() AT TIME ZONE 'Africa/Cairo')::date;
  v jsonb; row0 jsonb;
BEGIN
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount,
            commission_rate, commission_amount, net_amount, currency, status, fulfilled_at)
  VALUES (mo, 'order', o1, 81, 3, 2.43, 78.57, 'EGP', 'reversed', now())
  ON CONFLICT (reference_type, reference_id) DO UPDATE SET status = 'reversed';
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_statement(m1, d, d);
  SELECT r INTO row0 FROM jsonb_array_elements(v -> 'orders') r WHERE (r ->> 'order_id')::uuid = o1;
  IF row0 IS NULL THEN
    RAISE EXCEPTION '778: the order is missing from the statement: %', v -> 'orders';
  END IF;
  IF (row0 ->> 'refund')::numeric IS DISTINCT FROM -81.00 THEN
    RAISE EXCEPTION '778: the refund line is %, expected -81.00', row0 ->> 'refund';
  END IF;
  IF (row0 ->> 'commission_status') IS DISTINCT FROM 'reversed' THEN
    RAISE EXCEPTION '778: a reversed commission reads as %', row0 ->> 'commission_status';
  END IF;
  IF (v -> 'totals' ->> 'refunds')::numeric IS DISTINCT FROM 81.00 THEN
    RAISE EXCEPTION '778: totals.refunds is %, expected 81.00', v -> 'totals' ->> 'refunds';
  END IF;
  IF (v -> 'totals' ->> 'commission_reversed')::numeric IS DISTINCT FROM 2.43 THEN
    RAISE EXCEPTION '778: totals.commission_reversed is %, expected 2.43', v -> 'totals' ->> 'commission_reversed';
  END IF;
  IF (v -> 'cash_owed')::numeric IS DISTINCT FROM 62.00 THEN
    RAISE EXCEPTION '778: cash_owed is %, expected 62.00', v -> 'cash_owed';
  END IF;
  IF jsonb_array_length(v -> 'cash_entries') = 0 THEN
    RAISE EXCEPTION '778: the statement carries no goods-cash entries';
  END IF;
END $do$;
$t11$, '778 the statement shows the refund negative, the reversal as reversed, and the goods cash');

-- t12: a refund whose merchant row is gone is a platform loss, not a debt
SELECT lives_ok($t12$
DO $do$
DECLARE o1 uuid := (SELECT v FROM _778_fx WHERE k='o1'); v jsonb; loss numeric;
BEGIN
  v := public._refund_debit_merchant(gen_random_uuid(), o1, 50, NULL, '778 gone merchant');
  IF (v ->> 'platform_loss')::numeric IS DISTINCT FROM 50.00 THEN
    RAISE EXCEPTION '778: a vanished merchant produced %', v;
  END IF;
  SELECT COALESCE(sum(amount), 0) INTO loss FROM public.platform_refund_losses WHERE order_id = o1;
  IF loss IS DISTINCT FROM 50.00 THEN
    RAISE EXCEPTION '778: the platform loss was not recorded (%), expected 50.00', loss;
  END IF;
END $do$;
$t12$, '778 a refund on an order whose merchant is gone records a platform loss');

-- t13: the loss is visible in a report
SELECT lives_ok($t13$
DO $do$
DECLARE ow uuid := gen_random_uuid(); v jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (ow, ow::text||'@example.invalid');
  INSERT INTO public.users(id,email,full_name,role)
  VALUES (ow, ow::text||'@example.invalid','778 owner','owner') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.financial_permissions(user_id, permission, granted_by)
  VALUES (ow, 'review_refund', ow);
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  v := public.admin_platform_refund_losses(NULL, NULL);
  IF COALESCE((v ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '778: the loss report refused the owner: %', v;
  END IF;
  IF (v ->> 'total')::numeric < 50.00 THEN
    RAISE EXCEPTION '778: the report total is %, expected at least 50.00', v ->> 'total';
  END IF;
END $do$;
$t13$, '778 the platform refund loss shows up in the owner report');

-- t14: 778 owns the final statement, so 777's paging has to still work here
SELECT lives_ok($t14$
DO $do$
DECLARE mo uuid := (SELECT v FROM _778_fx WHERE k='mo'); m1 uuid := (SELECT v FROM _778_fx WHERE k='m1');
  d date := (now() AT TIME ZONE 'Africa/Cairo')::date; v jsonb; v_tot int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_statement(m1, d, d, 1, 0);
  IF v->'page' IS NULL THEN
    RAISE EXCEPTION '778: the statement has no page object after 778 replaced it: %', v::text;
  END IF;
  IF (v->'page'->>'limit')::int <> 1 OR (v->'page'->>'offset')::int <> 0 THEN
    RAISE EXCEPTION '778: the page does not echo the request: %', v->'page';
  END IF;
  v_tot := (v->'page'->>'total')::int;
  IF v_tot < 1 THEN
    RAISE EXCEPTION '778: the page total is % for a range with a delivered order', v_tot;
  END IF;
  IF (v->'page'->>'has_more')::boolean IS DISTINCT FROM (v_tot > 1) THEN
    RAISE EXCEPTION '778: has_more is % with % orders in the range', v->'page'->>'has_more', v_tot;
  END IF;
  IF jsonb_array_length(v->'orders') > 1 THEN
    RAISE EXCEPTION '778: a limit of 1 returned % orders', jsonb_array_length(v->'orders');
  END IF;
END $do$;
$t14$, '778 the statement still pages after 778 takes over the body');

SELECT * FROM finish();
