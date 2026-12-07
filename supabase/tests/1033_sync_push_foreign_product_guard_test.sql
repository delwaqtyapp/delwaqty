-- Run after 1033. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
--
-- 1033: a pushed op cannot name another merchant's product. Proves:
--   A. stock_count carrying a foreign product id is refused as FOREIGN_PRODUCT and writes no
--      pos_stock_moves row - the row that would have claimed an adjustment on another store's
--      product while the shelf did not move;
--   B. price_change carrying a foreign product id is refused as FOREIGN_PRODUCT and writes no
--      pos_price_history row - the row that would have recorded a price change against another
--      store's product that never happened;
--   C. the sale branch still refuses a foreign product id, as it has since 837:225-243;
--   D. an id that exists nowhere is not FOREIGN: the guard is about ownership, not existence, so
--      the refusal that comes back is the ledger's own foreign key and not FOREIGN_PRODUCT - and
--      no ledger row is written. This case used to expect both writers to succeed, which is not
--      what the system does: pos_stock_moves.product_id and pos_price_history.product_id both
--      reference public.products(id) (340_cashier_core.sql:120-150), so a write naming a
--      nonexistent product is refused by the database. The guard is worth having precisely
--      because that FK exists; the test was wrong about the system, not the other way round;
--   E. this merchant's own product still goes through both writers - the guard refuses foreign
--      ids, not every id.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  own uuid := gen_random_uuid();
  other uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  mer_b uuid := gen_random_uuid();
  p_mine uuid := gen_random_uuid();
  p_theirs uuid := gen_random_uuid();
  p_nowhere uuid := gen_random_uuid();
  r jsonb;
  v_op uuid;
  v_n int;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (own, 'z1033.owner@example.invalid'),
                                           (other, 'z1033.other@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (mer, 'z1033-shop', own, 'food', 'active'),
           (mer_b, 'z1033-other', other, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (mer, '1033-K1', 'core_monthly', true, 'active', 3);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_mine, mer, 'mine', 10, 5, true),
           (p_theirs, mer_b, 'theirs', 20, 5, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', own, 'role', 'authenticated')::text, true);

  -- A. stock_count, foreign product id.
  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'stock_count', 'op_id', v_op,
         'payload', jsonb_build_object('product_id', p_theirs, 'counted', 7))));
  ASSERT (r->'results'->0->>'ok')::boolean IS FALSE, '1033 A: a stock count naming another store''s product must be refused, got ' || r::text;
  ASSERT r->'results'->0->>'reason' = 'FOREIGN_PRODUCT', '1033 A: expected FOREIGN_PRODUCT, got ' || coalesce(r->'results'->0->>'reason', 'null');
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE merchant_id = mer AND client_op_id = v_op;
  ASSERT v_n = 0, '1033 A: the refused count must write no movement row, found ' || v_n;
  SELECT stock_quantity INTO v_n FROM public.products WHERE id = p_theirs;
  ASSERT v_n = 5, '1033 A: another store''s stock must not move, found ' || v_n;

  -- B. price_change, foreign product id.
  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'price_change', 'op_id', v_op,
         'payload', jsonb_build_object('product_id', p_theirs, 'new_price', 1))));
  ASSERT (r->'results'->0->>'ok')::boolean IS FALSE, '1033 B: a price change naming another store''s product must be refused, got ' || r::text;
  ASSERT r->'results'->0->>'reason' = 'FOREIGN_PRODUCT', '1033 B: expected FOREIGN_PRODUCT, got ' || coalesce(r->'results'->0->>'reason', 'null');
  -- pos_price_history is keyed here by product, not by op id: 837's price_change branch writes the
  -- row without a client_op_id, so the assertion cannot lean on one.
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = mer AND product_id = p_theirs;
  ASSERT v_n = 0, '1033 B: the refused price change must write no history row, found ' || v_n;
  SELECT price INTO v_n FROM public.products WHERE id = p_theirs;
  ASSERT v_n = 20, '1033 B: another store''s price must not move, found ' || v_n;

  -- C. sale, foreign product id: the guard 837 already had.
  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'sale', 'op_id', v_op,
         'payload', jsonb_build_object('items', jsonb_build_array(jsonb_build_object(
           'product_id', p_theirs, 'name', 'theirs', 'qty', 1, 'unit_price', 20))))));
  ASSERT (r->'results'->0->>'ok')::boolean IS FALSE, '1033 C: a sale naming another store''s product must be refused, got ' || r::text;
  ASSERT r->'results'->0->>'reason' = 'FOREIGN_PRODUCT', '1033 C: expected FOREIGN_PRODUCT, got ' || coalesce(r->'results'->0->>'reason', 'null');

  -- D. an id that exists nowhere is not FOREIGN: the guard is about ownership, not existence, so
  -- what refuses it is the ledger's own foreign key, and the per-op answer says so instead of
  -- claiming a foreign product. No ledger row is written either way.
  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'stock_count', 'op_id', v_op,
         'payload', jsonb_build_object('product_id', p_nowhere, 'counted', 3))));
  ASSERT (r->'results'->0->>'ok')::boolean IS FALSE,
    '1033 D: an unknown product id cannot be counted - the ledger foreign key refuses it, got ' || r::text;
  ASSERT coalesce(r->'results'->0->>'reason', '') LIKE '%foreign key%',
    '1033 D: the refusal must be the ledger foreign key, got ' || coalesce(r->'results'->0->>'reason', 'null');
  ASSERT coalesce(r->'results'->0->>'reason', '') <> 'FOREIGN_PRODUCT',
    '1033 D: an id that exists nowhere must not be reported as another merchant''s product';
  SELECT count(*) INTO v_n FROM public.pos_stock_moves WHERE merchant_id = mer AND client_op_id = v_op;
  ASSERT v_n = 0, '1033 D: the refused count must write no movement row, found ' || v_n;

  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'price_change', 'op_id', v_op,
         'payload', jsonb_build_object('product_id', p_nowhere, 'new_price', 4))));
  ASSERT (r->'results'->0->>'ok')::boolean IS FALSE,
    '1033 D: an unknown product id cannot take a price change - the ledger foreign key refuses it, got ' || r::text;
  ASSERT coalesce(r->'results'->0->>'reason', '') LIKE '%foreign key%',
    '1033 D: the refusal must be the ledger foreign key, got ' || coalesce(r->'results'->0->>'reason', 'null');
  ASSERT coalesce(r->'results'->0->>'reason', '') <> 'FOREIGN_PRODUCT',
    '1033 D: an id that exists nowhere must not be reported as another merchant''s product';
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = mer AND product_id = p_nowhere;
  ASSERT v_n = 0, '1033 D: the refused price change must write no history row, found ' || v_n;

  -- E. this merchant's own product still goes through both writers.
  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'stock_count', 'op_id', v_op,
         'payload', jsonb_build_object('product_id', p_mine, 'counted', 9))));
  ASSERT (r->'results'->0->>'ok')::boolean IS TRUE, '1033 E: a count on this merchant''s own product must be accepted, got ' || r::text;
  SELECT stock_quantity INTO v_n FROM public.products WHERE id = p_mine;
  ASSERT v_n = 9, '1033 E: the count must move this merchant''s shelf, found ' || v_n;

  v_op := gen_random_uuid();
  r := public.cashier_sync_push(mer, jsonb_build_array(jsonb_build_object(
         'type', 'price_change', 'op_id', v_op,
         'payload', jsonb_build_object('product_id', p_mine, 'new_price', 12))));
  ASSERT (r->'results'->0->>'ok')::boolean IS TRUE, '1033 E: a price change on this merchant''s own product must be accepted, got ' || r::text;
  SELECT price INTO v_n FROM public.products WHERE id = p_mine;
  ASSERT v_n = 12, '1033 E: the price change must move this merchant''s price, found ' || v_n;
  SELECT count(*) INTO v_n FROM public.pos_price_history WHERE merchant_id = mer AND product_id = p_mine;
  ASSERT v_n = 1, '1033 E: the accepted price change must write its history row, found ' || v_n;

  RAISE NOTICE '1033 test: A-E ok';
END
$$;
ROLLBACK;
