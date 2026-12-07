-- 1041: a refund is cash for what the customer actually paid, even when their balance is
-- negative. Run after 1041_pos_return_debt_relief_is_the_customers.
--
-- ASSERT-only file: no plan() and no ok() here. plpgsql.check_asserts is set inside the
-- transaction, because every assertion is a plpgsql ASSERT and ASSERT is a no-op when that
-- setting is off - the file would pass green and prove nothing.
--
-- WHAT THIS CASE IS. A customer hands over 100 in cash while owing nothing, then takes 100 of
-- goods on credit, then brings the goods back. Their balance is 0.00 the whole time: 100 paid,
-- 100 charged. Before 1041 the return was booked entirely as debt relief - refund_cash 0.00,
-- refund_debt 100.00 - and the balance fell to -100.00, so the shop kept the cash and the
-- customer was left holding store credit for goods they had already brought back. After 1041 the
-- refund is cash, because the question the split asks is now what the customer still owes rather
-- than what this one invoice still owes.
--
-- THE PAYMENT ROW IS INSERTED DIRECTLY, ON PURPOSE. The RPC that takes a debt payment is not the
-- only writer of these rows: cashier_sync_push is, for a till that was offline, and a payment
-- made while the customer owed nothing has no open sale to adopt it onto. Inserting the row the
-- way that writer does puts the fixture in the exact state the defect needs, and the adoption
-- trigger that would have allocated it is real here - the assertion below proves it left the row
-- unallocated, so the fixture cannot silently drift into a state where the case does not apply.
--
-- WHAT THIS FILE DOES NOT PROVE: that the till's own debt-payment RPC can produce this state. It
-- cannot, and it should not - it is the offline/sync path and the prepayment that do.
--
-- STUB BOUNDARY: nothing is stubbed. In CI this runs against the whole chain, so
-- cashier_return_sale, the debt ledger, its adoption trigger and _pos_return_commission are all
-- the real objects. The local red-then-green run that established the numbers used a hand-built
-- harness carrying those same bodies; it stubbed auth.uid(), _is_merchant_owner_only and
-- cashier_license_gate, and its numbers are quoted in 1041's header.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $test$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_sale uuid := gen_random_uuid();
  v_b jsonb;
  v_bal numeric;
  v_cash numeric;
  v_debt numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid');
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_owner) THEN
    RAISE EXCEPTION '1041 test: handle_new_user did not create the public.users row';
  END IF;
  UPDATE public.users SET role='owner' WHERE id = v_owner;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
                               delivery_fee, min_order, delivery_time_min, rating)
  VALUES (v_merchant, v_owner, 'zz-1041 fixture shop', 'zz-1041@example.invalid', 'grocery',
          'active', true, 15, 0, 30, 5.0);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
  VALUES (v_merchant, 'zz-1041-license', 'core_lifetime', 'active', NULL);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
  VALUES (v_shift, v_merchant, v_owner, 100, gen_random_uuid());
  INSERT INTO public.pos_customers(id, merchant_id, name, phone, is_active)
  VALUES (v_cust, v_merchant, 'zz-1041 customer', '01000001041', true);

  -- 1. 100 in cash while owing nothing: no open sale exists to adopt the payment onto.
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, client_op_id, kind, amount, method)
  VALUES (v_merchant, v_cust, gen_random_uuid(), 'payment', 100, 'cash');
  IF (SELECT d.sale_id FROM public.pos_debt_ledger d
       WHERE d.customer_id = v_cust AND d.kind = 'payment') IS NOT NULL THEN
    RAISE EXCEPTION '1041 test: the payment was adopted onto a sale that did not exist yet, so the fixture is not in the state this case is about';
  END IF;

  -- 2. 100 of goods on credit.
  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount,
                               payment_method, pos_customer_id, idempotency_key)
  VALUES (v_sale, v_merchant, v_owner,
          '[{"name":"zz-1041 goods","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
          100, 100, 'deferred', v_cust, 'zz-1041-sale');
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, sale_id, client_op_id, kind, amount)
  VALUES (v_merchant, v_cust, v_sale, gen_random_uuid(), 'charge', 100);

  SELECT sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'payment' THEN -d.amount
                         WHEN 'reversal' THEN -d.amount ELSE 0 END)
    INTO v_bal FROM public.pos_debt_ledger d WHERE d.customer_id = v_cust;
  IF v_bal IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '1041 test: the fixture is not in the state this case is about - the balance is %, expected 0.00 from 100 paid and 100 charged', v_bal;
  END IF;

  -- 3. the goods come back, in full, in the open shift.
  v_b := public.cashier_return_sale(v_merchant, v_sale::text,
          '[{"line_index":0,"qty":1}]'::jsonb, 'zz-1041 return', gen_random_uuid());
  IF coalesce((v_b->>'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1041 test: the return was refused: %', v_b;
  END IF;
  IF (v_b->>'total_refund')::numeric IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION '1041 test: the refund is %, expected 100.00', v_b->>'total_refund';
  END IF;

  -- The row, not only the answer: a body that printed the right split and recorded another one
  -- would pass an assertion on the jsonb alone.
  SELECT r.refund_cash, r.refund_debt INTO v_cash, v_debt
    FROM public.pos_returns r WHERE r.id = (v_b->>'return_id')::uuid;
  IF v_cash IS DISTINCT FROM 100.00 OR v_debt IS DISTINCT FROM 0.00 THEN
    RAISE EXCEPTION '1041: the recorded return is refund_cash % / refund_debt %, expected 100.00 / 0.00 - the customer had paid 100 and owed nothing, so debt relief keeps money that belongs back in their hand', v_cash, v_debt;
  END IF;

  SELECT sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'payment' THEN -d.amount
                         WHEN 'reversal' THEN -d.amount ELSE 0 END)
    INTO v_bal FROM public.pos_debt_ledger d WHERE d.customer_id = v_cust;
  IF v_bal IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '1041: the customer''s balance after the return is %, expected 0.00', v_bal;
  END IF;
END
$test$;

-- The other direction, which the fix must not break: a customer who really does owe money gets
-- debt relief rather than cash. Two unpaid credit sales of 100 each, one of them returned: the
-- refund is debt relief, and the balance falls from 200 to 100.
DO $regress$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_s1 uuid := gen_random_uuid();
  v_s2 uuid := gen_random_uuid();
  v_b jsonb;
  v_bal numeric;
  v_cash numeric;
  v_debt numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid');
  UPDATE public.users SET role='owner' WHERE id = v_owner;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
                               delivery_fee, min_order, delivery_time_min, rating)
  VALUES (v_merchant, v_owner, 'zz-1041 owing shop', 'zz-1041b@example.invalid', 'grocery',
          'active', true, 15, 0, 30, 5.0);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
  VALUES (v_merchant, 'zz-1041-license-b', 'core_lifetime', 'active', NULL);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opening_float, client_op_id)
  VALUES (v_shift, v_merchant, v_owner, 100, gen_random_uuid());
  INSERT INTO public.pos_customers(id, merchant_id, name, phone, is_active)
  VALUES (v_cust, v_merchant, 'zz-1041 owing customer', '01000001042', true);

  INSERT INTO public.pos_sales(id, merchant_id, cashier_user_id, items, subtotal, total_amount,
                               payment_method, pos_customer_id, idempotency_key)
  VALUES (v_s1, v_merchant, v_owner, '[{"name":"zz-1041 a","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
          100, 100, 'deferred', v_cust, 'zz-1041-owing-1'),
         (v_s2, v_merchant, v_owner, '[{"name":"zz-1041 b","qty":1,"unit_price":100,"line_total":100}]'::jsonb,
          100, 100, 'deferred', v_cust, 'zz-1041-owing-2');
  INSERT INTO public.pos_debt_ledger(merchant_id, customer_id, sale_id, client_op_id, kind, amount)
  VALUES (v_merchant, v_cust, v_s1, gen_random_uuid(), 'charge', 100),
         (v_merchant, v_cust, v_s2, gen_random_uuid(), 'charge', 100);

  v_b := public.cashier_return_sale(v_merchant, v_s2::text,
          '[{"line_index":0,"qty":1}]'::jsonb, 'zz-1041 owing return', gen_random_uuid());
  IF coalesce((v_b->>'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION '1041 regression: the return of an unpaid credit sale was refused: %', v_b;
  END IF;
  SELECT r.refund_cash, r.refund_debt INTO v_cash, v_debt
    FROM public.pos_returns r WHERE r.id = (v_b->>'return_id')::uuid;
  IF v_cash IS DISTINCT FROM 0.00 OR v_debt IS DISTINCT FROM 100.00 THEN
    RAISE EXCEPTION '1041 regression: the return of an unpaid credit sale recorded refund_cash % / refund_debt %, expected 0.00 / 100.00 - the customer never paid for those goods, so there is no cash to give back', v_cash, v_debt;
  END IF;
  SELECT sum(CASE d.kind WHEN 'charge' THEN d.amount WHEN 'payment' THEN -d.amount
                         WHEN 'reversal' THEN -d.amount ELSE 0 END)
    INTO v_bal FROM public.pos_debt_ledger d WHERE d.customer_id = v_cust;
  IF v_bal IS DISTINCT FROM 100.00 THEN
    RAISE EXCEPTION '1041 regression: the balance after returning one of two unpaid sales is %, expected 100.00', v_bal;
  END IF;
END
$regress$;
ROLLBACK;
