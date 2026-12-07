-- 1036: the settle's own ledger row gates its debit, and a remainder of zero is refused by name.
-- Run after 1036_insurance_debit_is_gated_by_its_own_ledger_row.
--
-- ASSERT-only file: no plan() and no ok() here. plpgsql.check_asserts is set inside the
-- transaction, because every assertion is a plpgsql ASSERT and ASSERT is a no-op when that
-- setting is off - the file would pass green and prove nothing.
--
-- WHAT THIS CASE CAN AND CANNOT PROVE. It runs on one connection, so it cannot show the hazard
-- 1036 is written for: a payout row that is invisible to the caller's snapshot and lands while the
-- call waits on the unique index. That proof is two sessions and lives in
-- supabase/harness/1036_insurance_debit_gating_harness.sh (arm 0 red on the body 1036 replaces,
-- arm 1 green on 1036's, arm 2 the eight-parallel-call negative result, arm 3 the rollback).
-- What is asserted here is everything a single session can assert: one settle per order, the
-- refusal paths write neither a debit nor a row, the row's balance_after is the balance the debit
-- produces, and the zero-remainder refusal answers by its own name rather than as an amount that
-- "exceeds" nothing.
--
-- The order of the balance check and the insert matters and part 5 is why: if the insert moved
-- above the INSUFFICIENT_INSURANCE refusal, a settle that cannot be paid would leave a payout row
-- behind. The row is written before the debit, not before the checks.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $test$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_mu uuid := gen_random_uuid();
  v_region uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_wallet uuid;
  v_o1 uuid := gen_random_uuid();   -- settle 100 on a fresh 100 invoice, then a second settle
  v_o2 uuid := gen_random_uuid();   -- fully credited, still 'paid': the zero-remainder refusal
  v_o3 uuid := gen_random_uuid();   -- 30 credited: over-remaining refused, then the 70 settles
  v_o4 uuid := gen_random_uuid();   -- insurance too small: no row, no debit
  v_o5 uuid := gen_random_uuid();   -- the 130.00 case, end to end through the real RPCs
  v_b jsonb;
  v_bal numeric;
  v_after numeric;
BEGIN
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1036 test: public.refundable_remaining is missing - apply 1024 before 1036';
  END IF;

  -- ── fixture ────────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id,email) VALUES
    (v_owner, v_owner::text||'@example.invalid'),
    (v_cust,  v_cust::text||'@example.invalid'),
    (v_mu,    v_mu::text||'@example.invalid');
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_owner) THEN
    RAISE EXCEPTION '1036 test: handle_new_user did not create the public.users row';
  END IF;
  UPDATE public.users SET role='owner' WHERE id=v_owner;
  UPDATE public.users SET role='merchant' WHERE id=v_mu;

  INSERT INTO public.regions(id,code,type,name_ar,name_en)
  VALUES (v_region, v_region::text, 'governorate', 'القاهرة', 'Cairo');
  UPDATE public.users SET region_id=v_region WHERE id=v_mu;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee)
  VALUES (v_merchant, v_mu, 'zz-1036 fixture shop', 'active', true, 0);
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance)
  VALUES (v_merchant, 1000) ON CONFLICT (merchant_id) DO UPDATE SET balance = 1000;
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;

  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,subtotal,total_amount)
  VALUES (v_o1, v_cust, v_merchant, 'delivered','paid',100,100),
         (v_o2, v_cust, v_merchant, 'delivered','paid',100,100),
         (v_o3, v_cust, v_merchant, 'delivered','paid',100,100),
         (v_o4, v_cust, v_merchant, 'delivered','paid',100,100),
         (v_o5, v_cust, v_merchant, 'delivered','paid',100,100);

  v_wallet := public._ensure_wallet(v_cust);
  IF v_wallet IS NULL THEN
    RAISE EXCEPTION '1036 test: _ensure_wallet returned no wallet for the customer';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- ── 1. one settle: the debit, the row, and the row's balance_after ─────────
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o1, 100, 'the whole invoice');
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1036 test: a 100.00 settle on a 100.00 invoice must go through, got ' || v_b::text;
  ASSERT (v_b->>'refunded')::numeric = 100.00, '1036 test: the settle must report 100.00 refunded, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_merchant;
  ASSERT v_bal = 900.00, '1036 test: the settle must debit 1000.00 -> 900.00, got ' || v_bal::text;
  ASSERT (SELECT count(*) FROM public.merchant_insurance_ledger
           WHERE order_id = v_o1 AND kind = 'refund_payout') = 1,
    '1036 test: one settle must write exactly one payout row';
  SELECT balance_after INTO v_after FROM public.merchant_insurance_ledger
   WHERE order_id = v_o1 AND kind = 'refund_payout';
  ASSERT v_after = 900.00,
    '1036 test: the row is written before the debit, so its balance_after must be the balance the debit produces (900.00), got ' || v_after::text;
  ASSERT (SELECT payment_status FROM public.orders WHERE id = v_o1) = 'refunded',
    '1036 test: a settle that covers the whole invoice must close the order';

  -- ── 2. a second settle answers already and moves no money ─────────────────
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o1, 100, 'the whole invoice');
  ASSERT v_b->>'already' = 'true', '1036 test: a second settle must answer already, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_merchant;
  ASSERT v_bal = 900.00, '1036 test: the second settle must not debit again, balance ' || v_bal::text;
  ASSERT (SELECT count(*) FROM public.merchant_insurance_ledger
           WHERE order_id = v_o1 AND kind = 'refund_payout') = 1,
    '1036 test: the second settle must not write a second payout row';

  -- ── 3. nothing left is refused by name, and nothing moves ─────────────────
  -- o2's invoice is fully credited while the order still reads 'paid': the exact shape 1036's
  -- ORDER_FULLY_REFUNDED is for. Before 1036 this answered "amount exceeds the remaining" with a
  -- remaining of 0.00, which reads as an amount problem rather than an empty invoice.
  INSERT INTO public.wallet_transactions(wallet_id,type,amount,reference_type,reference_id,description,balance_after)
  VALUES (v_wallet,'credit',100,'refund',v_o2,'1036 fixture: the whole invoice credited',100);
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o2, 100, 'settle an emptied invoice');
  ASSERT v_b->>'ok' = 'false' AND v_b->>'code' = 'ORDER_FULLY_REFUNDED',
    '1036 test: a settle on an invoice with nothing left must be refused as ORDER_FULLY_REFUNDED, got ' || v_b::text;
  ASSERT (v_b->>'remaining')::numeric = 0.00, '1036 test: the refusal must say nothing is left, got ' || v_b::text;
  ASSERT (v_b->>'order_total')::numeric = 100.00, '1036 test: the refusal must name the invoice, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_merchant;
  ASSERT v_bal = 900.00, '1036 test: the ORDER_FULLY_REFUNDED refusal must not debit, balance ' || v_bal::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
                      WHERE order_id = v_o2 AND kind = 'refund_payout'),
    '1036 test: the ORDER_FULLY_REFUNDED refusal must write no payout row';
  ASSERT (SELECT payment_status FROM public.orders WHERE id = v_o2) = 'paid',
    '1036 test: the ORDER_FULLY_REFUNDED refusal must not touch the order status';

  -- ── 4. a settle above what is left is refused with the remainder ──────────
  INSERT INTO public.wallet_transactions(wallet_id,type,amount,reference_type,reference_id,description,balance_after)
  VALUES (v_wallet,'credit',30,'refund',v_o3,'1036 fixture: a partial credit',130);
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o3, 100, 'more than is left');
  ASSERT v_b->>'ok' = 'false' AND v_b->>'code' = 'AMOUNT_EXCEEDS_REFUNDABLE_REMAINING',
    '1036 test: 100.00 on an invoice with 70.00 left must be refused, got ' || v_b::text;
  ASSERT (v_b->>'remaining')::numeric = 70.00, '1036 test: the refusal must name the 70.00 left, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_merchant;
  ASSERT v_bal = 900.00, '1036 test: the over-remaining refusal must not debit, balance ' || v_bal::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
                      WHERE order_id = v_o3 AND kind = 'refund_payout'),
    '1036 test: the over-remaining refusal must write no payout row';

  -- and the 70.00 that is left does settle, closing the invoice
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o3, 70, 'the rest of the invoice');
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1036 test: the 70.00 that is left must settle, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_merchant;
  ASSERT v_bal = 830.00, '1036 test: 900.00 less the 70.00 settle must be 830.00, got ' || v_bal::text;
  ASSERT public.refundable_remaining(v_o3) = 0.00,
    '1036 test: 30.00 credited plus 70.00 settled is the whole invoice, got ' || public.refundable_remaining(v_o3)::text;
  ASSERT (SELECT payment_status FROM public.orders WHERE id = v_o3) = 'refunded',
    '1036 test: the settle that takes the last of the invoice must close the order';

  -- ── 5. insurance too small: no debit AND no row ───────────────────────────
  -- The row is written before the debit, so this is the case that would catch the insert being
  -- moved above the balance check: a settle that cannot be paid must leave no payout row.
  UPDATE public.merchant_insurance_accounts SET balance = 50.00 WHERE merchant_id = v_merchant;
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o4, 70, 'insurance cannot cover it');
  ASSERT v_b->>'ok' = 'false' AND v_b->>'code' = 'INSUFFICIENT_INSURANCE',
    '1036 test: a settle the insurance cannot cover must be refused, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id = v_merchant;
  ASSERT v_bal = 50.00, '1036 test: the refused settle must not debit, balance ' || v_bal::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
                      WHERE order_id = v_o4 AND kind = 'refund_payout'),
    '1036 test: a settle refused for insufficient insurance must leave no payout row - the row is written before the debit, not before the checks';
  UPDATE public.merchant_insurance_accounts SET balance = 1000.00 WHERE merchant_id = v_merchant;

  -- ── 6. the 130.00 case still refused, through the real RPCs ───────────────
  PERFORM set_config('request.jwt.claim.sub', v_cust::text, true);
  v_b := public.request_refund(v_o5, 'quality', 'part of the order', 30);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1036 test: the customer could not open a refund request: ' || v_b::text;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_b := public.admin_review_refund(
    (SELECT id FROM public.refund_requests WHERE order_id = v_o5 AND status = 'pending' LIMIT 1),
    true, 'approved 30', NULL);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1036 test: the owner could not approve the 30.00 refund: ' || v_b::text;
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o5, 100, 'the whole invoice');
  ASSERT v_b->>'ok' = 'false' AND v_b->>'code' = 'AMOUNT_EXCEEDS_REFUNDABLE_REMAINING',
    '1036 test: the 130.00 case must still be refused after 1036, got ' || v_b::text;
  ASSERT (v_b->>'remaining')::numeric = 70.00, '1036 test: the 130.00 refusal must name the 70.00 left, got ' || v_b::text;
  ASSERT (SELECT count(*) FROM public.merchant_insurance_ledger
           WHERE order_id = v_o5 AND kind = 'refund_payout') = 0,
    '1036 test: the refused 130.00 settle must write no payout row';

  -- ── 7. the invariant: no order returns more than its invoice ──────────────
  ASSERT NOT EXISTS (
    SELECT 1 FROM public.orders o
     WHERE o.user_id = v_cust
       AND (SELECT coalesce(sum(wt.amount),0)
              FROM public.wallet_transactions wt JOIN public.wallets w ON w.id = wt.wallet_id
             WHERE w.user_id = v_cust AND wt.type = 'credit'
               AND ( (wt.reference_type = 'refund' AND wt.reference_id = o.id)
                  OR (wt.reference_type = 'refund_request'
                      AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r WHERE r.order_id = o.id)) ))
         + (SELECT coalesce(-sum(l.amount),0) FROM public.merchant_insurance_ledger l
             WHERE l.order_id = o.id AND l.kind = 'refund_payout')
         > o.total_amount),
    '1036 test INVARIANT: an order returned more than its invoice';
END $test$;
ROLLBACK;
