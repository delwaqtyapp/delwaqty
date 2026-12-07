-- Run after migration 1012. Fixtures and rows roll back.
--
-- The point of the check: the checkout screen shows a total and the button says that number.
-- create_order prices the order itself, so without this the two can disagree and the customer is
-- charged a figure they never saw. The two cases below are the whole behaviour:
--
--   1. the client's total differs from the server's: the order is refused, and nothing it would
--      have done survives - no order row, no stock movement, and no wallet debit, which is what
--      makes the refusal worth having rather than a message after the charge;
--   2. the client's total matches: the order goes through, exactly once, and a retry with the
--      same idempotency key returns the same order instead of a second one.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid();   -- customer
  o uuid := gen_random_uuid();   -- merchant owner
  mer uuid := gen_random_uuid();
  pr uuid := gen_random_uuid();
  v_res jsonb;
  v_oid uuid;
  v_oid2 uuid;
  v_bal numeric;
  v_stock integer;
  v_orders integer;
  v_refused boolean := false;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(o,o::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES
    (c,c::text||'@example.invalid','customer'),
    (o,o::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET full_name='zz-1012 customer', phone='+201000000111' WHERE id=c;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (mer, o, '1012 Fixture Store', 15, 20, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (pr, mer, '1012 Item', 50, true, 10);
  -- 410 refuses a nonzero wallet row without the ledger-write flag; this is the
  -- same transaction-local window 623 funds its fixture in.
  PERFORM set_config('delwaqty.ledger_write','on',true);
  INSERT INTO public.wallets(user_id, balance, currency) VALUES (c, 500, 'EGP')
    ON CONFLICT (user_id) DO UPDATE SET balance = 500;
  PERFORM set_config('delwaqty.ledger_write','off',true);

  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);

  -- 2 x 50 + 15 delivery = 115. The customer's screen said 100: a stale price, exactly the
  -- case this exists for.
  BEGIN
    SELECT public.create_order(
      p_merchant_id => mer,
      p_items => jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 2)),
      p_delivery_address => 'Test address',
      p_delivery_latitude => 30.0,
      p_delivery_longitude => 31.0,
      p_payment_method => 'wallet',
      p_idempotency_key => 'idem-1012-a',
      p_expected_total => 100)
      INTO v_res;
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'TOTAL_MISMATCH%' THEN
      RAISE EXCEPTION '1012 A: expected a total mismatch, got: %', SQLERRM;
    END IF;
    v_refused := true;
  END;
  IF NOT v_refused THEN
    RAISE EXCEPTION '1012 A: an order was created for a total the customer was never shown: %', v_res;
  END IF;

  -- Nothing the refused call would have done survives the raise.
  PERFORM set_config('role','service_role',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO v_orders FROM public.orders WHERE user_id = c AND merchant_id = mer;
  IF v_orders <> 0 THEN
    RAISE EXCEPTION '1012 A: % order row(s) left behind by the refused checkout', v_orders;
  END IF;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = pr;
  IF v_stock <> 10 THEN
    RAISE EXCEPTION '1012 A: stock moved to % on a refused checkout, expected 10', v_stock;
  END IF;
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = c;
  IF v_bal <> 500 THEN
    RAISE EXCEPTION '1012 A: the wallet was debited to % on a refused checkout, expected 500', v_bal;
  END IF;

  -- The matching total goes through, once.
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT public.create_order(
    p_merchant_id => mer,
    p_items => jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 2)),
    p_delivery_address => 'Test address',
    p_delivery_latitude => 30.0,
    p_delivery_longitude => 31.0,
    p_payment_method => 'wallet',
    p_idempotency_key => 'idem-1012-b',
    p_expected_total => 115)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION '1012 B: create_order refused a matching total: %', v_res;
  END IF;
  IF (v_res->>'total_amount')::numeric <> 115 THEN
    RAISE EXCEPTION '1012 B: total is %, expected 115', v_res->>'total_amount';
  END IF;
  v_oid := (v_res->>'order_id')::uuid;

  -- The same key again, with the same total, returns the same order.
  SELECT public.create_order(
    p_merchant_id => mer,
    p_items => jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 2)),
    p_delivery_address => 'Test address',
    p_delivery_latitude => 30.0,
    p_delivery_longitude => 31.0,
    p_payment_method => 'wallet',
    p_idempotency_key => 'idem-1012-b',
    p_expected_total => 115)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION '1012 B: the retry failed: %', v_res;
  END IF;
  v_oid2 := (v_res->>'order_id')::uuid;
  IF v_oid2 IS DISTINCT FROM v_oid THEN
    RAISE EXCEPTION '1012 B: the retry created a second order (% then %)', v_oid, v_oid2;
  END IF;

  PERFORM set_config('role','service_role',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  SELECT count(*) INTO v_orders FROM public.orders WHERE user_id = c AND merchant_id = mer;
  IF v_orders <> 1 THEN
    RAISE EXCEPTION '1012 B: % order row(s), expected exactly 1', v_orders;
  END IF;
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = pr;
  IF v_stock <> 8 THEN
    RAISE EXCEPTION '1012 B: stock is %, expected 8 after one order of 2', v_stock;
  END IF;
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = c;
  IF v_bal <> 385 THEN
    RAISE EXCEPTION '1012 B: wallet balance is %, expected 385 after one 115 charge', v_bal;
  END IF;

  -- A caller that does not send the total keeps working: the parameter defaults to NULL and the
  -- check is skipped. The contract migration removes that default once the app ships.
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT public.create_order(
    p_merchant_id => mer,
    p_items => jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
    p_delivery_address => 'Test address',
    p_delivery_latitude => 30.0,
    p_delivery_longitude => 31.0,
    p_payment_method => 'cash',
    p_idempotency_key => 'idem-1012-c')
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION '1012 C: an order without an expected total was refused: %', v_res;
  END IF;
END
$$;
ROLLBACK;
