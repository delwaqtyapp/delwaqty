-- Test for migration 751: automatic offer discount at checkout (R5-OFF-02).
-- Run after migration 751. Fixtures and rows roll back.
-- Verifies: a live 10% automatic offer discounts the order (R5-OFF-02 repro:
-- subtotal 50, discount 5, fee 15, total 60); no offer leaves the checkout
-- unchanged; invalid offers (150 pct / -20 pct / 0 pct) are never honored;
-- the best of several valid offers wins; a product-scoped offer discounts
-- only its product's lines; a coupon code wins and no offer stacks on it;
-- expired / not-yet-started offers do not apply; minimum_order is honored;
-- maximum_discount caps the amount; a non-automatic offer does not apply;
-- a fixed-amount offer applies; an inactive offer does not apply; the
-- idempotent wrapper path applies the offer too.
-- Fixture note: merchants have NULL coordinates, so the 349/350 delivery-zone
-- check is skipped (same as the 705 test). Fixture uses baseline columns
-- only, so the test does not depend on 704/705 having applied.
BEGIN;
DO $$
DECLARE
  cu uuid := gen_random_uuid();          -- customer
  mo uuid := gen_random_uuid();          -- merchant owner
  m_naked uuid := gen_random_uuid();
  m_10 uuid := gen_random_uuid();
  m_bad uuid := gen_random_uuid();
  m_best uuid := gen_random_uuid();
  m_scope uuid := gen_random_uuid();
  m_cpn uuid := gen_random_uuid();
  m_win uuid := gen_random_uuid();
  m_min uuid := gen_random_uuid();
  m_cap uuid := gen_random_uuid();
  m_man uuid := gen_random_uuid();
  m_fix uuid := gen_random_uuid();
  m_off uuid := gen_random_uuid();
  m_wrap uuid := gen_random_uuid();
  p_naked uuid := gen_random_uuid();
  p_10 uuid := gen_random_uuid();
  p_bad uuid := gen_random_uuid();
  p_best uuid := gen_random_uuid();
  p_a uuid := gen_random_uuid();
  p_b uuid := gen_random_uuid();
  p_cpn uuid := gen_random_uuid();
  p_win uuid := gen_random_uuid();
  p_min uuid := gen_random_uuid();
  p_cap uuid := gen_random_uuid();
  p_man uuid := gen_random_uuid();
  p_fix uuid := gen_random_uuid();
  p_off uuid := gen_random_uuid();
  p_wrap uuid := gen_random_uuid();
  o_10 uuid := gen_random_uuid();
  o_150 uuid := gen_random_uuid();
  o_neg uuid := gen_random_uuid();
  o_zero uuid := gen_random_uuid();
  o_b10 uuid := gen_random_uuid();
  o_b15 uuid := gen_random_uuid();
  o_scope uuid := gen_random_uuid();
  o_cpn10 uuid := gen_random_uuid();
  o_exp uuid := gen_random_uuid();
  o_fut uuid := gen_random_uuid();
  o_min uuid := gen_random_uuid();
  o_cap uuid := gen_random_uuid();
  o_man uuid := gen_random_uuid();
  o_fix uuid := gen_random_uuid();
  o_off uuid := gen_random_uuid();
  o_wrap uuid := gen_random_uuid();
  cpn uuid := gen_random_uuid();
  v_res jsonb;
  v_oid uuid;
  v_num numeric;
  v_id uuid;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (cu, cu::text || '@example.invalid'),
    (mo, mo::text || '@example.invalid');
  INSERT INTO public.users(id, email, role) VALUES
    (cu, cu::text || '@example.invalid', 'customer'),
    (mo, mo::text || '@example.invalid', 'customer')
    ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status, delivery_fee)
    VALUES
    (m_naked, mo, 'T751-NAKED', 'restaurant', 'active', 15),
    (m_10, mo, 'T751-10', 'restaurant', 'active', 15),
    (m_bad, mo, 'T751-BAD', 'restaurant', 'active', 15),
    (m_best, mo, 'T751-BEST', 'restaurant', 'active', 15),
    (m_scope, mo, 'T751-SCOPE', 'restaurant', 'active', 15),
    (m_cpn, mo, 'T751-CPN', 'restaurant', 'active', 15),
    (m_win, mo, 'T751-WIN', 'restaurant', 'active', 15),
    (m_min, mo, 'T751-MIN', 'restaurant', 'active', 15),
    (m_cap, mo, 'T751-CAP', 'restaurant', 'active', 15),
    (m_man, mo, 'T751-MAN', 'restaurant', 'active', 15),
    (m_fix, mo, 'T751-FIX', 'restaurant', 'active', 15),
    (m_off, mo, 'T751-OFF', 'restaurant', 'active', 15),
    (m_wrap, mo, 'T751-WRAP', 'restaurant', 'active', 15);
  INSERT INTO public.products(id, merchant_id, category, name, price, is_available, stock_quantity)
    VALUES
    (p_naked, m_naked, 'food', 'T751-NAKED', 50, true, 10),
    (p_10, m_10, 'food', 'T751-10', 50, true, 10),
    (p_bad, m_bad, 'food', 'T751-BAD', 50, true, 10),
    (p_best, m_best, 'food', 'T751-BEST', 50, true, 10),
    (p_a, m_scope, 'food', 'T751-A', 50, true, 10),
    (p_b, m_scope, 'food', 'T751-B', 30, true, 10),
    (p_cpn, m_cpn, 'food', 'T751-CPN', 50, true, 10),
    (p_win, m_win, 'food', 'T751-WIN', 50, true, 10),
    (p_min, m_min, 'food', 'T751-MIN', 50, true, 10),
    (p_cap, m_cap, 'food', 'T751-CAP', 50, true, 10),
    (p_man, m_man, 'food', 'T751-MAN', 50, true, 10),
    (p_fix, m_fix, 'food', 'T751-FIX', 50, true, 10),
    (p_off, m_off, 'food', 'T751-OFF', 50, true, 10),
    (p_wrap, m_wrap, 'food', 'T751-WRAP', 50, true, 10);
  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value, minimum_order, maximum_discount, product_ids, is_active, is_automatic, starts_at, expires_at)
    VALUES
    (o_10, m_10, 'T751-10PCT', 'percentage', 10, 0, NULL, jsonb_build_array(p_10::text), true, true, NULL, NULL),
    (o_150, m_bad, 'T751-150PCT', 'percentage', 150, 0, NULL, jsonb_build_array(p_bad::text), true, true, NULL, NULL),
    (o_neg, m_bad, 'T751-NEG20', 'percentage', -20, 0, NULL, jsonb_build_array(p_bad::text), true, true, NULL, NULL),
    (o_zero, m_bad, 'T751-ZERO', 'percentage', 0, 0, NULL, jsonb_build_array(p_bad::text), true, true, NULL, NULL),
    (o_b10, m_best, 'T751-B10', 'percentage', 10, 0, NULL, '[]'::jsonb, true, true, NULL, NULL),
    (o_b15, m_best, 'T751-B15', 'percentage', 15, 0, NULL, '[]'::jsonb, true, true, NULL, NULL),
    (o_scope, m_scope, 'T751-SCOPE-B', 'percentage', 10, 0, NULL, jsonb_build_array(p_b::text), true, true, NULL, NULL),
    (o_cpn10, m_cpn, 'T751-CPN10', 'percentage', 10, 0, NULL, '[]'::jsonb, true, true, NULL, NULL),
    (o_exp, m_win, 'T751-EXPIRED', 'percentage', 10, 0, NULL, '[]'::jsonb, true, true, NULL, now() - interval '1 hour'),
    (o_fut, m_win, 'T751-FUTURE', 'percentage', 10, 0, NULL, '[]'::jsonb, true, true, now() + interval '1 hour', NULL),
    (o_min, m_min, 'T751-MIN100', 'percentage', 10, 100, NULL, '[]'::jsonb, true, true, NULL, NULL),
    (o_cap, m_cap, 'T751-CAP5', 'percentage', 50, 0, 5, '[]'::jsonb, true, true, NULL, NULL),
    (o_man, m_man, 'T751-MANUAL', 'percentage', 10, 0, NULL, '[]'::jsonb, true, false, NULL, NULL),
    (o_fix, m_fix, 'T751-FIXED7', 'fixed', 7, 0, NULL, '[]'::jsonb, true, true, NULL, NULL),
    (o_off, m_off, 'T751-INACTIVE', 'percentage', 10, 0, NULL, '[]'::jsonb, false, true, NULL, NULL),
    (o_wrap, m_wrap, 'T751-WRAP10', 'percentage', 10, 0, NULL, '[]'::jsonb, true, true, NULL, NULL);
  INSERT INTO public.coupons(id, code, discount_type, discount_value, merchant_id, is_active)
    VALUES (cpn, 'T751-CPN', 'percentage', 20, m_cpn, true);

  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);

  -- 1. R5-OFF-02 repro: one live 10% automatic offer on the product.
  --    Subtotal 50, discount 5, fee 15, total 60; offer id recorded.
  SELECT public.create_order(m_10,
    jsonb_build_array(jsonb_build_object('product_id', p_10, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-10', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION '10pct order failed: %', v_res;
  END IF;
  v_oid := (v_res->>'order_id')::uuid;
  IF (v_res->>'discount')::numeric <> 5 THEN
    RAISE EXCEPTION '10pct return discount: expected 5, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 60 THEN
    RAISE EXCEPTION '10pct return total: expected 60, got %', v_res->>'total_amount';
  END IF;
  IF (v_res->>'offer_id')::uuid <> o_10 THEN
    RAISE EXCEPTION '10pct return offer_id: expected %, got %', o_10, v_res->>'offer_id';
  END IF;
  SELECT discount INTO v_num FROM public.orders WHERE id = v_oid;
  IF v_num <> 5 THEN
    RAISE EXCEPTION '10pct row discount: expected 5, got %', v_num;
  END IF;
  SELECT total_amount INTO v_num FROM public.orders WHERE id = v_oid;
  IF v_num <> 60 THEN
    RAISE EXCEPTION '10pct row total: expected 60, got %', v_num;
  END IF;
  SELECT applied_offer_id INTO v_id FROM public.orders WHERE id = v_oid;
  IF v_id <> o_10 THEN
    RAISE EXCEPTION '10pct row applied_offer_id: expected %, got %', o_10, v_id;
  END IF;

  -- 2. No offer: checkout unchanged (subtotal 50, discount 0, total 65).
  SELECT public.create_order(m_naked,
    jsonb_build_array(jsonb_build_object('product_id', p_naked, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-naked', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'naked order failed: %', v_res;
  END IF;
  v_oid := (v_res->>'order_id')::uuid;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'naked discount: expected 0, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 65 THEN
    RAISE EXCEPTION 'naked total: expected 65, got %', v_res->>'total_amount';
  END IF;
  SELECT applied_offer_id INTO v_id FROM public.orders WHERE id = v_oid;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'naked applied_offer_id: expected NULL, got %', v_id;
  END IF;

  -- 3. Invalid offers (150 pct / -20 pct / 0 pct) are never honored.
  SELECT public.create_order(m_bad,
    jsonb_build_array(jsonb_build_object('product_id', p_bad, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-bad', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'bad-offers order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'bad-offers discount: expected 0, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 65 THEN
    RAISE EXCEPTION 'bad-offers total: expected 65, got %', v_res->>'total_amount';
  END IF;

  -- 4. Best wins: 10 pct + 15 pct live -> 15 pct applies (7.5 on 50).
  SELECT public.create_order(m_best,
    jsonb_build_array(jsonb_build_object('product_id', p_best, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-best', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'best-wins order failed: %', v_res;
  END IF;
  v_oid := (v_res->>'order_id')::uuid;
  IF (v_res->>'discount')::numeric <> 7.5 THEN
    RAISE EXCEPTION 'best-wins discount: expected 7.5, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 57.5 THEN
    RAISE EXCEPTION 'best-wins total: expected 57.5, got %', v_res->>'total_amount';
  END IF;
  SELECT applied_offer_id INTO v_id FROM public.orders WHERE id = v_oid;
  IF v_id <> o_b15 THEN
    RAISE EXCEPTION 'best-wins applied_offer_id: expected %, got %', o_b15, v_id;
  END IF;

  -- 5a. Product scope: offer on B only; order with A only -> no discount.
  SELECT public.create_order(m_scope,
    jsonb_build_array(jsonb_build_object('product_id', p_a, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-scope-a', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'scope-A order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'scope-A discount: expected 0, got %', v_res->>'discount';
  END IF;

  -- 5b. Same offer; order with A + B -> 10 pct of B's 30 only (3.0).
  SELECT public.create_order(m_scope,
    jsonb_build_array(
      jsonb_build_object('product_id', p_a, 'quantity', 1),
      jsonb_build_object('product_id', p_b, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-scope-ab', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'scope-AB order failed: %', v_res;
  END IF;
  v_oid := (v_res->>'order_id')::uuid;
  IF (v_res->>'subtotal')::numeric <> 80 THEN
    RAISE EXCEPTION 'scope-AB subtotal: expected 80, got %', v_res->>'subtotal';
  END IF;
  IF (v_res->>'discount')::numeric <> 3 THEN
    RAISE EXCEPTION 'scope-AB discount: expected 3, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 92 THEN
    RAISE EXCEPTION 'scope-AB total: expected 92, got %', v_res->>'total_amount';
  END IF;
  SELECT applied_offer_id INTO v_id FROM public.orders WHERE id = v_oid;
  IF v_id <> o_scope THEN
    RAISE EXCEPTION 'scope-AB applied_offer_id: expected %, got %', o_scope, v_id;
  END IF;

  -- 6. Coupon wins: 20 pct coupon + live 10 pct offer -> coupon only (10.0),
  --    no stacking, no offer recorded.
  SELECT public.create_order(m_cpn,
    jsonb_build_array(jsonb_build_object('product_id', p_cpn, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', 'T751-CPN', NULL, 't751-cpn', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'coupon order failed: %', v_res;
  END IF;
  v_oid := (v_res->>'order_id')::uuid;
  IF (v_res->>'discount')::numeric <> 10 THEN
    RAISE EXCEPTION 'coupon discount: expected 10, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 55 THEN
    RAISE EXCEPTION 'coupon total: expected 55, got %', v_res->>'total_amount';
  END IF;
  SELECT applied_offer_id INTO v_id FROM public.orders WHERE id = v_oid;
  IF v_id IS NOT NULL THEN
    RAISE EXCEPTION 'coupon applied_offer_id: expected NULL, got %', v_id;
  END IF;
  IF (v_res->>'offer_id') IS NOT NULL THEN
    RAISE EXCEPTION 'coupon return offer_id: expected NULL, got %', v_res->>'offer_id';
  END IF;

  -- 7. Time window: expired + not-yet-started offers do not apply.
  SELECT public.create_order(m_win,
    jsonb_build_array(jsonb_build_object('product_id', p_win, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-win', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'window order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'window discount: expected 0, got %', v_res->>'discount';
  END IF;

  -- 8a. minimum_order 100; subtotal 50 -> no discount.
  SELECT public.create_order(m_min,
    jsonb_build_array(jsonb_build_object('product_id', p_min, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-min-1', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'min-1 order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'min-1 discount: expected 0, got %', v_res->>'discount';
  END IF;

  -- 8b. Same offer; 3 x 50 = 150 -> 10 pct = 15, total 150.
  SELECT public.create_order(m_min,
    jsonb_build_array(jsonb_build_object('product_id', p_min, 'quantity', 3)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-min-3', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'min-3 order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 15 THEN
    RAISE EXCEPTION 'min-3 discount: expected 15, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 150 THEN
    RAISE EXCEPTION 'min-3 total: expected 150, got %', v_res->>'total_amount';
  END IF;

  -- 9. maximum_discount caps the amount: 50 pct of 50 = 25, capped to 5.
  SELECT public.create_order(m_cap,
    jsonb_build_array(jsonb_build_object('product_id', p_cap, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-cap', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'cap order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 5 THEN
    RAISE EXCEPTION 'cap discount: expected 5, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 60 THEN
    RAISE EXCEPTION 'cap total: expected 60, got %', v_res->>'total_amount';
  END IF;

  -- 10. Non-automatic offer does not apply.
  SELECT public.create_order(m_man,
    jsonb_build_array(jsonb_build_object('product_id', p_man, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-man', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'manual order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'manual discount: expected 0, got %', v_res->>'discount';
  END IF;

  -- 11. Fixed-amount offer: 7 off, total 58.
  SELECT public.create_order(m_fix,
    jsonb_build_array(jsonb_build_object('product_id', p_fix, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-fix', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'fixed order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 7 THEN
    RAISE EXCEPTION 'fixed discount: expected 7, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 58 THEN
    RAISE EXCEPTION 'fixed total: expected 58, got %', v_res->>'total_amount';
  END IF;

  -- 12. Inactive offer does not apply.
  SELECT public.create_order(m_off,
    jsonb_build_array(jsonb_build_object('product_id', p_off, 'quantity', 1)),
    'Test St 1', 30.05, 31.25, 'cash', NULL, NULL, 't751-off', NULL)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'inactive order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 0 THEN
    RAISE EXCEPTION 'inactive discount: expected 0, got %', v_res->>'discount';
  END IF;

  -- 13. The idempotent wrapper path applies the offer too.
  SELECT public.create_order_idempotent('t751-wrap-1', m_wrap, 'T751-WRAP',
    jsonb_build_array(jsonb_build_object('product_id', p_wrap, 'quantity', 1)),
    0, 0, 0, 0, 'Test St 1', 'cash', 'pending', NULL, NULL, 30.05, 31.25)
    INTO v_res;
  IF NOT (v_res->>'ok')::boolean THEN
    RAISE EXCEPTION 'wrapper order failed: %', v_res;
  END IF;
  IF (v_res->>'discount')::numeric <> 5 THEN
    RAISE EXCEPTION 'wrapper discount: expected 5, got %', v_res->>'discount';
  END IF;
  IF (v_res->>'total_amount')::numeric <> 60 THEN
    RAISE EXCEPTION 'wrapper total: expected 60, got %', v_res->>'total_amount';
  END IF;
END $$;
ROLLBACK;
