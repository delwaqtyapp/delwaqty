-- 960: create_order refuses a checkout whose total is not the one the customer was
-- shown, and refuses it before any money moves. Fixtures roll back.
--
-- The order is two units at 100 plus 15 delivery = 215. Three cases:
--   1. the client sends 215.01 - TOTAL_MISMATCH, and nothing is left behind:
--      no order row, no ledger row, stock unchanged, balance unchanged;
--   2. the client sends 215 - the order is placed and paid;
--   3. the client sends nothing - today's path, the order is placed. This is the
--      case that proves the guard did not break every existing caller while
--      fixing the new one.
BEGIN;
DO $$
DECLARE
  c  uuid := gen_random_uuid(); o uuid := gen_random_uuid();
  mer uuid := gen_random_uuid(); pr uuid := gen_random_uuid();
  v_res jsonb; v_err text; v_ord uuid; v_bal numeric; v_stock int;
  v_tx int; v_orders int;
  v_items jsonb := jsonb_build_array(jsonb_build_object('product_id', NULL::uuid, 'quantity', 2));
BEGIN
  INSERT INTO auth.users(id,email) VALUES (c,c::text||'@x.i'),(o,o::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES
    (c,c::text||'@x.i','customer'),(o,o::text||'@x.i','merchant')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  UPDATE public.users SET full_name='zz960 customer', phone='+201000000960' WHERE id=c;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (mer, o, 'm960 Store', 15, 0, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (pr, mer, 'Item 960', 100, true, 10);

  v_items := jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 2));

  PERFORM set_config('delwaqty.ledger_write','on',true);
  INSERT INTO public.wallets(user_id, balance, currency) VALUES (c, 250, 'EGP');
  PERFORM set_config('delwaqty.ledger_write','off',true);

  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub',c,'role','authenticated')::text, true);

  PERFORM set_config('role','none',true);
  v_stock := (SELECT stock_quantity FROM public.products WHERE id=pr);
  PERFORM set_config('role','authenticated',true);

  -- ── 1. one piastre off: refused, and nothing survives the refusal ─────────
  v_err := NULL;
  BEGIN
    PERFORM public.create_order(mer, v_items, 'addr', 30.0, 31.0, 'wallet',
      NULL, NULL, 'm960a', p_expected_total => 215.01);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err LIKE 'TOTAL_MISMATCH%', '960: a piastre difference was not refused: %', v_err;
  ASSERT NOT EXISTS (SELECT 1 FROM public.orders WHERE idempotency_key='m960a'),
    '960: the refused checkout left an order row';
  SELECT count(*) INTO v_tx FROM public.wallet_transactions WHERE user_id=c;
  ASSERT v_tx = 0, '960: the refused checkout wrote % wallet ledger row(s)', v_tx;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id=pr) = v_stock,
    '960: the refused checkout kept the stock decrement';
  PERFORM set_config('role','authenticated',true);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 250, '960: the refused checkout moved the balance to %', v_bal;

  -- ── 2. the total the customer saw: the order goes through ────────────────
  v_res := public.create_order(mer, v_items, 'addr', 30.0, 31.0, 'wallet',
    NULL, NULL, 'm960b', p_expected_total => 215);
  ASSERT (v_res->>'ok')::boolean, '960: the matching total was refused: %', v_res;
  v_ord := (v_res->>'order_id')::uuid;
  ASSERT (v_res->>'total_amount')::numeric = 215, '960: unexpected total %', v_res->>'total_amount';
  ASSERT (SELECT payment_status FROM public.orders WHERE id=v_ord)='paid', '960: order not paid';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id=c;
  ASSERT v_bal = 35, '960: balance after the debit is %, expected 35', v_bal;
  ASSERT (SELECT count(*) FROM public.wallet_transactions
           WHERE user_id=c AND reference_type='order' AND reference_id=v_ord)=1,
    '960: no ledger row for the order debit';

  -- ── 3. no total sent: today's path, unchanged ────────────────────────────
  v_res := public.create_order(mer, v_items, 'addr', 30.0, 31.0, 'cash',
    NULL, NULL, 'm960c');
  ASSERT (v_res->>'ok')::boolean, '960: a caller that sends no total was refused: %', v_res;
  ASSERT (v_res->>'total_amount')::numeric = 215, '960: unexpected total without a guard %', v_res->>'total_amount';
  SELECT count(*) INTO v_orders FROM public.orders WHERE idempotency_key LIKE 'm960%';
  ASSERT v_orders = 2, '960: expected 2 order rows at the end, found %', v_orders;

  RAISE NOTICE '960_checkout_total_guard_test: all assertions passed';
END $$;
SELECT 'PASS: 960_checkout_total_guard_test.sql' AS result;
ROLLBACK;
