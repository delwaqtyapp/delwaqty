-- 1243 item 2, the half the other scope tests do not reach: a batch belongs to ONE product.
--
-- 986 section 2 and 1243_rollback_scope A name another MERCHANT's batch. That is refused by
-- either half of the scope check, so it cannot tell the halves apart: with the product half
-- removed it still passes, because the merchant half is enough. A batch of a DIFFERENT
-- PRODUCT OF THE SAME SHOP passes the merchant half and is stopped only by the product half.
-- Nothing asserted that. 'move' on such a batch moves that product's levels while this
-- product's totals are rewritten.
--
-- Written against the rule (a named batch must be this product's), not against the
-- implementation. Every refusal has its control beside it: the product's own batch, same
-- call, moves.
--
-- Fixtures are named zz1243s. Synthetic only. Rolled back.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();   -- the product the call is about
  v_q     uuid := gen_random_uuid();   -- another product of the SAME shop
  v_pb    bigint;                      -- p's own batch
  v_qb    bigint;                      -- q's batch
  v_res   jsonb;
  v_q_shelf_before numeric;
  v_q_total_before numeric;
  v_p_total_before numeric;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text || '@example.invalid', 'merchant')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz1243s store', 10, 0, 'active', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz1243s rice', 20, true, 10);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_q, v_mer, 'zz1243s sugar', 30, true, 7);

  SELECT id INTO v_pb FROM public.pos_stock_batches WHERE product_id = v_p;
  SELECT id INTO v_qb FROM public.pos_stock_batches WHERE product_id = v_q;
  ASSERT v_pb IS NOT NULL AND v_qb IS NOT NULL AND v_pb <> v_qb,
    '1243s: fixture failed, each product needs its own batch';

  v_q_shelf_before := (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_qb AND place = 'shelf');
  v_q_total_before := (SELECT stock_quantity FROM public.products WHERE id = v_q);
  v_p_total_before := (SELECT stock_quantity FROM public.products WHERE id = v_p);

  -- control: the product's own batch moves, so the refusals below are the scope check and
  -- not a call shape that never worked
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'move', p_qty => 1,
    p_batch_id => v_pb, p_from_place => 'shelf', p_place => 'store');
  ASSERT (v_res->>'ok')::boolean,
    format('1243s: control failed, the product''s own batch could not be moved: %s', v_res);

  -- 1) move, naming another product's batch of the same shop
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'move', p_qty => 1,
    p_batch_id => v_qb, p_from_place => 'shelf', p_place => 'store');
  ASSERT (v_res->>'ok')::boolean IS NOT TRUE AND (v_res->>'code') = 'BATCH_NOT_IN_SCOPE',
    format('1243s: another product''s batch (same shop) was accepted on a move, got %s', v_res);

  -- 2) write-off, same shape
  v_res := public.pos_stock_apply(
    p_merchant_id => v_mer, p_product_id => v_p, p_op => 'write_off', p_qty => 1,
    p_batch_id => v_qb, p_reason => 'zz1243s');
  ASSERT (v_res->>'ok')::boolean IS NOT TRUE AND (v_res->>'code') = 'BATCH_NOT_IN_SCOPE',
    format('1243s: another product''s batch (same shop) was accepted on a write-off, got %s', v_res);

  -- nothing of q moved, and q's total did not change
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_qb AND place = 'shelf') = v_q_shelf_before,
    '1243s: the refused call changed the other product''s shelf';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_q) = v_q_total_before,
    '1243s: the refused call changed the other product''s total';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = v_p_total_before,
    '1243s: a move inside p changed its total, or a refused call did';
END $$;

ROLLBACK;
