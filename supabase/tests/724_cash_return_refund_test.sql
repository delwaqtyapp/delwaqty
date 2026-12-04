-- Run after 724. Fixtures rolled back.
-- Verifies the cash return/refund flow (owner decision 2026-12-04 07:53):
--   A. order_return_eligibility: non-food cash order is eligible with the
--      right goods/delivery amounts; food/drink is FOOD_OR_DRINK; a
--      non-cash order is NOT_CASH_ORDER; not-delivered / stale orders refuse.
--   B. request_cash_return: creates a kind='return' row for the goods amount
--      (total - delivery fee); food/drink refused; a second live request refused.
--   C. request_refund on a cash order returns CASH_USE_RETURN (wallet path closed).
--   D. admin_review_cash_return: approving without condition_ok is refused;
--      approving with condition_ok=true and a return fee of 25 on goods 200
--      approves with cash_back 175 (the customer bears both delivery costs);
--      the wallet is NOT credited and the order stays 'paid'.
--   E. confirm_cash_return_handed records the handover once.
--   F. admin_review_refund refuses a return row (CASH_USE_RETURN) and
--      admin_review_cash_return refuses a wallet-refund row (NOT_A_RETURN).
--   G. Regression: a non-cash (InstaPay) order still refunds to the wallet
--      through the 457 path, and the admin list exposes the new columns.
BEGIN;
CREATE TEMP TABLE t724 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS customer_id,
  gen_random_uuid() AS m_cloth_id, gen_random_uuid() AS m_food_id,
  gen_random_uuid() AS o_cash_id, gen_random_uuid() AS o_cash2_id,
  gen_random_uuid() AS o_cash3_id, gen_random_uuid() AS o_food_id,
  gen_random_uuid() AS o_wallet_id, gen_random_uuid() AS o_wallet2_id,
  gen_random_uuid() AS o_prep_id, gen_random_uuid() AS o_unpaid_id,
  gen_random_uuid() AS o_old_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT owner_id, 'zz724-owner@example.invalid', '{"user_type":"owner"}'::jsonb FROM t724
  UNION ALL SELECT customer_id, 'zz724-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t724;
UPDATE public.users u SET role = 'owner', user_type = 'owner', verification_status = 'approved'
  FROM t724 WHERE u.id = t724.owner_id;
UPDATE public.users u SET role = 'customer', user_type = 'customer', verification_status = 'approved'
  FROM t724 WHERE u.id = t724.customer_id;
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating)
  SELECT m_cloth_id, owner_id, 'zz724 cloth', 'zz724-owner@example.invalid',
    'clothing', 'active', true, 20, 0, 30, 5.0 FROM t724
  UNION ALL
  SELECT m_food_id, owner_id, 'zz724 food', 'zz724-owner@example.invalid',
    'restaurant', 'active', true, 15, 0, 30, 5.0 FROM t724;
INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
  subtotal, delivery_fee, total_amount)
  SELECT o_cash_id, customer_id, m_cloth_id, 'delivered', 'paid', 'cash', 200, 20, 220 FROM t724
  UNION ALL SELECT o_cash2_id, customer_id, m_cloth_id, 'delivered', 'paid', 'cash', 200, 20, 220 FROM t724
  UNION ALL SELECT o_cash3_id, customer_id, m_cloth_id, 'delivered', 'paid', 'cash', 200, 20, 220 FROM t724
  UNION ALL SELECT o_food_id, customer_id, m_food_id, 'delivered', 'paid', 'cash', 100, 15, 115 FROM t724
  UNION ALL SELECT o_wallet_id, customer_id, m_cloth_id, 'delivered', 'paid', 'instapay', 150, 10, 160 FROM t724
  UNION ALL SELECT o_wallet2_id, customer_id, m_cloth_id, 'delivered', 'paid', 'instapay', 150, 10, 160 FROM t724
  UNION ALL SELECT o_prep_id, customer_id, m_cloth_id, 'preparing', 'paid', 'cash', 200, 20, 220 FROM t724
  UNION ALL SELECT o_unpaid_id, customer_id, m_cloth_id, 'delivered', 'pending', 'cash', 200, 20, 220 FROM t724;
INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
  subtotal, delivery_fee, total_amount, created_at)
  SELECT o_old_id, customer_id, m_cloth_id, 'delivered', 'paid', 'cash', 200, 20, 220,
    now() - interval '20 days' FROM t724;
INSERT INTO public.wallets(user_id, balance, currency)
  SELECT customer_id, 0, 'EGP' FROM t724;
GRANT SELECT ON t724 TO authenticated;
DO $$ DECLARE t record; v jsonb; v_req uuid; v_req2 uuid; v_bal numeric; v_rows jsonb; v_status text; v_ok boolean; BEGIN
  SELECT * INTO t FROM t724;
  SET LOCAL ROLE authenticated;

  -- A. eligibility, as the customer.
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.customer_id, 'role', 'authenticated')::text, true);
  v := public.order_return_eligibility(t.o_cash_id);
  ASSERT (v->>'ok')::boolean AND (v->>'eligible')::boolean AND (v->>'code') = 'OK',
    '724A: cash non-food order must be eligible';
  ASSERT (v->>'goods_amount')::numeric = 200 AND (v->>'delivery_fee')::numeric = 20,
    '724A: goods must be total minus delivery fee (200 / 20)';
  v := public.order_return_eligibility(t.o_food_id);
  ASSERT (v->>'eligible')::boolean IS FALSE AND (v->>'code') = 'FOOD_OR_DRINK',
    '724A: food/drink order must not be returnable';
  v := public.order_return_eligibility(t.o_wallet_id);
  ASSERT (v->>'eligible')::boolean IS FALSE AND (v->>'code') = 'NOT_CASH_ORDER',
    '724A: non-cash order must not use the return path';
  v := public.order_return_eligibility(t.o_prep_id);
  ASSERT (v->>'code') = 'NOT_DELIVERED', '724A: not-delivered order must refuse';
  v := public.order_return_eligibility(t.o_old_id);
  ASSERT (v->>'code') = 'WINDOW_EXPIRED', '724A: 20-day-old order must refuse';

  -- B. request a return on the cash clothing order.
  v := public.request_cash_return(t.o_cash_id, 'quality', 'zz724 test');
  ASSERT (v->>'ok')::boolean AND (v->>'goods_amount')::numeric = 200,
    '724B: cash return must be accepted for goods 200';
  v_req := (v->>'request_id')::uuid;
  SELECT kind, amount INTO v_status, v_bal FROM public.refund_requests WHERE id = v_req;
  ASSERT v_status = 'return', '724B: row kind must be return';
  v := public.request_cash_return(t.o_cash_id, 'quality', 'zz724 again');
  ASSERT (v->>'code') = 'ALREADY_REQUESTED', '724B: second live request must refuse';
  v := public.request_cash_return(t.o_food_id, 'quality', 'zz724 food');
  ASSERT (v->>'code') = 'FOOD_OR_DRINK', '724B: food return request must refuse';

  -- C. the wallet path is closed for cash orders.
  v := public.request_refund(t.o_cash2_id, 'quality', 'zz724 wallet path');
  ASSERT (v->>'code') = 'CASH_USE_RETURN', '724C: request_refund must refuse cash orders';

  -- F (order matters: review the return row as the owner first for the
  -- CASH_USE_RETURN check on admin_review_refund, then the return review).
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.owner_id, 'role', 'authenticated')::text, true);
  v := public.admin_review_refund(v_req, true, NULL);
  ASSERT (v->>'code') = 'CASH_USE_RETURN',
    '724F: admin_review_refund must refuse a return row';
  v := public.admin_review_cash_return(v_req, true, NULL, false, NULL);
  ASSERT (v->>'code') = 'CONDITION_NOT_OK',
    '724D: approving a return without condition_ok must refuse';

  -- D. approve with condition_ok and a 25 return fee: cash back 175.
  v := public.admin_review_cash_return(v_req, true, 'zz724 ok', true, 25);
  ASSERT (v->>'ok')::boolean AND (v->>'cash_back')::numeric = 175
    AND (v->>'return_delivery_fee')::numeric = 25,
    '724D: cash_back must be goods minus return fee (200 - 25 = 175)';
  SELECT status, cash_back, condition_ok INTO v_status, v_bal, v_ok
    FROM public.refund_requests WHERE id = v_req;
  ASSERT v_status = 'approved' AND v_bal = 175 AND v_ok IS TRUE,
    '724D: row must be approved at 175 with condition_ok';
  SELECT payment_status INTO v_status FROM public.orders WHERE id = t.o_cash_id;
  ASSERT v_status = 'paid', '724D: cash order stays paid (no wallet credit, no refunded flag)';
  -- The customer has no wallet row yet (wallets are created lazily on the
  -- first wallet credit), so read the balance as 0 when the row is absent.
  SELECT COALESCE((SELECT balance FROM public.wallets
                    WHERE user_id = t.customer_id), 0) INTO v_bal;
  ASSERT v_bal = 0, '724D: wallet must not be credited by a cash return';

  -- E. hand the cash over, once.
  v := public.confirm_cash_return_handed(v_req);
  ASSERT (v->>'ok')::boolean AND (v->>'status') = 'handed',
    '724E: confirming the handover must succeed';
  v := public.confirm_cash_return_handed(v_req);
  ASSERT (v->>'code') = 'ALREADY_HANDED', '724E: second handover must refuse';

  -- F continued: the return review refuses a wallet-refund row.
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.customer_id, 'role', 'authenticated')::text, true);
  v := public.request_refund(t.o_wallet2_id, 'quality', 'zz724 wallet2');
  ASSERT (v->>'ok')::boolean, '724F: wallet refund request must be accepted';
  v_req2 := (v->>'request_id')::uuid;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', t.owner_id, 'role', 'authenticated')::text, true);
  v := public.admin_review_cash_return(v_req2, true, NULL, true, 10);
  ASSERT (v->>'code') = 'NOT_A_RETURN',
    '724F: admin_review_cash_return must refuse a wallet-refund row';
  v := public.admin_list_refund_requests('all', 50);
  ASSERT (v->>'ok')::boolean, '724G: admin list must answer';
  SELECT (v->'requests') INTO v_rows;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_rows) x
                  WHERE (x->>'kind') = 'return' AND (x->>'cash_back')::numeric = 175),
    '724G: admin list must expose kind and cash_back';

  -- G. regression: the InstaPay order still refunds to the wallet.
  v := public.request_refund(t.o_wallet_id, 'quality', 'zz724 wallet');
  ASSERT (v->>'ok')::boolean, '724G: wallet refund request must be accepted';
  v_req2 := (v->>'request_id')::uuid;
  v := public.admin_review_refund(v_req2, true, NULL);
  ASSERT (v->>'ok')::boolean AND (v->>'amount')::numeric = 160,
    '724G: wallet refund approval must credit 160';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = t.customer_id;
  ASSERT v_bal = 160, '724G: wallet balance must be 160 after the refund';
  SELECT payment_status INTO v_status FROM public.orders WHERE id = t.o_wallet_id;
  ASSERT v_status = 'refunded', '724G: fully refunded order must read refunded';
END $$;
RESET ROLE;
SELECT 'PASS724: cash return/refund flow' result;
ROLLBACK;
