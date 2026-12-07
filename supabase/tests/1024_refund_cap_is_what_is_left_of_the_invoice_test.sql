-- 1024: a refund is bounded by what is left of the invoice, not by the invoice, and an order
-- only reads 'refunded' when the invoice is fully back. Run after
-- 1024_refund_cap_is_what_is_left_of_the_invoice.
--
-- ASSERT-only file: no plan() and no ok() here. plpgsql.check_asserts is set inside the
-- transaction, because every assertion is a plpgsql ASSERT and ASSERT is a no-op when that
-- setting is off - the file would pass green and prove nothing.
--
-- WHAT THIS CASE IS. Order total 100.00, paid. The customer asks for 30 and an admin approves
-- it, so 30.00 is credited and the order stays 'paid'. Before 1024 an admin could then settle
-- the customer refund from the merchant's insurance for the full 100.00: the merchant was
-- charged 100.00 for a refund of 30.00, 130.00 left against a 100.00 invoice, and the order was
-- flipped to 'refunded' so the other 70.00 could be refunded by nobody. After 1024 the settle is
-- refused with the 70.00 that is actually left, the settle of 70.00 closes the invoice, and the
-- cancel path returns the remainder instead of the invoice again.
--
-- THE COMBINATION IS PART 13, AND IT IS WHY THIS FILE EXISTS. Parts 1-12 pin one writer at a
-- time. Part 13 walks the writers against one invoice - {paid, partly paid, insurance-settled,
-- refused, cancelled} - and then asserts, over every order in the file, that the money returned
-- to the customer never exceeds the invoice and that refundable_remaining agrees with it. It
-- found the fourth writer on its first run: settle 50.00 of a 100.00 invoice, then the captain
-- reports the refusal, and 849's body credited another 90.00. 140.00 returned on a 100.00
-- invoice, from a function this file did not touch. That is why 1024 replaces 849's body.
--
-- THE CREDIT ROWS ARE INSERTED DIRECTLY IN PARTS 1-5, ON PURPOSE. That is how the arithmetic is
-- pinned one shape at a time: a 'refund' credit keyed by the order (what _finalize_order_cancel
-- writes), a 'refund_request' credit keyed by the request id (what admin_review_refund writes),
-- a 'refund_payout' ledger row (what the insurance settle writes), and a 'delay_apology' credit
-- for the same order that must NOT count. Parts 6-10 use the real RPCs end to end.
--
-- STUB BOUNDARY: nothing is stubbed. In CI this runs against the whole chain, so the refund
-- RPCs, _wallet_credit, the wallet tables, the insurance ledger and the region/permission gates
-- are the real objects. The local red-then-green run that established the numbers used a
-- hand-built harness carrying those same bodies; it stubbed auth.uid(), _is_country_admin_uid,
-- has_permission, _749_order_merchant_region, _749_clean_text, _insurance_enabled,
-- has_financial_permission, write_audit and _platform_credit_restore, and its numbers are quoted
-- in 1024's header.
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
  v_o1 uuid := gen_random_uuid();   -- the 30.00 credit then a settle
  v_o2 uuid := gen_random_uuid();   -- credited in every shape at once
  v_o3 uuid := gen_random_uuid();   -- cancelled after a partial refund
  v_o4 uuid := gen_random_uuid();   -- untouched, cancelled with a refund
  v_oD uuid := gen_random_uuid();   -- settled, then refused by the captain
  v_oE uuid := gen_random_uuid();   -- settled, then approved for the rest
  v_oF uuid := gen_random_uuid();   -- refused with nothing else returned
  v_cap uuid := gen_random_uuid();
  v_driver uuid := gen_random_uuid();
  v_ride uuid := gen_random_uuid();
  v_credited numeric;
  v_settled numeric;
  v_received numeric;
  v_rec record;
  v_req uuid := gen_random_uuid();
  v_b jsonb;
  v_bal numeric;
BEGIN
  IF to_regprocedure('public.refundable_remaining(uuid)') IS NULL THEN
    RAISE EXCEPTION '1024 test: public.refundable_remaining is missing - apply migration 1024 first';
  END IF;

  -- ── fixture ────────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id,email) VALUES
    (v_owner, v_owner::text||'@example.invalid'),
    (v_cust,  v_cust::text||'@example.invalid'),
    (v_mu,    v_mu::text||'@example.invalid');
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = v_owner) THEN
    RAISE EXCEPTION '1024 test: handle_new_user did not create the public.users row';
  END IF;
  UPDATE public.users SET role='owner' WHERE id=v_owner;
  UPDATE public.users SET role='merchant' WHERE id=v_mu;

  INSERT INTO public.regions(id,code,type,name_ar,name_en)
  VALUES (v_region, v_region::text, 'governorate', 'القاهرة', 'Cairo');
  UPDATE public.users SET region_id=v_region WHERE id=v_mu;

  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee)
  VALUES (v_merchant, v_mu, 'zz-1024 fixture shop', 'active', true, 0);
  INSERT INTO public.merchant_insurance_accounts(merchant_id, balance)
  VALUES (v_merchant, 1000) ON CONFLICT (merchant_id) DO UPDATE SET balance = 1000;
  UPDATE public.insurance_settings SET insurance_enabled = true WHERE id = 1;

  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,subtotal,total_amount)
  VALUES (v_o1, v_cust, v_merchant, 'delivered','paid',100,100),
         (v_o2, v_cust, v_merchant, 'delivered','paid',100,100),
         (v_o3, v_cust, v_merchant, 'confirmed','paid',100,100),
         (v_o4, v_cust, v_merchant, 'confirmed','paid',100,100);

  v_wallet := public._ensure_wallet(v_cust);
  IF v_wallet IS NULL THEN
    RAISE EXCEPTION '1024 test: _ensure_wallet returned no wallet for the customer';
  END IF;

  -- ── 1. a fresh invoice is fully refundable ─────────────────────────────────
  ASSERT public.refundable_remaining(v_o2) = 100.00,
    'a paid 100.00 invoice with no refunds must have 100.00 left, got ' || public.refundable_remaining(v_o2)::text;

  -- ── 2. the cancel writer's credit shape: 'refund' keyed by the order ───────
  INSERT INTO public.wallet_transactions(wallet_id,type,amount,reference_type,reference_id,description,balance_after)
  VALUES (v_wallet,'credit',30,'refund',v_o2,'1024 fixture: cancel-style credit',30);
  ASSERT public.refundable_remaining(v_o2) = 70.00,
    'a 30.00 refund credited against the order must leave 70.00, got ' || public.refundable_remaining(v_o2)::text;

  -- ── 3. the review writer's credit shape: 'refund_request' keyed by request ─
  INSERT INTO public.refund_requests(id,order_id,user_id,amount,reason_code,details,status,approved_amount,reviewed_at)
  VALUES (v_req, v_o2, v_cust, 20, 'quality', '1024 fixture', 'approved', 20, now());
  INSERT INTO public.wallet_transactions(wallet_id,type,amount,reference_type,reference_id,description,balance_after)
  VALUES (v_wallet,'credit',20,'refund_request',v_req,'1024 fixture: review-style credit',50);
  ASSERT public.refundable_remaining(v_o2) = 50.00,
    'an approved-request credit of 20.00 must count too, expected 50.00 left, got ' || public.refundable_remaining(v_o2)::text;

  -- ── 4. a credit that is not a refund of the goods price must not count ────
  INSERT INTO public.wallet_transactions(wallet_id,type,amount,reference_type,reference_id,description,balance_after)
  VALUES (v_wallet,'credit',15,'delay_apology',v_o2,'1024 fixture: apology credit',65);
  ASSERT public.refundable_remaining(v_o2) = 50.00,
    'a delay apology is not a refund of the invoice and must not reduce it, got ' || public.refundable_remaining(v_o2)::text;

  -- ── 5. the insurance payout counts as refunded money too ──────────────────
  INSERT INTO public.merchant_insurance_ledger(merchant_id,kind,order_id,amount,balance_after,reason,actor_id)
  VALUES (v_merchant,'refund_payout',v_o2,-50,950,'1024 fixture payout',v_owner);
  ASSERT public.refundable_remaining(v_o2) = 0.00,
    '50.00 credited plus 50.00 paid out is the whole invoice, got ' || public.refundable_remaining(v_o2)::text;

  -- ── 6. the 130.00 case: the settle is refused at what is left ─────────────
  PERFORM set_config('request.jwt.claim.sub', v_cust::text, true);
  v_b := public.request_refund(v_o1,'quality','part of it was bad',30);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: the customer could not open a refund request: ' || v_b::text;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_b := public.admin_review_refund(
    (SELECT id FROM public.refund_requests WHERE order_id = v_o1 AND status='pending' LIMIT 1),
    true, 'approved 30', NULL);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: the owner could not approve the 30.00 refund: ' || v_b::text;
  ASSERT public.refundable_remaining(v_o1) = 70.00,
    'after the 30.00 approval the invoice must have 70.00 left, got ' || public.refundable_remaining(v_o1)::text;
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_o1) = 'paid',
    'a 30.00 approval on a 100.00 invoice must leave the order paid';

  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o1, 100, 'customer refund');
  ASSERT v_b->>'ok' = 'false' AND v_b->>'code' = 'AMOUNT_EXCEEDS_REFUNDABLE_REMAINING',
    '1024 test: a 100.00 settle on an invoice with 70.00 left must be refused with AMOUNT_EXCEEDS_REFUNDABLE_REMAINING, got ' || v_b::text;
  ASSERT (v_b->>'remaining')::numeric = 70.00,
    '1024 test: the refusal must name the 70.00 that is left, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=v_merchant;
  ASSERT v_bal = 1000.00, '1024 test: the refused settle must not debit the merchant insurance, balance ' || v_bal::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_insurance_ledger
                      WHERE order_id=v_o1 AND kind='refund_payout'),
    '1024 test: the refused settle must write no ledger row';
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_o1) = 'paid',
    '1024 test: the refused settle must leave the order paid';

  -- ── 7. the settle of what is left closes the invoice ──────────────────────
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o1, 70, 'the rest of the invoice');
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: a 70.00 settle must go through, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=v_merchant;
  ASSERT v_bal = 930.00, '1024 test: the 70.00 settle must debit 1000.00 -> 930.00, got ' || v_bal::text;
  ASSERT public.refundable_remaining(v_o1) = 0.00,
    '1024 test: after 30.00 credited and 70.00 settled nothing is left, got ' || public.refundable_remaining(v_o1)::text;
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_o1) = 'refunded',
    '1024 test: a settle that covers the last of the invoice must close the order';

  -- ── 8. one settle per order, and the money does not move twice ────────────
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_o1, 70, 'the rest of the invoice');
  ASSERT v_b->>'already' = 'true', '1024 test: a second settle must return already, got ' || v_b::text;
  SELECT balance INTO v_bal FROM public.merchant_insurance_accounts WHERE merchant_id=v_merchant;
  ASSERT v_bal = 930.00, '1024 test: the second settle must not debit again, balance ' || v_bal::text;

  -- ── 9. a cancel returns the remainder, not the invoice again ──────────────
  INSERT INTO public.refund_requests(id,order_id,user_id,amount,reason_code,details,status,approved_amount,reviewed_at)
  VALUES (gen_random_uuid(), v_o3, v_cust, 30, 'quality', '1024 fixture partial', 'approved', 30, now());
  INSERT INTO public.wallet_transactions(wallet_id,type,amount,reference_type,reference_id,description,balance_after)
  SELECT v_wallet,'credit',30,'refund_request',r.id,'1024 fixture: earlier partial refund on o3',95
    FROM public.refund_requests r WHERE r.order_id = v_o3;
  ASSERT public.refundable_remaining(v_o3) = 70.00,
    '1024 test: o3 must have 70.00 left before the cancel, got ' || public.refundable_remaining(v_o3)::text;
  PERFORM public._finalize_order_cancel(v_o3,'admin','customer asked',true,true,true);
  ASSERT (SELECT coalesce(sum(amount),0) FROM public.wallet_transactions
           WHERE type='credit'
             AND ( (reference_type='refund' AND reference_id=v_o3)
                OR (reference_type='refund_request'
                    AND reference_id IN (SELECT id FROM public.refund_requests WHERE order_id=v_o3)) )) = 100.00,
    '1024 test: the cancel must top o3 up to the invoice, not credit it a second time';
  ASSERT public.refundable_remaining(v_o3) = 0.00,
    '1024 test: o3 must be fully refunded after the cancel, got ' || public.refundable_remaining(v_o3)::text;

  -- ── 10. the untouched order still gets the whole invoice back ─────────────
  PERFORM public._finalize_order_cancel(v_o4,'admin','customer asked',true,true,true);
  ASSERT (SELECT coalesce(sum(amount),0) FROM public.wallet_transactions
           WHERE reference_type='refund' AND reference_id=v_o4) = 100.00,
    '1024 test: an untouched 100.00 order must still be refunded in full on cancel';
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_o4) = 'refunded',
    '1024 test: a fully refunded cancel must read refunded';

  -- ── 11. every writer reads the bound under the order row lock ─────────────
  DECLARE
    v_src text;
    v_sig text;
    v_lock text;
  BEGIN
    -- Anchored on the ORDER lock, not on the first FOR UPDATE in the body: admin_review_refund
    -- locks the refund_requests row first, so 'for update' anywhere would pass with the order
    -- lock removed entirely.
    FOREACH v_sig IN ARRAY ARRAY[
      'public.admin_review_refund(uuid,boolean,text,numeric)',
      'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)',
      'public.admin_settle_customer_refund_from_merchant_insurance(uuid,numeric,text)',
      'public.captain_report_customer_refused(uuid,text)']
    LOOP
      SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure(v_sig);
      v_lock := CASE WHEN v_sig LIKE 'public.admin_review_refund%'
                     THEN 'from public.orders where id = v_req.order_id for update'
                     ELSE 'from public.orders where id = p_order_id for update' END;
      ASSERT position(v_lock IN lower(v_src)) > 0,
        '1024 test: ' || v_sig || ' does not take the ORDER row lock - a lock on another row does not make its cap safe';
      ASSERT position('refundable_remaining' IN lower(v_src)) > position(v_lock IN lower(v_src)),
        '1024 test: ' || v_sig || ' reads refundable_remaining before it takes the order row lock';
    END LOOP;
  END;

  -- ── 12. the bound is not callable by a client ─────────────────────────────
  ASSERT NOT has_function_privilege('anon','public.refundable_remaining(uuid)','EXECUTE'),
    '1024 test: anon holds EXECUTE on refundable_remaining';
  ASSERT NOT has_function_privilege('authenticated','public.refundable_remaining(uuid)','EXECUTE'),
    '1024 test: authenticated holds EXECUTE on refundable_remaining, which reports any order''s refund state to any signed-in user';

  -- ── 13. the combination: every writer against one invoice ─────────────────
  -- Three fresh 100.00 invoices, paid and delivering, each with a 10.00 delivery fee. Before
  -- 1024 the refusal writer credits the invoice less the fee without asking what is left, so D
  -- returns 140.00 on a 100.00 invoice. The invariant at the end of this part runs over every
  -- order this file touched, so a new writer that overpays fails here without a new case.
  INSERT INTO public.users(id,email) VALUES (v_cap, v_cap::text||'@example.invalid');
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (v_driver, v_cap, 'zz-1024 captain');
  INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,payment_status,subtotal,delivery_fee,total_amount)
  VALUES (v_oD, v_cust, v_merchant, v_driver, 'delivering','paid',90,10,100),
         (v_oE, v_cust, v_merchant, null,     'delivered', 'paid',90,10,100),
         (v_oF, v_cust, v_merchant, v_driver, 'delivering','paid',90,10,100);
  -- E is delivered on purpose: request_refund refuses an order that has not been delivered, and
  -- E's case is the one that exercises that path. D and F stay delivering for the refusal cases.
  -- The coordinates are required (pickup and dropoff lat/long are NOT NULL) and the status has to
  -- be one rides_status_check accepts - 'inProgress' is not in that list, 'inTrip' is.
  INSERT INTO public.rides(id, order_id, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude)
  VALUES (v_ride, v_oD, 'inTrip', 30.04440000, 31.23570000, 30.06260000, 31.24970000),
         (gen_random_uuid(), v_oF, 'inTrip', 30.04440000, 31.23570000, 30.06260000, 31.24970000);

  -- D. settle 50.00, then the captain reports that the customer refused
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_oD, 50, 'partial settle before the refusal');
  ASSERT coalesce((v_b->>'ok')::boolean,false),
    '1024 test: the 50.00 settle must go through, got ' || v_b::text;
  PERFORM set_config('request.jwt.claim.sub', v_cap::text, true);
  v_b := public.captain_report_customer_refused(v_oD, 'the customer would not take it');
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  ASSERT coalesce((v_b->>'ok')::boolean,false),
    '1024 test: the refusal must go through, got ' || v_b::text;
  ASSERT (v_b->>'refunded')::numeric = 50.00,
    '1024 test: after a 50.00 settle the refusal may credit only the 50.00 that is left, not the 90.00 goods price; got ' || v_b::text;
  ASSERT public.refundable_remaining(v_oD) = 0.00,
    '1024 test: 50.00 settled plus 50.00 refused is the whole invoice, got ' || public.refundable_remaining(v_oD)::text;
  ASSERT (SELECT coalesce(sum(amount),0) FROM public.driver_earnings
           WHERE order_id = v_oD AND type = 'cancellation_compensation') = 10.00,
    '1024 test: the refusal must still pay the captain the 10.00 fee';

  -- E. settle 50.00, then approve the other 50.00: the invoice is fully back, once
  v_b := public.admin_settle_customer_refund_from_merchant_insurance(v_oE, 50, 'partial settle then an approval');
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: the 50.00 settle on E must go through, got ' || v_b::text;
  PERFORM set_config('request.jwt.claim.sub', v_cust::text, true);
  v_b := public.request_refund(v_oE,'quality','1024 fixture: the rest of it',50);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: the customer could not ask for the other 50.00: ' || v_b::text;
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_b := public.admin_review_refund(
    (SELECT id FROM public.refund_requests WHERE order_id=v_oE AND status='pending' LIMIT 1), true, 'the rest', null);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: the 50.00 approval on E must go through, got ' || v_b::text;
  ASSERT public.refundable_remaining(v_oE) = 0.00,
    '1024 test: 50.00 settled plus 50.00 approved is the whole invoice, got ' || public.refundable_remaining(v_oE)::text;

  -- F. the refusal alone: the goods price comes back and the fee stays behind
  PERFORM set_config('request.jwt.claim.sub', v_cap::text, true);
  v_b := public.captain_report_customer_refused(v_oF, 'the customer would not take it');
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  ASSERT coalesce((v_b->>'ok')::boolean,false), '1024 test: the refusal on F must go through, got ' || v_b::text;
  ASSERT (v_b->>'refunded')::numeric = 90.00,
    '1024 test: with nothing else returned the refusal still credits the invoice less the fee, got ' || v_b::text;
  ASSERT public.refundable_remaining(v_oF) = 10.00,
    '1024 test: after a refusal the 10.00 fee is the only money left, got ' || public.refundable_remaining(v_oF)::text;

  -- THE INVARIANT, over every order in this file.
  -- Money returned = the wallet credits that count as refunds of this order (both writers' keys)
  -- plus the merchant-insurance payouts booked against it. That money reached the customer too;
  -- under A17 the settle is the funding leg and the customer's own payment is a separate step,
  -- so this is a bound on the books, not a receipt.
  FOR v_rec IN SELECT id, total_amount FROM public.orders WHERE user_id = v_cust LOOP
    SELECT coalesce(sum(wt.amount),0) INTO v_credited
      FROM public.wallet_transactions wt JOIN public.wallets w ON w.id = wt.wallet_id
     WHERE w.user_id = v_cust AND wt.type = 'credit'
       AND ( (wt.reference_type = 'refund' AND wt.reference_id = v_rec.id)
          OR (wt.reference_type = 'refund_request'
              AND wt.reference_id IN (SELECT r.id FROM public.refund_requests r WHERE r.order_id = v_rec.id)) );
    SELECT coalesce(-sum(l.amount),0) INTO v_settled
      FROM public.merchant_insurance_ledger l
     WHERE l.order_id = v_rec.id AND l.kind = 'refund_payout';
    v_received := v_credited + v_settled;
    ASSERT v_received <= v_rec.total_amount,
      '1024 test INVARIANT: ' || v_received::text || ' was returned to the customer on a '
      || v_rec.total_amount::text || ' invoice (order ' || v_rec.id::text || ')';
    ASSERT public.refundable_remaining(v_rec.id) = v_rec.total_amount - v_received,
      '1024 test INVARIANT: refundable_remaining says ' || public.refundable_remaining(v_rec.id)::text
      || ' but the customer has received ' || v_received::text || ' of a ' || v_rec.total_amount::text
      || ' invoice (order ' || v_rec.id::text || ')';
  END LOOP;
END $test$;
ROLLBACK;
