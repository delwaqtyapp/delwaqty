-- 623: wallet payment at checkout. create_order debits the wallet, marks the
-- order paid, refuses a short balance without leaving anything behind, and a
-- cancelled wallet order refunds exactly once. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  c  uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  mer uuid := gen_random_uuid(); pr uuid := gen_random_uuid();
  v_res jsonb; v_err text; v_ord uuid; v_bal numeric; v_tx int; v_stock int;
  v_total1 numeric; v_req uuid; adm uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) VALUES (c,c::text||'@x.i'),(o,o::text||'@x.i'),(adm,adm::text||'@x.i');
  -- handle_new_user already created these rows from the auth.users insert,
  -- so the role has to be set on conflict; DO NOTHING left every fixture a
  -- customer and the owner probe below ran without the financial permission.
  INSERT INTO public.users(id,email,role) VALUES
    (c,c::text||'@x.i','customer'),(o,o::text||'@x.i','merchant'),
    (adm,adm::text||'@x.i','owner')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (mer, o, 'm623 Store', 15, 0, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (pr, mer, 'Item 623', 100, true, 10);

  -- wallet funded to 250 through the ledger path's flag, as a real credit would
  PERFORM set_config('delwaqty.ledger_write','on',true);
  INSERT INTO public.wallets(user_id, balance, currency) VALUES (c, 250, 'EGP');
  PERFORM set_config('delwaqty.ledger_write','off',true);

  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',c,'role','authenticated')::text, true);

  -- ── 1. a funded wallet pays: order paid, balance down, one ledger row ────
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id',pr,'quantity',2)),
    'addr', 30.0, 31.0, 'wallet', NULL, NULL, 'm623a');
  ASSERT (v_res->>'ok')::boolean, '623: wallet order failed: %', v_res;
  v_ord := (v_res->>'order_id')::uuid;
  v_total1 := (v_res->>'total_amount')::numeric;   -- 2 x 100 + 15 delivery = 215
  ASSERT v_total1 = 215, format('623: unexpected order total %s', v_total1);
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_ord)='paid', '623: wallet order not paid';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 35, format('623: balance after the debit is %s, expected 35', v_bal);
  ASSERT (SELECT count(*) FROM public.wallet_transactions
           WHERE user_id=c AND reference_type='order' AND reference_id=v_ord)=1,
    '623: no ledger row for the order debit';

  -- ── 2. a replayed key does not debit twice ───────────────────────────────
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id',pr,'quantity',2)),
    'addr', 30.0, 31.0, 'wallet', NULL, NULL, 'm623a');
  ASSERT (v_res->>'idempotent_replay')::boolean, '623: replay not detected';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 250 - v_total1, format('623: replay debited twice, balance %s', v_bal);
  ASSERT (SELECT count(*) FROM public.wallet_transactions
           WHERE reference_type='order' AND reference_id=v_ord)=1,
    '623: replay wrote a second ledger row';

  -- ── 3. a short balance refuses and leaves nothing behind ─────────────────
  -- The stock is captured here, after step 1 took two units, and as owner:
  -- authenticated has no SELECT on products since the 532 lockdown.
  PERFORM set_config('role','none',true);
  v_stock := (SELECT stock_quantity FROM public.products WHERE id=pr);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id',pr,'quantity',8)),
      'addr', 30.0, 31.0, 'wallet', NULL, NULL, 'm623b');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err LIKE 'INSUFFICIENT_WALLET_BALANCE%',
    format('623: short balance not refused: %s', v_err);
  ASSERT NOT EXISTS (SELECT 1 FROM public.orders WHERE idempotency_key='m623b'),
    '623: failed wallet order left a row';
  -- products has no SELECT grant to authenticated since the 532 lockdown, so
  -- the stock read-back runs as owner.
  PERFORM set_config('role','none',true);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id=pr) = v_stock,
    '623: failed wallet order kept the stock decrement';
  PERFORM set_config('role','authenticated',true);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 250 - v_total1,
    format('623: failed wallet order moved the balance to %s', v_bal);

  -- ── 4. cash and card are unchanged ───────────────────────────────────────
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id',pr,'quantity',1)),
    'addr', 30.0, 31.0, 'cash', NULL, NULL, 'm623c');
  ASSERT (v_res->>'ok')::boolean, format('623: cash order failed: %s', v_res);
  ASSERT (SELECT payment_status FROM public.orders WHERE id=(v_res->>'order_id')::uuid)='pending',
    '623: cash order should stay pending';
  v_err := NULL;
  BEGIN
    PERFORM public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id',pr,'quantity',1)),
      'addr', 30.0, 31.0, 'card', NULL, NULL, 'm623d');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err LIKE 'CARD_PAYMENT_NOT_AVAILABLE%',
    format('623: card not rejected: %s', v_err);

  -- ── 5. cancelling a wallet order refunds exactly once ────────────────────
  v_res := public.cancel_order(v_ord, 'm623 test cancel');
  ASSERT (v_res->>'ok')::boolean, format('623: cancel failed: %s', v_res);
  ASSERT (v_res->>'refunded')::boolean, '623: cancel did not report a refund';
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_ord)='refunded', '623: not refunded';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 250, format('623: refund did not restore the balance: %s', v_bal);
  -- Credit ledger rows carry no user_id, so the refund is identified by its
  -- reference alone.
  SELECT count(*) INTO v_tx FROM public.wallet_transactions
   WHERE reference_type='refund' AND reference_id=v_ord;
  ASSERT v_tx = 1, format('623: expected exactly one refund row, got %s', v_tx);
  v_res := public.cancel_order(v_ord, 'm623 second cancel');
  ASSERT (v_res->>'code')='NOT_CANCELLABLE', format('623: second cancel ran: %s', v_res);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 250, format('623: second cancel credited again: %s', v_bal);

  -- ── 6. an admin refund cannot pay a second time for the same order ───────
  -- admin_review_refund only credits an order still at payment_status 'paid';
  -- the cancel above moved it to 'refunded', so approval must refuse.
  -- The fixture row and the balance read happen as owner: authenticated can
  -- only SELECT refund_requests, and the wallets policy hides another user's
  -- row once the identity switches to the admin.
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  PERFORM set_config('role','none',true);
  INSERT INTO public.refund_requests(order_id, user_id, amount, reason_code)
    VALUES (v_ord, c, v_total1, 'other') RETURNING id INTO v_req;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',adm,'role','authenticated')::text, true);
  v_res := public.admin_review_refund(v_req, true, 'm623 double refund probe', NULL);
  ASSERT (v_res->>'ok')::boolean IS NOT TRUE,
    format('623: admin refund of a refunded order ran: %s', v_res);
  ASSERT (v_res->>'code')='NOT_REFUNDABLE',
    format('623: expected NOT_REFUNDABLE, got %s', v_res);
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO v_tx FROM public.wallet_transactions
   WHERE reference_type='refund_request' AND reference_id=v_req;
  ASSERT v_tx = 0, '623: admin approval wrote a credit row for a refunded order';
  ASSERT (SELECT balance FROM public.wallets WHERE user_id=c) = 250,
    '623: admin approval credited a refunded order';
  PERFORM set_config('role','authenticated',true);
END $$;
SELECT '623 assertions passed; fixtures rolled back' AS result;
ROLLBACK;
