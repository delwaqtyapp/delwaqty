-- pgTAP for migration 793 part B: a refund names who bears it, and it adjusts
-- that party. Run after 793. Everything rolls back.
--
-- Before this migration an approved refund credited the customer's wallet and
-- set orders.payment_status='refunded' and touched nothing else: the merchant
-- kept his credit, the captain kept the cash he collected and could still
-- withdraw the fare, and the platform ate the whole thing invisibly.
--
-- What is proved here:
--   * an approval with no bearer is refused and changes nothing;
--   * merchant - his credit for the order is reversed, the captain is untouched;
--   * captain   - his trip earning is reversed, and on a cash order the same
--                 amount becomes an obligation he owes, so the cash in his hand
--                 and what he must remit still agree;
--   * platform  - nothing is reversed anywhere and the loss is recorded;
--   * the table itself refuses an approved refund with no bearer;
--   * a second approval of the same request cannot make it be borne twice;
--   * a withdrawal that is already pending is not adjusted by a refund that
--     lands afterwards (it still pays out), while a new one is refused.
BEGIN;
SELECT plan(14);

SELECT lives_ok($setup$
DO $do$
DECLARE ow uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  o_m uuid := gen_random_uuid(); o_c uuid := gen_random_uuid();
  o_p uuid := gen_random_uuid(); o_wd uuid := gen_random_uuid();
  r_m uuid := gen_random_uuid(); r_c uuid := gen_random_uuid();
  r_p uuid := gen_random_uuid(); r_wd uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,cu,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', '793 '||left(x::text,4),
           '+2010008'||lpad((row_number() over ())::text,4,'0')
      FROM unnest(ARRAY[ow,cu,mo,du]) x
  ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role, full_name = EXCLUDED.full_name, phone = EXCLUDED.phone;
  UPDATE public.users SET role = 'owner' WHERE id = ow;

  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
  VALUES (m1, mo, '793 Refund Fixture', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
  VALUES (d1, du, '793 refund captain', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
  VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true),
         ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  -- three card orders and one cash order, all delivered and paid
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
  VALUES (o_m,  cu, m1, '793 Refund Fixture', d1, 'delivering', 'paid', 'card', 100, 20, 120),
         (o_c,  cu, m1, '793 Refund Fixture', d1, 'delivering', 'pending', 'cash', 90, 15, 105),
         (o_p,  cu, m1, '793 Refund Fixture', d1, 'delivering', 'paid', 'card', 50, 10, 60),
         (o_wd, cu, m1, '793 Refund Fixture', d1, 'delivering', 'paid', 'card', 100, 20, 120);
  UPDATE public.orders SET status = 'delivered' WHERE id IN (o_m, o_c, o_p, o_wd);
  UPDATE public.orders SET cash_collected_at = now() WHERE id = o_c;

  INSERT INTO public.refund_requests(id, order_id, user_id, amount, reason_code)
  VALUES (r_m, o_m, cu, 120, 'quality'),
         (r_c, o_c, cu, 105, 'damaged'),
         (r_p, o_p, cu, 60, 'other'),
         (r_wd, o_wd, cu, 120, 'wrong_item');

  CREATE TEMP TABLE _793b_fx (k text PRIMARY KEY, v uuid);
  INSERT INTO _793b_fx VALUES ('ow',ow),('cu',cu),('mo',mo),('du',du),('m1',m1),('d1',d1),
    ('o_m',o_m),('o_c',o_c),('o_p',o_p),('o_wd',o_wd),
    ('r_m',r_m),('r_c',r_c),('r_p',r_p),('r_wd',r_wd);
END $do$;
$setup$, '793B SETUP');

SELECT lives_ok($t1$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  cu uuid := (SELECT v FROM _793b_fx WHERE k='cu');
  r_m uuid := (SELECT v FROM _793b_fx WHERE k='r_m');
  v jsonb; st text; n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_refund(r_m, true, 'no bearer given');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'BEARER_REQUIRED' THEN
    RAISE EXCEPTION '793B: a refund with no bearer was answered %', v::text;
  END IF;
  SELECT status INTO st FROM public.refund_requests WHERE id = r_m;
  IF st <> 'pending' THEN
    RAISE EXCEPTION '793B: the refused refund is now %', st;
  END IF;
  SELECT count(*) INTO n FROM public.wallet_transactions WHERE user_id = cu AND reference_id = r_m;
  IF n <> 0 THEN
    RAISE EXCEPTION '793B: a refused refund credited the customer % time(s)', n;
  END IF;
END $do$;
$t1$, '793B a refund with no bearer is refused and changes nothing');

SELECT lives_ok($t2$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  o_m uuid := (SELECT v FROM _793b_fx WHERE k='o_m');
  d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  r_m uuid := (SELECT v FROM _793b_fx WHERE k='r_m');
  v jsonb; v_net numeric; v_earn numeric; v_rev numeric;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_refund(r_m, true, 'quality complaint', NULL, 'merchant');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'OK' OR v->>'bearer' IS DISTINCT FROM 'merchant' THEN
    RAISE EXCEPTION '793B: the merchant-borne refund was answered %', v::text;
  END IF;
  -- the merchant's credit for that order was 97.00 (goods 100 less 3%); it is
  -- reversed in full, and the order nets to zero for him
  SELECT COALESCE(SUM(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_net FROM public.merchant_ledger WHERE order_id = o_m;
  IF v_net IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '793B: the merchant still nets % on the refunded order', v_net;
  END IF;
  SELECT amount INTO v_rev FROM public.merchant_ledger
   WHERE order_id = o_m AND entry_type = 'reversal';
  IF v_rev IS DISTINCT FROM 97.00 THEN
    RAISE EXCEPTION '793B: the reversal is %, expected 97.00', v_rev;
  END IF;
  -- the captain is not touched by a merchant-borne refund
  SELECT amount INTO v_earn FROM public.driver_earnings
   WHERE driver_id = d1 AND order_id = o_m AND type = 'trip';
  IF v_earn IS DISTINCT FROM 18.60 THEN
    RAISE EXCEPTION '793B: the captain''s earning on a merchant-borne refund is %', v_earn;
  END IF;
END $do$;
$t2$, '793B a merchant-borne refund reverses his credit and leaves the captain alone');

SELECT lives_ok($t3$
DO $do$
DECLARE r_p uuid := (SELECT v FROM _793b_fx WHERE k='r_p');
  v_failed boolean := false;
BEGIN
  BEGIN
    UPDATE public.refund_requests SET status = 'approved', reviewed_at = now() WHERE id = r_p;
  EXCEPTION WHEN check_violation THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION '793B: the table accepted an approved refund with no bearer';
  END IF;
END $do$;
$t3$, '793B the table itself refuses an approved refund with no bearer');

SELECT lives_ok($t4$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  cu uuid := (SELECT v FROM _793b_fx WHERE k='cu');
  o_c uuid := (SELECT v FROM _793b_fx WHERE k='o_c');
  d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  r_c uuid := (SELECT v FROM _793b_fx WHERE k='r_c');
  v jsonb; v_adj numeric; v_obl numeric; v_credit numeric; v_left numeric;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_refund(r_c, true, 'damaged in transit', NULL, 'captain');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'OK' OR (v->>'borne_amount')::numeric IS DISTINCT FROM 13.95 THEN
    RAISE EXCEPTION '793B: the captain-borne refund was answered %', v::text;
  END IF;
  -- his fare earning on that order is reversed
  SELECT COALESCE(SUM(amount),0) INTO v_adj FROM public.driver_earnings
   WHERE driver_id = d1 AND type = 'adjustment' AND description LIKE '%' || o_c::text || '%';
  IF v_adj IS DISTINCT FROM -13.95 THEN
    RAISE EXCEPTION '793B: the captain adjustment is %, expected -13.95', v_adj;
  END IF;
  -- and on a cash order the same amount becomes money he owes
  SELECT amount INTO v_obl FROM public.driver_obligations
   WHERE order_id = o_c AND kind = 'cash_refund' AND ride_id IS NULL;
  IF v_obl IS DISTINCT FROM 13.95 THEN
    RAISE EXCEPTION '793B: the cash_refund obligation is %, expected 13.95', v_obl;
  END IF;
  -- he holds 105 and owes 90 + 1.05 + 13.95: the books close
  SELECT COALESCE(SUM(amount),0) INTO v_left FROM public.driver_obligations
   WHERE order_id = o_c AND status = 'open' AND ride_id IS NULL;
  IF v_left IS DISTINCT FROM 105.00 THEN
    RAISE EXCEPTION '793B: the captain owes % on the refunded cash order, expected 105.00', v_left;
  END IF;
  -- the customer was credited the refunded amount, once
  SELECT COALESCE(SUM(amount),0) INTO v_credit FROM public.wallet_transactions
   WHERE user_id = cu AND reference_id = r_c;
  IF v_credit IS DISTINCT FROM 105 THEN
    RAISE EXCEPTION '793B: the customer was credited %, expected 105', v_credit;
  END IF;
END $do$;
$t4$, '793B a captain-borne cash refund reverses the fare and adds the cash to what he owes');

SELECT lives_ok($t5$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  o_p uuid := (SELECT v FROM _793b_fx WHERE k='o_p');
  d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  r_p uuid := (SELECT v FROM _793b_fx WHERE k='r_p');
  v jsonb; n int; v_amt numeric;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_refund(r_p, true, 'coupon failure on our side', NULL, 'platform');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'OK' OR v->>'bearer' IS DISTINCT FROM 'platform' THEN
    RAISE EXCEPTION '793B: the platform-borne refund was answered %', v::text;
  END IF;
  -- nothing is reversed anywhere
  SELECT count(*) INTO n FROM public.merchant_ledger WHERE order_id = o_p AND entry_type = 'reversal';
  IF n <> 0 THEN
    RAISE EXCEPTION '793B: a platform-borne refund wrote % merchant reversal(s)', n;
  END IF;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE driver_id = d1 AND type = 'adjustment'
   AND description LIKE '%' || o_p::text || '%';
  IF n <> 0 THEN
    RAISE EXCEPTION '793B: a platform-borne refund wrote % captain adjustment(s)', n;
  END IF;
  -- the loss is recorded instead of invisible
  SELECT amount INTO v_amt FROM public.refund_bearer_adjustments
   WHERE refund_request_id = r_p AND bearer = 'platform';
  IF v_amt IS DISTINCT FROM 60.00 THEN
    RAISE EXCEPTION '793B: the recorded platform loss is %, expected 60.00', v_amt;
  END IF;
END $do$;
$t5$, '793B a platform-borne refund reverses nothing and records the loss');

SELECT lives_ok($t6$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  r_m uuid := (SELECT v FROM _793b_fx WHERE k='r_m');
  v jsonb; n int;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_refund(r_m, true, 'again', NULL, 'merchant');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'INVALID_STATUS' THEN
    RAISE EXCEPTION '793B: a second approval of the same request was answered %', v->text;
  END IF;
  SELECT count(*) INTO n FROM public.refund_bearer_adjustments WHERE refund_request_id = r_m;
  IF n <> 1 THEN
    RAISE EXCEPTION '793B: the same refund is recorded % times', n;
  END IF;
END $do$;
$t6$, '793B the same refund cannot be borne twice');

SELECT lives_ok($t7$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  cu uuid := (SELECT v FROM _793b_fx WHERE k='cu');
  d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  v jsonb; v_ledger numeric;
BEGIN
  -- his ledger after the reversal: 18.60 + 13.95 + 9.30 + 18.60 less the
  -- reversed 13.95. Read from the ledger directly: whether the cash part is
  -- withdrawable is 749's rule, not this migration's.
  SELECT COALESCE(SUM(amount),0) INTO v_ledger FROM public.driver_earnings WHERE driver_id = d1;
  IF v_ledger IS DISTINCT FROM 46.50 THEN
    RAISE EXCEPTION '793B: the ledger holds % after the reversal, expected 46.50', v_ledger;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _793b_fx WHERE k='du'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.request_withdrawal(d1, 18.60, 'bank');
  PERFORM set_config('role','none',true);
  IF COALESCE((v->>'success')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '793B: the captain could not withdraw his remaining balance: %', v::text;
  END IF;
END $do$;
$t7$, '793B the remaining balance is still withdrawable');

SELECT lives_ok($t8$
DO $do$
DECLARE ow uuid := (SELECT v FROM _793b_fx WHERE k='ow');
  r_wd uuid := (SELECT v FROM _793b_fx WHERE k='r_wd');
  d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  v jsonb; st text; v_amt numeric;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_review_refund(r_wd, true, 'wrong item', NULL, 'captain');
  PERFORM set_config('role','none',true);
  IF v->>'code' IS DISTINCT FROM 'OK' THEN
    RAISE EXCEPTION '793B: the refund over a pending withdrawal was answered %', v::text;
  END IF;
  -- the pending withdrawal is NOT adjusted by the refund: it keeps its amount
  -- and its status. What stops it paying out is the balance guard (Part C), which
  -- is proved in the next two blocks.
  SELECT status, amount INTO st, v_amt FROM public.withdrawal_requests
   WHERE driver_id = d1 AND status = 'pending';
  IF st IS DISTINCT FROM 'pending' OR v_amt IS DISTINCT FROM 18.60 THEN
    RAISE EXCEPTION '793B: the pending withdrawal is now % / %', st, v_amt;
  END IF;
END $do$;
$t8$, '793B a refund over a pending withdrawal leaves that withdrawal alone');

SELECT lives_ok($t9$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', (SELECT v::text FROM _793b_fx WHERE k='du'), true);
  PERFORM set_config('role','authenticated',true);
  v := public.request_withdrawal(d1, 18.60, 'bank');
  PERFORM set_config('role','none',true);
  IF v->>'reason' IS DISTINCT FROM 'insufficient_balance' THEN
    RAISE EXCEPTION '793B: a new withdrawal after the reversal was answered %', v::text;
  END IF;
END $do$;
$t9$, '793B a new withdrawal after the reversal is refused');

SELECT lives_ok($t10$
DO $do$
DECLARE r_m uuid := (SELECT v FROM _793b_fx WHERE k='r_m');
  r_c uuid := (SELECT v FROM _793b_fx WHERE k='r_c');
  r_p uuid := (SELECT v FROM _793b_fx WHERE k='r_p');
  bearer text; n int;
BEGIN
  -- every approved refund names its bearer, and each one is recorded once
  SELECT count(*) INTO n FROM public.refund_requests
   WHERE id IN (r_m, r_c, r_p) AND status = 'approved' AND bearer IS NOT NULL;
  IF n <> 3 THEN
    RAISE EXCEPTION '793B: % of the three approved refunds name a bearer', n;
  END IF;
  SELECT count(*) INTO n FROM public.refund_bearer_adjustments
   WHERE refund_request_id IN (r_m, r_c, r_p);
  IF n <> 3 THEN
    RAISE EXCEPTION '793B: % adjustment rows for three refunds', n;
  END IF;
  SELECT bearer INTO bearer FROM public.refund_requests WHERE id = r_c;
  IF bearer IS DISTINCT FROM 'captain' THEN
    RAISE EXCEPTION '793B: the cash refund is recorded as %', bearer;
  END IF;
END $do$;
$t10$, '793B every approved refund names who bore it');

SELECT lives_ok($t11$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  v_failed boolean := false;
BEGIN
  BEGIN
    INSERT INTO public.driver_earnings (driver_id, type, amount, description)
    VALUES (d1, 'trip', 13.95, 'no order, no ride');
  EXCEPTION WHEN check_violation THEN
    v_failed := true;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION '793B: a trip earning with no order and no ride was accepted';
  END IF;
END $do$;
$t11$, '793B a trip earning with no order and no ride is refused');

SELECT lives_ok($t12$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  w1 uuid; st text; v_failed boolean := false;
BEGIN
  SELECT id INTO w1 FROM public.withdrawal_requests WHERE driver_id = d1 AND status = 'pending';
  IF w1 IS NULL THEN
    RAISE EXCEPTION '793B: there is no pending withdrawal to test the approval guard with';
  END IF;
  -- a further reversal of the kind a captain-borne refund writes: the money this
  -- request set aside is no longer there
  INSERT INTO public.driver_earnings (driver_id, type, amount, description)
  VALUES (d1, 'adjustment', -18.60, '793B: a further reversal');
  BEGIN
    UPDATE public.withdrawal_requests SET status = 'approved', reviewed_at = now() WHERE id = w1;
  EXCEPTION WHEN others THEN
    v_failed := true;
    IF position('WITHDRAWAL_BALANCE_SHORTFALL' in SQLERRM) = 0 THEN
      RAISE EXCEPTION '793B: the approval was refused for another reason: %', SQLERRM;
    END IF;
    -- the message has to carry the number the admin sentence needs
    IF position('available now 9.30' in SQLERRM) = 0 THEN
      RAISE EXCEPTION '793B: the refusal did not carry the available balance: %', SQLERRM;
    END IF;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION '793B: an approval the balance no longer covers was allowed';
  END IF;
  SELECT status INTO st FROM public.withdrawal_requests WHERE id = w1;
  IF st <> 'pending' THEN
    RAISE EXCEPTION '793B: the refused approval left the request as %', st;
  END IF;
END $do$;
$t12$, '793B approval is refused when the balance no longer covers it, and the request stays pending');

SELECT lives_ok($t13$
DO $do$
DECLARE d1 uuid := (SELECT v FROM _793b_fx WHERE k='d1');
  w2 uuid := gen_random_uuid(); st text; v_failed boolean := false;
BEGIN
  -- a request that was approved before the reversal
  INSERT INTO public.withdrawal_requests (id, driver_id, amount, status, method)
  VALUES (w2, d1, 9.30, 'approved', 'bank');
  BEGIN
    UPDATE public.withdrawal_requests SET status = 'paid', processed_at = now() WHERE id = w2;
  EXCEPTION WHEN others THEN
    v_failed := true;
    IF position('WITHDRAWAL_BALANCE_SHORTFALL' in SQLERRM) = 0 THEN
      RAISE EXCEPTION '793B: the transfer was refused for another reason: %', SQLERRM;
    END IF;
    IF position('available now 0.00' in SQLERRM) = 0 THEN
      RAISE EXCEPTION '793B: the refusal did not carry the available balance: %', SQLERRM;
    END IF;
  END;
  IF NOT v_failed THEN
    RAISE EXCEPTION '793B: a transfer the balance no longer covers was allowed';
  END IF;
  SELECT status INTO st FROM public.withdrawal_requests WHERE id = w2;
  IF st <> 'approved' THEN
    RAISE EXCEPTION '793B: the refused transfer left the request as %', st;
  END IF;
END $do$;
$t13$, '793B mark-paid is refused when the balance no longer covers it, and the request stays approved');

SELECT * FROM finish();
ROLLBACK;
