-- Run after 985. Fixtures rolled back.
--
-- UNPROVEN ON A LOCAL CHAIN, and what that means for 1245's deferred commission reversal.
-- _pos_void_core reverses commissions WHERE status IN ('computed', 'deferred') (985's fix,
-- kept by 1245). This file is the only test that can see the 'deferred' half. On 2026-12-09
-- it was run against a local PostgreSQL built from 000 to 1251 on a schema-only baseline and
-- failed before reaching any assertion with COMMISSION_RATE_MISSING merchant (raised by
-- pos_create_sale, 1000:312), because no commission-rate row exists there. With that row
-- missing, a mutant that reverses only 'computed' commissions could not be shown red by this
-- file, and the one other test on the void path (1054) stays green under it. So the 'deferred'
-- half of the reversal has no red read by anyone as of that date. If you hit
-- COMMISSION_RATE_MISSING here, you are on the same kind of chain: seed the merchant's
-- commission rate first, then run the mutant (status IN ('computed','deferred') changed to
-- status = 'computed' in _pos_void_core) and record what goes red. In CI this file runs
-- against the full chain; whether CI's chain carries the rate was not checked.
--
-- ASSERT-only file: there is no plan() and no ok() here, on purpose - the whole file is one
-- DO block of ASSERTs. Use ASSERT, never ok():
--   * an ok() call added to this file runs as a pgTAP assertion with no plan in the session and
--     aborts the file with "You tried to run a test without a plan" - which is exactly what
--     happened on the first attempt at test R, and it reads like a failure of the assertion
--     rather than of the mechanism;
--   * inside the block a bare SELECT has no destination for its result either way.
--
-- plpgsql.check_asserts is set below, on purpose. Every assertion in this file is a plpgsql
-- ASSERT, and ASSERT is a no-op when that setting is off: the whole file would pass green and
-- prove nothing. Nothing in the workflow sets it, so the file sets it itself rather than
-- depending on a default that a future runner flag could take away.
--
-- STUB BOUNDARY - what this test proves and what it does not:
--   REAL: pos_create_sale (985's ten-argument body), _pos_void_core, pos_void_sale,
--   _pos_return_commission, platform_commission_summary, pos_sales,
--   pos_sale_payments, pos_debt_ledger, pos_customers, platform_commissions and its
--   status check. Everything this test asserts on is the real object.
--   STUBBED: nothing. This file runs against the whole chain in CI, so there is no
--   stand-in to declare.
--   ORDER: the chain applies 945's pos_create_sale body first, then 985 on top of it.
--   985 pins 945's body by md5 and rebuilds it with a tenth argument, so a run that
--   skips 945 proves nothing about 985.
--   HAND-BUILT HARNESS (if one is ever used instead of the chain): it must carry the
--   real bodies of the five functions above plus 945's body, and must say which gates
--   it stood in for. The local run on 2026-12-06 stubbed has_permission,
--   _kpi_effective_regions, _cashier_entitlement_ok, _price_order_line and
--   get_commission_rate, so that run proved the SQL and the money arithmetic, not the
--   license gate.
--
-- What it checks:
--   A. a credit sale (آجل) to a live customer of this shop is accepted, writes the
--      pos_sale_payments row, posts the debt charge, and posts the commission as
--      'deferred' - real money at a real rate that has not arrived;
--   B. a replay of the same key returns the recorded sale and writes no second
--      charge, so a double-tapped till cannot double a customer's debt;
--   C. a credit sale against another shop's customer is refused: a debt is a debt to
--      a named customer of THIS shop;
--   D. the nine-argument call is gone. A caller that does not send p_customer_id and
--      asks for 'deferred' must be refused by the ten-argument body
--      (DEFERRED_NEEDS_CUSTOMER), not answered by an older overload that refuses the
--      method outright - the drop is proven by behaviour, not only by the postcheck;
--   E. voiding an uncollected credit sale reverses its deferred commission, so the
--      platform does not keep commission on a sale that no longer exists;
--   F. a partly-returned credit sale keeps its commission deferred instead of
--      flipping it to computed, which would make it payable before the shop has
--      collected a pound of the debt, and undoing that return puts it back to
--      deferred rather than computed;
--   G. a lost-ack replay still answers after the customer has been deactivated, and a
--      NEW credit sale to that customer is refused. Authorisation first, mutable state
--      second;
--   R. an app user can reach cashier_return_sale: the privilege is asserted for
--      authenticated and against anon, the function is called as authenticated, and the
--      assertion is shown able to fail by revoking the grant inside this transaction. What
--      R does NOT prove: that 985 supplies the grant, because the chain applies 856 first
--      and 856 grants it too - see the comment at R;
--   H. a partial debt payment leaves the commission deferred;
--   I. the payment is allocated to the sale it paid, and a replay writes nothing;
--   J. clearing the sale's debt makes its commission 'computed', and the paid sale can
--      no longer be voided;
--   K. an overpayment is refused rather than banked as credit;
--   L. a debt payment records HOW the money arrived: the method and, for a transfer, the
--      trimmed reference are on the row, a transfer with no reference, a five-character
--      reference and a whitespace-only reference are all refused, and a cash payment
--      carries no reference even when the caller sends one;
--   M. a debt payment with no idempotency key is refused, and so is a whitespace-only
--      one: a payment that cannot be recognised on replay would let a retrying till pay
--      twice. The refusals write nothing, and a replay of a real key still writes
--      nothing;
--   N. the till and the debt payment answer the same thing to the same bad reference,
--      because both call one function (_pos_transfer_ref) - two paths, one rule.
--
-- This test depends on 945 (the nine-argument sale body) and on nothing else outside
-- the cashier core: no 929 view, no other pull request's object.

BEGIN;

-- Without this, every ASSERT below is a silent no-op and the run is green for nothing.
SET LOCAL plpgsql.check_asserts = on;

CREATE TEMPORARY TABLE _t985(o1 uuid, o2 uuid, o3 uuid, m1 uuid, m2 uuid);
INSERT INTO _t985 VALUES(gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid());
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT o1,'zz-test-985-owner1@example.invalid','{"full_name":"zz-test-985-o1","user_type":"merchant"}'::jsonb FROM _t985;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT o2,'zz-test-985-owner2@example.invalid','{"full_name":"zz-test-985-o2","user_type":"merchant"}'::jsonb FROM _t985;
UPDATE public.users u SET role=a.raw_user_meta_data->>'user_type', user_type=a.raw_user_meta_data->>'user_type', verification_status='approved'
  FROM auth.users a WHERE a.id=u.id AND a.email LIKE 'zz-test-985-%@example.invalid' AND a.raw_user_meta_data->>'user_type' IN ('merchant','provider','driver');
-- the platform owner: has_permission answers true for users.role = 'owner', which is
-- what the commission summary needs. Asserting a summary as a persona that could not
-- open it in production is a test that measures nothing.
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT o3,'zz-test-985-platform-owner@example.invalid','{"full_name":"zz-test-985-owner-user","user_type":"owner"}'::jsonb FROM _t985;
UPDATE public.users u SET role='owner', user_type='owner', verification_status='approved'
  FROM auth.users a WHERE a.id=u.id AND a.email='zz-test-985-platform-owner@example.invalid';
INSERT INTO public.merchants(owner_user_id,name,email,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating)
  SELECT a.id,'zz-test-985 shop',coalesce(a.email,''),'grocery','active',true,15,0,30,5.0
  FROM auth.users a WHERE a.email LIKE 'zz-test-985-%@example.invalid' AND a.raw_user_meta_data->>'user_type'='merchant'
  AND NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.owner_user_id=a.id);
UPDATE _t985 SET m1=(SELECT id FROM merchants WHERE owner_user_id=o1), m2=(SELECT id FROM merchants WHERE owner_user_id=o2);
-- a real cashier license for both shops. Without these the entitlement gate (471/612)
-- refuses the very first sale and the test only passes because a harness stub said
-- yes - which would make every assertion below a statement about the stub.
INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
SELECT m, 'zz-985-license-' || m::text, 'core_lifetime', 'active', NULL
  FROM (SELECT m1 AS m FROM _t985 UNION ALL SELECT m2 FROM _t985) x
WHERE NOT EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = x.m);

-- A till with no shift open cannot process a return: cashier_return_sale refuses NO_OPEN_SHIFT,
-- which is what a till should do, so the fixture opens one per shop rather than the code being
-- relaxed. Nothing in this file ever created a shift, because until this chain was collapsed the
-- file had never executed - 933's CI died at 985's precondition on every run - so scenario S was
-- asserting a return in a state a real cashier could never be in.
INSERT INTO public.pos_shifts(merchant_id, opened_by, opening_float, client_op_id)
SELECT x.m, x.o, 100, gen_random_uuid()
  FROM (SELECT m1 AS m, o1 AS o FROM _t985 UNION ALL SELECT m2, o2 FROM _t985) x
WHERE NOT EXISTS (SELECT 1 FROM public.pos_shifts s WHERE s.merchant_id = x.m AND s.closed_at IS NULL);

DO $test$
DECLARE
  m1 uuid := (SELECT m1 FROM _t985);
  m2 uuid := (SELECT m2 FROM _t985);
  o1 uuid := (SELECT o1 FROM _t985);
  o2 uuid := (SELECT o2 FROM _t985);
  c1 uuid; c2 uuid; pid uuid;
  r jsonb; v_sale uuid; v_bal numeric; v_status text; v_n int; v_err text;
  v_sum_before jsonb; v_sum_after jsonb; v_credit_sale uuid; c3 uuid; v_paid_sale uuid;
  c4 uuid; v_ref_sale uuid;
BEGIN
  ASSERT m1 IS NOT NULL AND m2 IS NOT NULL, '985: merchant signup triggers created stores';
  INSERT INTO public.pos_customers(merchant_id,name,phone,is_active) VALUES (m1,'zz-985 owes','01000000985',true) RETURNING id INTO c1;
  INSERT INTO public.pos_customers(merchant_id,name,phone,is_active) VALUES (m2,'zz-985 other','01000000954',true) RETURNING id INTO c2;
  INSERT INTO public.products(merchant_id,name,price,stock_quantity) VALUES (m1,'zz-985 p1',10,100) RETURNING id INTO pid;

  PERFORM set_config('request.jwt.claim.sub', o1::text, true);

  -- A. the credit sale
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',3)),
    0, 'deferred', 'zz-985 owes', NULL, 'zz-985-key-1', NULL, NULL, c1) INTO r;
  ASSERT (r->>'ok')::boolean, '985 A: a credit sale must be accepted, got ' || coalesce(r::text,'null');
  v_sale := (r->>'sale_id')::uuid;
  ASSERT (r->>'total')::numeric = 30, '985 A: the total must be the server-priced 30, got ' || coalesce(r->>'total','null');
  ASSERT (r->>'payment_method') = 'deferred', '985 A: the sale must record the deferred method';

  ASSERT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = v_sale AND p.method = 'deferred' AND p.amount = 30),
    '985 A: the payments row must be written (670''s proof RPC reads it)';
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale AND d.kind = 'charge' AND d.customer_id = c1 AND d.amount = 30) = 1,
    '985 A: the debt charge must be written once, against the customer';
  SELECT status INTO v_status FROM public.platform_commissions WHERE reference_type = 'pos_sale' AND reference_id = v_sale;
  ASSERT v_status = 'deferred',
    '985 A: the commission must be deferred, not payable, got ' || coalesce(v_status,'none');
  -- the debt, read from the ledger itself rather than from 929's view: 985 does not
  -- depend on that view and neither does its test.
  SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount ELSE -d.amount END),0) INTO v_bal
    FROM public.pos_debt_ledger d WHERE d.customer_id = c1 AND d.merchant_id = m1;
  ASSERT v_bal = 30, '985 A: the customer must owe 30, got ' || coalesce(v_bal::text,'null');
  -- pos_customer_id, not a column of 985's own: 856_cashier_returns.sql:396 gates the
  -- open-debt lookup on THIS column, so a credit sale that leaves it NULL gets a cash
  -- refund on return and leaves the debt standing.
  ASSERT (SELECT s.pos_customer_id FROM public.pos_sales s WHERE s.id = v_sale) = c1,
    '985 A: the sale must record its customer in pos_customer_id, or a return cannot find the debt';

  -- B. the replay. The retry deliberately sends CASH and NO customer: if the function
  -- echoed its arguments the assertions below would read cash and null, so they can
  -- only pass by reading the recorded sale.
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',3)),
    0, 'cash', 'zz-985 owes', NULL, 'zz-985-key-1', NULL, NULL, NULL) INTO r;
  ASSERT (r->>'idempotent')::boolean IS TRUE, '985 B: a replay must answer idempotent';
  ASSERT (r->>'sale_id')::uuid = v_sale, '985 B: a replay must return the recorded sale';
  ASSERT (r->>'payment_method') = 'deferred' AND (r->>'customer_id')::uuid = c1,
    '985 B: a replay must answer with the persisted method and customer, not with what this call sent';
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger d WHERE d.sale_id = v_sale AND d.kind = 'charge') = 1,
    '985 B: a replay must not write a second charge';
  ASSERT (SELECT count(*) FROM public.pos_sale_payments p WHERE p.sale_id = v_sale) = 1,
    '985 B: a replay must not write a second payments row';
  SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount ELSE -d.amount END),0) INTO v_bal
    FROM public.pos_debt_ledger d WHERE d.customer_id = c1 AND d.merchant_id = m1;
  ASSERT v_bal = 30, '985 B: the debt must still be 30 after the replay, got ' || coalesce(v_bal::text,'null');

  -- C. another shop's customer
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'deferred', NULL, NULL, 'zz-985-key-2', NULL, NULL, c2);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'CUSTOMER_NOT_FOUND',
    '985 C: another shop''s customer must be refused, got ' || coalesce(v_err,'no error');
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_sales s WHERE s.merchant_id = m1 AND s.idempotency_key = 'zz-985-key-2'),
    '985 C: the refused sale must not be recorded';

  -- D. the nine-argument signature is gone
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'deferred', NULL, NULL, 'zz-985-key-3');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'DEFERRED_NEEDS_CUSTOMER',
    '985 D: a nine-argument deferred call must reach the new body and be refused for the missing customer, got ' || coalesce(v_err,'no error');
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'deferred', NULL, NULL, 'zz-985-key-4', NULL, NULL, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'DEFERRED_NEEDS_CUSTOMER',
    '985 D: a credit sale with no customer must be refused, got ' || coalesce(v_err,'no error');

  -- E. the void reverses the deferred commission
  PERFORM public.pos_void_sale(v_sale, 'zz-985 void');
  SELECT status INTO v_status FROM public.platform_commissions WHERE reference_type = 'pos_sale' AND reference_id = v_sale;
  ASSERT v_status = 'reversed',
    '985 E: voiding an uncollected credit sale must reverse its deferred commission, got ' || coalesce(v_status,'none');
  SELECT COALESCE(sum(CASE d.kind WHEN 'charge' THEN d.amount ELSE -d.amount END),0) INTO v_bal
    FROM public.pos_debt_ledger d WHERE d.customer_id = c1 AND d.merchant_id = m1;
  ASSERT v_bal = 0, '985 E: the void must reverse the charge, got ' || coalesce(v_bal::text,'null');

  -- F. a partial return keeps the commission deferred
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',2)),
    0, 'deferred', 'zz-985 owes', NULL, 'zz-985-key-5', NULL, NULL, c1) INTO r;
  v_sale := (r->>'sale_id')::uuid;
  ASSERT (SELECT status FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id=v_sale) = 'deferred',
    '985 F: the second credit sale must start deferred';
  PERFORM public._pos_return_commission(v_sale, 20, 0, 10);
  SELECT status INTO v_status FROM public.platform_commissions WHERE reference_type = 'pos_sale' AND reference_id = v_sale;
  ASSERT v_status = 'deferred',
    '985 F: a partly-returned credit sale must stay deferred, got ' || coalesce(v_status,'none');
  PERFORM public._pos_return_commission(v_sale, 20, 10, 20);
  SELECT status INTO v_status FROM public.platform_commissions WHERE reference_type = 'pos_sale' AND reference_id = v_sale;
  ASSERT v_status = 'reversed',
    '985 F: a fully-returned credit sale must be reversed, got ' || coalesce(v_status,'none');
  -- and UNDOING that full return must put it back to deferred, not to computed: the
  -- debt was never collected, so restoring 'computed' would make commission payable on
  -- money the shop has not received. This is the path 856's undo takes when it calls
  -- back into this function with the returned total going down.
  PERFORM public._pos_return_commission(v_sale, 20, 20, 10);
  SELECT status INTO v_status FROM public.platform_commissions WHERE reference_type = 'pos_sale' AND reference_id = v_sale;
  ASSERT v_status = 'deferred',
    '985 F: undoing a full return of a credit sale must restore deferred, got ' || coalesce(v_status,'none');

  -- G. a lost-ack replay of a credit sale still answers after the customer is
  -- deactivated: authorization first, mutable state second. Without the ordering this
  -- returns CUSTOMER_NOT_FOUND for a sale that exists and has already charged a debt.
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
    0, 'deferred', 'zz-985 owes', NULL, 'zz-985-key-6', NULL, NULL, c1) INTO r;
  v_sale := (r->>'sale_id')::uuid;
  UPDATE public.pos_customers SET is_active = false WHERE id = c1;
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
    0, 'deferred', 'zz-985 owes', NULL, 'zz-985-key-6', NULL, NULL, c1) INTO r;
  ASSERT (r->>'idempotent')::boolean IS TRUE AND (r->>'sale_id')::uuid = v_sale,
    '985 G: a replay after the customer was deactivated must return the recorded sale';
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'deferred', 'zz-985 owes', NULL, 'zz-985-key-7', NULL, NULL, c1);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'CUSTOMER_INACTIVE',
    '985 G: a NEW credit sale to a deactivated customer must be refused, got ' || coalesce(v_err,'no error');
  UPDATE public.pos_customers SET is_active = true WHERE id = c1;

  -- and the summary shows the deferred bucket without moving the total's meaning,
  -- asked as the platform owner because that is who can open it in production.
  -- Compared before and after a credit sale, not merely checked for the key's
  -- presence: a key that always reads zero would pass a presence check.
  PERFORM set_config('request.jwt.claim.sub', (SELECT o3::text FROM _t985), true);
  v_sum_before := public.platform_commission_summary(NULL, NULL);
  PERFORM set_config('request.jwt.claim.sub', o1::text, true);
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',4)),
    0, 'deferred', 'zz-985 owes', NULL, 'zz-985-key-8', NULL, NULL, c1) INTO r;
  v_credit_sale := (r->>'sale_id')::uuid;
  PERFORM set_config('request.jwt.claim.sub', (SELECT o3::text FROM _t985), true);
  v_sum_after := public.platform_commission_summary(NULL, NULL);
  PERFORM set_config('request.jwt.claim.sub', o1::text, true);
  ASSERT v_sum_after ? 'deferred_commission',
    '985: the commission summary must carry a deferred_commission key';
  ASSERT (v_sum_after->>'deferred_commission')::numeric > COALESCE((v_sum_before->>'deferred_commission')::numeric, 0),
    '985: a credit sale must raise the deferred bucket';
  ASSERT (v_sum_after->>'pending_commission')::numeric = COALESCE((v_sum_before->>'pending_commission')::numeric, 0),
    '985: a credit sale must not land in pending_commission, which is the payable bucket';

  -- H. paying the debt makes the commission payable. Without this the deferred state
  -- books commission that never becomes collectable - the platform under-collects on
  -- every credit sale. A fresh customer, so the allocation below is unambiguous.
  INSERT INTO public.pos_customers(merchant_id,name,phone,is_active)
    VALUES (m1,'zz-985 payer','01000000955',true) RETURNING id INTO c3;
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',2)),
    0, 'deferred', 'zz-985 payer', NULL, 'zz-985-key-9', NULL, NULL, c3) INTO r;
  v_paid_sale := (r->>'sale_id')::uuid;
  SELECT status INTO v_status FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_paid_sale;
  ASSERT v_status = 'deferred', '985 H: the new credit sale must start deferred';

  SELECT public.pos_record_debt_payment(m1, c3, 10, 'cash', 'zz-985 part', 'zz-985-pay-1') INTO r;
  ASSERT (r->>'ok')::boolean, '985 H: a partial payment must be accepted, got ' || coalesce(r::text,'null');
  SELECT status INTO v_status FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_paid_sale;
  ASSERT v_status = 'deferred',
    '985 H: a partly paid credit sale must stay deferred - commission is payable when the shop has the money, not some of it, got ' || coalesce(v_status,'none');

  -- I. the payment is allocated to the sale it paid, and a replay writes nothing
  ASSERT EXISTS (SELECT 1 FROM public.pos_debt_ledger l
                  WHERE l.sale_id = v_paid_sale AND l.kind = 'payment' AND l.amount = 10),
    '985 I: the payment must be allocated to the sale it paid';
  SELECT public.pos_record_debt_payment(m1, c3, 10, 'cash', 'zz-985 part', 'zz-985-pay-1') INTO r;
  ASSERT (r->>'idempotent')::boolean IS TRUE, '985 I: a replay of the same payment key must answer idempotent';
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger l
           WHERE l.sale_id = v_paid_sale AND l.kind = 'payment') = 1,
    '985 I: a replay must not write a second payment';

  -- J. clearing the sale's debt makes its commission payable, and the paid sale can no
  -- longer be voided: money that arrived is refunded through the return path, which
  -- knows what was collected
  SELECT public.pos_record_debt_payment(m1, c3, 10, 'cash', 'zz-985 rest', 'zz-985-pay-2') INTO r;
  ASSERT (r->>'ok')::boolean, '985 J: the rest of the debt must be accepted, got ' || coalesce(r::text,'null');
  SELECT status INTO v_status FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_paid_sale;
  ASSERT v_status = 'computed',
    '985 J: a fully paid credit sale''s commission must become payable, got ' || coalesce(v_status,'none');
  v_err := NULL;
  BEGIN
    PERFORM public.pos_void_sale(v_paid_sale, 'zz-985 void a paid sale');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE 'SALE_DEBT_PAID%',
    '985 J: voiding a credit sale that has been paid must be refused, got ' || coalesce(v_err,'no error');

  -- K. overpaying is refused rather than banked as credit
  v_err := NULL;
  BEGIN
    PERFORM public.pos_record_debt_payment(m1, c3, 1000, 'cash', 'zz-985 over', 'zz-985-pay-3');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE 'PAYMENT_EXCEEDS_DEBT%' OR v_err = 'NOTHING_OWED',
    '985 K: an overpayment must be refused, got ' || coalesce(v_err,'no error');

  -- L. the payment row records how the money arrived. Without this a debt could be
  -- cleared by a payment labelled instapay with no reference, and the owner could never
  -- match it to a transfer. Fresh customer, so the allocations below are unambiguous.
  INSERT INTO public.pos_customers(merchant_id,name,phone,is_active)
    VALUES (m1,'zz-985 transfer','01000000956',true) RETURNING id INTO c4;
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',3)),
    0, 'deferred', 'zz-985 transfer', NULL, 'zz-985-key-10', NULL, NULL, c4) INTO r;
  v_ref_sale := (r->>'sale_id')::uuid;

  -- a transfer with no reference is refused at the debt payment ...
  v_err := NULL;
  BEGIN
    PERFORM public.pos_record_debt_payment(m1, c4, 5, 'instapay', 'zz-985 no ref', 'zz-985-pay-4');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'BAD_TRANSFER_REFERENCE',
    '985 L: an instapay debt payment with no reference must be refused, got ' || coalesce(v_err,'no error');
  -- ... and at the till, with the same code: one rule, one function
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'instapay', NULL, NULL, 'zz-985-key-11', NULL, NULL, NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'BAD_TRANSFER_REFERENCE',
    '985 N: the till must refuse an instapay sale with no reference with the same code, got ' || coalesce(v_err,'no error');
  -- a reference too short to be one, and one that is only whitespace
  v_err := NULL;
  BEGIN
    PERFORM public.pos_record_debt_payment(m1, c4, 5, 'instapay', 'zz-985 short', 'zz-985-pay-4', '12345');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'BAD_TRANSFER_REFERENCE',
    '985 L: a five-character reference must be refused, got ' || coalesce(v_err,'no error');
  v_err := NULL;
  BEGIN
    PERFORM public.pos_record_debt_payment(m1, c4, 5, 'instapay', 'zz-985 blank', 'zz-985-pay-4', E' \t\n ');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'BAD_TRANSFER_REFERENCE',
    '985 L: a whitespace-only reference must be refused, got ' || coalesce(v_err,'no error');
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_debt_ledger l
                      WHERE l.customer_id = c4 AND l.kind = 'payment'),
    '985 L: the refused payments must not have written a row';

  -- a real one is accepted, and the row carries the method and the TRIMMED reference
  SELECT public.pos_record_debt_payment(m1, c4, 5, 'instapay', 'zz-985 transfer', 'zz-985-pay-4',
    E'  INSTA-778812 \n') INTO r;
  ASSERT (r->>'ok')::boolean, '985 L: an instapay payment with a reference must be accepted, got ' || coalesce(r::text,'null');
  ASSERT (r->>'method') = 'instapay' AND (r->>'transfer_ref') = 'INSTA-778812',
    '985 L: the answer must echo the method and the trimmed reference, got ' || coalesce(r::text,'null');
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger l
           WHERE l.sale_id = v_ref_sale AND l.kind = 'payment'
             AND l.method = 'instapay' AND l.transfer_ref = 'INSTA-778812') = 1,
    '985 L: the payment row must record the method and the trimmed reference, got ' || coalesce((SELECT string_agg(coalesce(l.method,'<null>') || '/' || coalesce(l.transfer_ref,'<null>'), ',') FROM public.pos_debt_ledger l WHERE l.sale_id = v_ref_sale AND l.kind = 'payment'),'no row');

  -- cash stores no reference, even when the caller sends one: the rule returns NULL for
  -- a method that needs none, so a stray reference cannot be filed as a transfer
  SELECT public.pos_record_debt_payment(m1, c4, 5, 'cash', 'zz-985 cash', 'zz-985-pay-5', 'INSTA-778812') INTO r;
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger l
           WHERE l.sale_id = v_ref_sale AND l.kind = 'payment'
             AND l.method = 'cash' AND l.transfer_ref IS NULL) = 1,
    '985 L: a cash payment must be recorded as cash with no reference';

  -- M. a payment that cannot be recognised on replay must not be accepted: a till that
  -- retries is the normal case, and a retry of a keyless payment pays twice.
  v_err := NULL;
  BEGIN
    PERFORM public.pos_record_debt_payment(m1, c4, 5, 'cash', 'zz-985 nokey', NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'IDEMPOTENCY_KEY_REQUIRED',
    '985 M: a debt payment with no idempotency key must be refused, got ' || coalesce(v_err,'no error');
  v_err := NULL;
  BEGIN
    PERFORM public.pos_record_debt_payment(m1, c4, 5, 'cash', 'zz-985 blankkey', E'  \t ');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'IDEMPOTENCY_KEY_REQUIRED',
    '985 M: a whitespace-only idempotency key must be refused, got ' || coalesce(v_err,'no error');
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger l WHERE l.customer_id = c4 AND l.kind = 'payment') = 2,
    '985 M: the keyless refusals must not have written a row';
  -- and the real key still replays: the refusal did not break recognition
  SELECT public.pos_record_debt_payment(m1, c4, 5, 'cash', 'zz-985 cash', 'zz-985-pay-5') INTO r;
  ASSERT (r->>'idempotent')::boolean IS TRUE,
    '985 M: a replay of a recorded payment must still answer idempotent, got ' || coalesce(r::text,'null');
  ASSERT (SELECT count(*) FROM public.pos_debt_ledger l WHERE l.customer_id = c4 AND l.kind = 'payment') = 2,
    '985 M: the replay must not have written a third payment row';
  -- O. the same key, two customers. The identity of a payment includes the customer:
  -- without it the second customer's payment on the same day and the same key is taken
  -- for a replay of the first, so money is taken at the counter and nothing is written.
  DECLARE
    c5 uuid; c6 uuid; s5 uuid; r5 jsonb; r6 jsonb;
  BEGIN
    INSERT INTO public.pos_customers(merchant_id,name,phone,is_active)
      VALUES (m1,'zz-985 shared a','01000000911',true) RETURNING id INTO c5;
    INSERT INTO public.pos_customers(merchant_id,name,phone,is_active)
      VALUES (m1,'zz-985 shared b','01000000912',true) RETURNING id INTO c6;
    SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'deferred', 'zz-985 shared a', NULL, 'zz-985-key-shared-a', NULL, NULL, c5) INTO r5;
    ASSERT (r5->>'ok')::boolean, '985 O: the first shared-key sale must be accepted';
    SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',1)),
      0, 'deferred', 'zz-985 shared b', NULL, 'zz-985-key-shared-b', NULL, NULL, c6) INTO r6;
    ASSERT (r6->>'ok')::boolean, '985 O: the second shared-key sale must be accepted';

    PERFORM public.pos_record_debt_payment(m1, c5, 5, 'cash', NULL, 'zz-985-one-key');
    PERFORM public.pos_record_debt_payment(m1, c6, 5, 'cash', NULL, 'zz-985-one-key');

    ASSERT (SELECT count(*) FROM public.pos_debt_ledger l
             WHERE l.merchant_id = m1 AND l.customer_id = c5 AND l.kind = 'payment' AND l.sale_id IS NOT NULL) = 1,
      '985 O: the first customer''s payment must be recorded';
    ASSERT (SELECT count(*) FROM public.pos_debt_ledger l
             WHERE l.merchant_id = m1 AND l.customer_id = c6 AND l.kind = 'payment' AND l.sale_id IS NOT NULL) = 1,
      '985 O: the second customer''s payment with the SAME key must be recorded too, not treated as a replay of the first';
    ASSERT (SELECT sum(l.amount) FROM public.pos_debt_ledger l
             WHERE l.merchant_id = m1 AND l.customer_id = c6 AND l.kind = 'payment') = 5,
      '985 O: the second customer must be credited the 5 they paid';
  END;

  -- P. a replay answers with the whole state it produced, not only the balance. The
  -- function's own contract says so, and a caller that gets back a bare
  -- outstanding_after cannot tell what it settled.
  DECLARE
    c7 uuid; r7 jsonb; r7b jsonb; v_out numeric;
  BEGIN
    INSERT INTO public.pos_customers(merchant_id,name,phone,is_active)
      VALUES (m1,'zz-985 replay full','01000000913',true) RETURNING id INTO c7;
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',2)),
      0, 'deferred', 'zz-985 replay full', NULL, 'zz-985-key-replay-full', NULL, NULL, c7);
    SELECT public.pos_record_debt_payment(m1, c7, 20, 'instapay', NULL, 'zz-985-pay-full', 'INSTA-985001') INTO r7;
    SELECT public.pos_record_debt_payment(m1, c7, 20, 'cash', 'a different call entirely', 'zz-985-pay-full') INTO r7b;
    ASSERT (r7b->>'idempotent')::boolean IS TRUE, '985 P: the replay must answer idempotent';
    ASSERT (r7b->>'paid')::numeric = 20,
      '985 P: the replay must answer with the amount the first call recorded, got ' || coalesce(r7b->>'paid','null');
    ASSERT (r7b->>'method') = 'instapay',
      '985 P: the replay must answer with the method the first call recorded, not the one the retry sent, got ' || coalesce(r7b->>'method','null');
    ASSERT (r7b->>'transfer_ref') = 'INSTA-985001',
      '985 P: the replay must answer with the reference the first call recorded, got ' || coalesce(r7b->>'transfer_ref','null');
    ASSERT jsonb_array_length(r7b->'sales') = 1,
      '985 P: the replay must name the sale it settled, got ' || coalesce(r7b->'sales','null')::text;
    ASSERT (r7b->>'commissions_made_payable')::int = 1,
      '985 P: the replay must say the commission became payable, got ' || coalesce(r7b->>'commissions_made_payable','null');
    SELECT COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END),0) INTO v_out
      FROM public.pos_debt_ledger l WHERE l.merchant_id = m1 AND l.customer_id = c7;
    ASSERT (r7b->>'outstanding_after')::numeric = v_out,
      '985 P: the replay''s balance must be the ledger''s balance';
  END;

  -- Q. an offline payment, written the way 837 writes it, is attributed to the sale it
  -- paid when it is written, so the commission becomes payable. Without this the money
  -- is recorded, the sale stays open for ever and every later payment is refused
  -- NOTHING_OWED with the commission still deferred.
  DECLARE
    c8 uuid; s8 uuid; v_st text; v_total numeric; v_row uuid;
  BEGIN
    INSERT INTO public.pos_customers(merchant_id,name,phone,is_active)
      VALUES (m1,'zz-985 offline payer','01000000914',true) RETURNING id INTO c8;
    SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',pid,'qty',3)),
      0, 'deferred', 'zz-985 offline payer', NULL, 'zz-985-key-offline', NULL, NULL, c8) INTO r;
    s8 := (r->>'sale_id')::uuid;
    SELECT status INTO v_st FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id=s8;
    ASSERT v_st = 'deferred', '985 Q: the sale must start with a deferred commission, got ' || coalesce(v_st,'none');
    -- exactly 837's shape: a payment row with no sale_id
    INSERT INTO public.pos_debt_ledger (merchant_id, customer_id, sale_id, client_op_id, kind, amount)
      VALUES (m1, c8, NULL, gen_random_uuid(), 'payment', 30);
    SELECT status INTO v_st FROM public.platform_commissions WHERE reference_type='pos_sale' AND reference_id=s8;
    ASSERT v_st = 'computed',
      '985 Q: an offline payment must make the commission payable, got ' || coalesce(v_st,'none');
    SELECT sum(amount) INTO v_total FROM public.pos_debt_ledger
      WHERE merchant_id=m1 AND customer_id=c8 AND kind='payment';
    ASSERT v_total = 30, '985 Q: the payment must still total 30 after attribution, got ' || coalesce(v_total::text,'null');
    SELECT l.sale_id INTO v_row FROM public.pos_debt_ledger l
      WHERE l.merchant_id=m1 AND l.customer_id=c8 AND l.kind='payment' AND l.sale_id = s8 LIMIT 1;
    ASSERT v_row = s8, '985 Q: the payment must be attributed to the sale it paid';
    SELECT COALESCE(sum(CASE l.kind WHEN 'charge' THEN l.amount ELSE -l.amount END),0) INTO v_total
      FROM public.pos_debt_ledger l WHERE l.sale_id = s8;
    ASSERT v_total = 0, '985 Q: the sale must be closed, got ' || coalesce(v_total::text,'null');
  END;


-- R. the ACL, and a call that has to reach the function as an app user. 985 restates 856's
-- cashier_return_sale body, so on a database where 856 never ran the function is NEW and the
-- default privileges here grant EXECUTE to postgres and service_role only. Without the explicit
-- GRANT the till's return path answers 42501 for every app user - fail-closed, but the feature is
-- dead and the error reads like a client bug. This suite runs as a privileged role and would pass
-- either way, which is why the privilege is asserted directly and then exercised as authenticated.
ASSERT has_function_privilege('authenticated','public.cashier_return_sale(uuid,text,jsonb,text,uuid)','EXECUTE'),
  '985 R: authenticated must hold EXECUTE on cashier_return_sale';
ASSERT NOT has_function_privilege('anon','public.cashier_return_sale(uuid,text,jsonb,text,uuid)','EXECUTE'),
  '985 R: anon must not hold EXECUTE on cashier_return_sale';
DO $$
DECLARE v_state text;
BEGIN
  SET LOCAL ROLE authenticated;
  BEGIN
    -- no fixture needed: the claim is that an app user REACHES the function. A sale that does
    -- not exist must fail on the function's own terms, never on the privilege.
    PERFORM public.cashier_return_sale('00000000-0000-4000-8000-000000000000'::uuid,
      'zz-985-acl-probe', '[]'::jsonb, '985 acl probe', gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
  END;
  RESET ROLE;
  ASSERT v_state IS DISTINCT FROM '42501',
    '985 R: an authenticated call was refused with insufficient_privilege, so the grant is missing';
END $$;

-- What R proves and what it does not. This file runs against the whole chain, and the chain
-- applies 856, whose own GRANT gives authenticated EXECUTE before 985 ever runs - so R passes
-- even if 985's GRANT is deleted. R proves the function is reachable by an app user; it does
-- NOT prove 985 supplies the grant. The block below is the sensitivity proof: the assertion
-- above is capable of failing. The privilege is taken away inside this transaction and put
-- back, and the file rolls back at the end regardless.
DO $$
BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) FROM authenticated';
  ASSERT NOT has_function_privilege('authenticated','public.cashier_return_sale(uuid,text,jsonb,text,uuid)','EXECUTE'),
    '985 R: has_function_privilege still says yes after the grant was taken away, so R cannot fail and proves nothing';
  EXECUTE 'GRANT EXECUTE ON FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid) TO authenticated';
  ASSERT has_function_privilege('authenticated','public.cashier_return_sale(uuid,text,jsonb,text,uuid)','EXECUTE'),
    '985 R: the privilege did not come back after the grant was restored';
END $$;

END
$test$;



-- S. A FRACTIONAL RETURN RESTOVES A WHOLE UNIT OR NOTHING, AND THE CHOICE IS TRUNC.
-- This fails on the two-term round form: half of a one-unit line gives round(0.5) = 1, so the
-- shelf gains a unit that never left the shop. With trunc(cumulative target) the first half
-- restores 0 and the second half restores the one unit that was taken.
-- What it cannot prove: weighed goods. products.stock_quantity is integer, so a fractional
-- restore is a rounding question here rather than an arithmetic one; 1009 widens the column.
DO $s985$
DECLARE
  m1 uuid := (SELECT m1 FROM _t985);
  o1 uuid := (SELECT o1 FROM _t985);
  p2 uuid; v_sale uuid; r jsonb; v_shelf int; v_restored numeric;
BEGIN
  INSERT INTO public.products(merchant_id,name,price,stock_quantity)
    VALUES (m1,'zz-985 half',10,1) RETURNING id INTO p2;
  PERFORM set_config('request.jwt.claim.sub', o1::text, true);
  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',p2,'qty',1)),
    0, 'cash', NULL, NULL, 'zz-985-key-S', NULL, NULL, NULL) INTO r;
  ASSERT (r->>'ok')::boolean, '985 S: the setup sale must be accepted, got ' || coalesce(r::text,'null');
  v_sale := (r->>'sale_id')::uuid;
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p2;
  ASSERT v_shelf = 0, '985 S: selling the only unit must leave 0, got ' || coalesce(v_shelf::text,'null');
  -- pos_create_sale takes INTEGER quantities only (v_qty := (v_item->>'qty')::int) and does not
  -- stamp is_weight_based, so a sale it creates cannot carry a weighed line. The flag is what
  -- cashier_return_sale checks before it accepts a fractional qty - without it the return below is
  -- refused as INVALID_QTY and this block never reaches the arithmetic it is here to test - and a
  -- real weighed sale carries it from cashier_sync_push. Stamp it on the recorded line.
  UPDATE public.pos_sales s
     SET items = (SELECT jsonb_agg(l || jsonb_build_object('is_weight_based', true) ORDER BY t.ord)
                    FROM jsonb_array_elements(s.items) WITH ORDINALITY AS t(l, ord))
   WHERE s.id = v_sale;

  SELECT public.cashier_return_sale(m1, v_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',0.5)), 'zz-985 half A', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, '985 S: the fractional return must be accepted, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p2;
  ASSERT v_shelf = 0,
    '985 S: half of a one-unit line must restore NOTHING; the shelf moved to ' || coalesce(v_shelf::text,'null') || ', which is what round() does';

  SELECT public.cashier_return_sale(m1, v_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',0.5)), 'zz-985 half B', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, '985 S: the second fractional return must be accepted, got ' || coalesce(r::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p2;
  ASSERT v_shelf = 1, '985 S: the two halves must restore exactly the one unit taken, got shelf ' || coalesce(v_shelf::text,'null');
  SELECT COALESCE(sum(stock_restored),0) INTO v_restored FROM public.pos_return_lines WHERE sale_id = v_sale;
  ASSERT v_restored = 1, '985 S: the line records must sum to the unit restored, got ' || coalesce(v_restored::text,'null');
END $s985$;

-- T. THE RECONCILIATION CASE: a restore that was CLAMPED to zero is not subtracted for ever.
-- Two partial returns of one line, the first taken while the product row was untracked. The old
-- form subtracted that first restore anyway on every later return; reading stock_restored back
-- does not.
-- The restore is the cumulative target rounded once, minus what the database RECORDED as already
-- restored for that line (pos_return_lines.stock_restored), rather than the difference of two
-- independently rounded terms. The two agree while every step actually writes its restore; they
-- part company when a step is clamped - the product row is untracked (stock_quantity NULL), so the
-- UPDATE matches nothing, no movement is written and stock_restored records 0 - and the old
-- arithmetic then subtracts an amount it only assumed had been put back, under-restoring forever
-- after. This block builds exactly that: return one unit while the row is untracked, re-track it,
-- return a second unit, and read the shelf.
-- What it does NOT prove: that a half unit returns a half unit. products.stock_quantity is
-- integer, so a fractional restore is rounded at the target; that is 1009's job, not this file's.
DO $s985$
DECLARE
  m1 uuid := (SELECT m1 FROM _t985);
  o1 uuid := (SELECT o1 FROM _t985);
  p2 uuid; v_sale uuid; r jsonb;
  v_shelf int; v_restored numeric; v_moves numeric; v_applied numeric;
BEGIN
  INSERT INTO public.products(merchant_id,name,price,stock_quantity)
    VALUES (m1,'zz-985 p2',10,100) RETURNING id INTO p2;
  PERFORM set_config('request.jwt.claim.sub', o1::text, true);

  SELECT public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id',p2,'qty',3)),
    0, 'cash', NULL, NULL, 'zz-985-key-T', NULL, NULL, NULL) INTO r;
  ASSERT (r->>'ok')::boolean, '985 T: the setup sale must be accepted, got ' || coalesce(r::text,'null');
  v_sale := (r->>'sale_id')::uuid;
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p2;
  ASSERT v_shelf = 97, '985 T: selling 3 of 100 must leave 97, got ' || coalesce(v_shelf::text,'null');
  -- pos_create_sale does not stamp stock_applied: the stamp is written by cashier_sync_push, the
  -- client path, and the return path falls back to qty when it is absent. This scenario is about the
  -- restore arithmetic reading the stamped value, not about which producer stamps it, so the fixture
  -- records the stamp the sync path would have written. Asserting it of pos_create_sale would be
  -- asserting a producer behaviour that does not exist.
  UPDATE public.pos_sales s
     SET items = (SELECT jsonb_agg(l || jsonb_build_object('stock_applied', (l->>'qty')::numeric) ORDER BY t.ord)
                    FROM jsonb_array_elements(s.items) WITH ORDINALITY AS t(l, ord))
   WHERE s.id = v_sale;
  SELECT (items->0->>'stock_applied')::numeric INTO v_applied FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_applied = 3, '985 T: the line must have stamped 3 units applied, got ' || coalesce(v_applied::text,'null');

  -- the row goes untracked: the restore UPDATE matches nothing and writes no movement
  UPDATE public.products SET stock_quantity = NULL WHERE id = p2;
  SELECT public.cashier_return_sale(m1, v_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',1)), 'zz-985 S first', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, '985 T: the first partial return must be accepted, got ' || coalesce(r::text,'null');
  SELECT COALESCE(sum(stock_restored),0) INTO v_restored FROM public.pos_return_lines
   WHERE sale_id = v_sale AND line_index = 0;
  ASSERT v_restored = 0, '985 T: an untracked row cannot restore stock, so the line must record 0, got ' || coalesce(v_restored::text,'null');
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE sale_id = v_sale AND kind = 'return') = 0,
    '985 T: no stock movement may be written when the product row was not updated';

  -- tracked again: the second return must make the CUMULATIVE target, not its own delta
  UPDATE public.products SET stock_quantity = 100 WHERE id = p2;
  SELECT public.cashier_return_sale(m1, v_sale::text,
    jsonb_build_array(jsonb_build_object('line_index',0,'qty',1)), 'zz-985 S second', gen_random_uuid()) INTO r;
  ASSERT (r->>'ok')::boolean, '985 T: the second partial return must be accepted, got ' || coalesce(r::text,'null');
  SELECT COALESCE(sum(stock_restored),0) INTO v_restored FROM public.pos_return_lines
   WHERE sale_id = v_sale AND line_index = 0;
  ASSERT v_restored = 2,
    '985 T: two units returned of three must have restored 2 in total, not 1 (the first step was clamped); got ' || coalesce(v_restored::text,'null');
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p2;
  ASSERT v_shelf = 102, '985 T: the shelf must carry 100 + 2 after both returns, got ' || coalesce(v_shelf::text,'null');
  SELECT COALESCE(sum(qty),0) INTO v_moves FROM public.pos_stock_moves
   WHERE sale_id = v_sale AND kind = 'return';
  ASSERT v_moves = 2, '985 T: the movement ledger must agree with the line records, got ' || coalesce(v_moves::text,'null');
  ASSERT v_restored <= v_applied,
    '985 T: restored ' || v_restored || ' must never exceed the ' || v_applied || ' units the sale took';
END $s985$;

SELECT 'PASS985: credit sale, replay, foreign customer, dropped nine-arg signature, void reversal, partial return, deferred bucket, clamped partial restore' result;

ROLLBACK;
