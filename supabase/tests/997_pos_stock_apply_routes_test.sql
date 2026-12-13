-- The client door reaches the internal entry point, and the effect proves it.
--
-- Numbered 997, not 986: test files carry their own numbers (990-996 are the writer suites
-- this wave added), so a suite is not filed under the migration it happens to exercise.
--
-- Why this file exists: pos_stock_apply is three checks and a call. If the call is ever
-- replaced by an inline copy, or loses an argument, the function still exists and still
-- compiles - so a test that only checks the function is callable proves nothing. What is
-- asserted here is the effect only the internal path produces: a batch carrying the dates,
-- cost and number it was given, a movement naming that batch and its place, totals recomputed
-- from the levels, and the offline op key answering ALREADY_APPLIED on a replay.
--
-- Two proofs, deliberately separate:
--   0. structural: the door's body contains the call to _pos_stock_apply_internal
--   1. behavioural: a receive, a move, a sale and a replay, each asserted on the stock rows
--
-- Rolled back. Fixtures are named zz986a so nothing collides.
BEGIN;

-- 556 revoked table-level SELECT on products from authenticated and left only
-- the id column. The assertions below read stock_quantity as the caller to
-- check state after a write, which is plumbing rather than the subject under
-- test, so the transaction takes back the read it needs; the rollback at the
-- end of the file puts it back.
GRANT SELECT ON public.products TO authenticated;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_mer   uuid := gen_random_uuid();
  v_p     uuid := gen_random_uuid();
  v_res   jsonb;
  v_batch bigint;
  -- The two dates below are the caller's own, so their values are irrelevant to what this
  -- file tests: the batch has to carry back what it was handed. They are derived from the
  -- clock so the fixture cannot age: the sale at the end takes from this batch, so a fixed
  -- expiry would have turned that assertion red on its own date with no change anywhere.
  v_prod  date := current_date - 30;
  v_exp   date := current_date + 210;
  v_op    uuid := gen_random_uuid();
  v_p2    uuid := gen_random_uuid();
  v_op2   uuid := gen_random_uuid();
  v_sale  uuid;
  v_sale2 uuid;
  v_before int;
  v_rows  int;
  v_rows2 int;
  v_max_id  bigint;
  v_max_id2 bigint;
BEGIN
  -- ── 0. the switch itself ─────────────────────────────────────────────────
  ASSERT (SELECT prosrc FROM pg_proc
           WHERE oid = to_regprocedure('public.pos_stock_apply(uuid,uuid,text,numeric,text,bigint,text,text,text,date,date,numeric,text,bigint,uuid)'))
         LIKE '%_pos_stock_apply_internal%',
    '997: pos_stock_apply no longer calls _pos_stock_apply_internal';

  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id,email,role) VALUES (v_owner, v_owner::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (v_mer, v_owner, 'zz986a store', 10, 0, 'active', true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p, v_mer, 'zz986a rice', 20, true, 10);
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 0,
    'zz986a: the opening ten must be on the shelf before anything is applied';

  -- ── 1a. receive: a batch with its own dates, cost and number ─────────────
  v_res := public.pos_stock_apply(
             p_merchant_id => v_mer, p_product_id => v_p, p_op => 'receive', p_qty => 5,
             p_place => 'store', p_production_date => v_prod,
             p_expiry_date => v_exp, p_unit_cost => 12, p_batch_no => 'zz986-L1');
  ASSERT (v_res->>'ok')::boolean, format('997: the receive was refused: %s', v_res::text);
  v_batch := (v_res->>'batch_id')::bigint;
  ASSERT v_batch IS NOT NULL, '997: the receive returned no batch id';

  ASSERT (SELECT batch_no FROM public.pos_stock_batches WHERE id = v_batch) = 'zz986-L1'
     AND (SELECT expiry_date FROM public.pos_stock_batches WHERE id = v_batch) = v_exp
     AND (SELECT production_date FROM public.pos_stock_batches WHERE id = v_batch) = v_prod
     AND (SELECT unit_cost FROM public.pos_stock_batches WHERE id = v_batch) = 12,
    '997: the batch must carry the dates, cost and number the caller gave - only the internal path writes them';
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_batch AND place = 'store') = 5,
    '997: the receive must land on the store level of its own batch';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'receive' AND qty = 5
             AND batch_id = v_batch AND place = 'store') = 1,
    '997: the receive must write one movement naming its batch and place';
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 10
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 5
     AND (SELECT stock_quantity FROM public.products WHERE id = v_p) = 15,
    '997: totals must be recomputed from the levels after a receive';

  -- ── 1b. move: store to shelf, total unchanged ────────────────────────────
  v_res := public.pos_stock_apply(
             p_merchant_id => v_mer, p_product_id => v_p, p_op => 'move', p_qty => 2,
             p_place => 'shelf', p_batch_id => v_batch, p_from_place => 'store');
  ASSERT (v_res->>'ok')::boolean, format('997: the move was refused: %s', v_res->text);
  ASSERT (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_batch AND place = 'store') = 3
     AND (SELECT qty FROM public.pos_stock_levels WHERE batch_id = v_batch AND place = 'shelf') = 2,
    '997: a move must take from one place and give to the other';
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 12
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 3
     AND (SELECT stock_quantity FROM public.products WHERE id = v_p) = 15,
    '997: a move must not change the total';

  -- ── 1c. sale: off the shelf, and the op key is claimed ───────────────────
  v_res := public.pos_stock_apply(
             p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 3,
             p_client_op_id => v_op);
  ASSERT (v_res->>'ok')::boolean, format('997: the sale was refused: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 12,
    format('997: the sale must take three, stock is %s',
           (SELECT stock_quantity FROM public.products WHERE id = v_p));
  -- One movement per batch taken, not one per sale: the ledger names the batch each unit
  -- came out of, so a sale that spans two batches writes two rows. Asserting a single -3
  -- row was the old model, and it is what made this test fail on a correct sale.
  ASSERT (SELECT COALESCE(sum(qty), 0) FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale') = -3,
    '997: the sale movements must total three taken, no more and no less';
  ASSERT (SELECT qty FROM public.pos_stock_moves
           WHERE product_id = v_p AND kind = 'sale' AND batch_id = v_batch) = -2,
    '997: the sale must take the dated shelf batch first and name it in its movement';

  -- ── 1d. replay: the same client op moves nothing ─────────────────────────
  -- The movement count is taken before the replay and compared after, not asserted at
  -- one row. 1c sells three units across two batches - the dated shelf batch first,
  -- then the opening one - so a correct sale writes two rows summing -3, and this
  -- assertion used to demand one. That is the same single-row model 1c's own comment
  -- calls the old one; it made a correct replay look like a second movement, while the
  -- two assertions above it, ALREADY_APPLIED and the unchanged total, were the ones
  -- actually proving nothing moved.
  SELECT count(*) INTO v_rows FROM public.pos_stock_moves
   WHERE product_id = v_p AND kind = 'sale';
  SELECT COALESCE(max(id), 0) INTO v_max_id FROM public.pos_stock_moves WHERE product_id = v_p;
  v_res := public.pos_stock_apply(
             p_merchant_id => v_mer, p_product_id => v_p, p_op => 'sale', p_qty => 3,
             p_client_op_id => v_op);
  ASSERT (v_res->>'code') = 'ALREADY_APPLIED',
    format('997: a replayed op must answer ALREADY_APPLIED, got %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p) = 12,
    '997: a replayed op moved stock again';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = v_rows,
    '997: a replayed op wrote a second movement';
  -- A count can stay the same while a row is written and another deleted, so the id
  -- ceiling is the assertion that cannot be fooled that way: nothing may exist above
  -- the highest id the replay started from.
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE id > v_max_id) = 0,
    '997: a replayed op wrote a movement row above the id ceiling taken before it';
  ASSERT (SELECT COALESCE(sum(qty), 0) FROM public.pos_stock_moves WHERE product_id = v_p AND kind = 'sale') = -3,
    '997: a replayed op moved stock again, summed over the batches';

  -- The invariant the whole ledger rests on. The three numbers are one state, and the old
  -- ones were not: 12 and 3 are the shelf and store after 1b, and 12 is the total after 1c's
  -- sale of three, so the combination demanded 12 + 3 = 12 and could only pass while shelf_qty
  -- did not follow the levels - the inconsistency 1131 and 1135 removed. The sale takes three
  -- off the shelf, so the state it leaves is 9 and 3 and 12.
  ASSERT (SELECT shelf_qty FROM public.products WHERE id = v_p) = 9
     AND (SELECT store_qty FROM public.products WHERE id = v_p) = 3
     AND (SELECT stock_quantity FROM public.products WHERE id = v_p) = 12,
    '997: shelf + store must equal the total after every op';

  -- ── 2. the sale door takes the same op key, and replays once ─────────────
  -- Two doors take a client op id: pos_stock_apply (the stock move) and
  -- pos_create_sale (the sale row). Proving the replay on one door says nothing
  -- about the other, so the same key is handed to both here, in the order a
  -- till sends them, and both are replayed.
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (v_p2, v_mer, 'zz986a tea', 15, true, 10);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 10,
    'zz986a: the second product must open at ten';

  -- pos_create_sale refuses a shop with no cashier license (691), so the
  -- fixture grants one the way 691 does: as postgres, then back to the merchant.
  PERFORM set_config('role','none',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    SELECT v_mer, 'zz986a-' || left(v_mer::text, 8), 'trial', 'active', now() + interval '30 days'
    WHERE NOT EXISTS (SELECT 1 FROM public.cashier_licenses WHERE merchant_id = v_mer);
  PERFORM set_config('role','authenticated',true);

  -- 2a. the stock door, with the key the till will reuse for the sale
  v_res := public.pos_stock_apply(
             p_merchant_id => v_mer, p_product_id => v_p2, p_op => 'sale', p_qty => 1,
             p_client_op_id => v_op2);
  ASSERT (v_res->>'ok')::boolean, format('997: the sale op was refused: %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = 9,
    '997: the sale op must take one from the second product';

  -- 2b. the sale door, same key - it claims the key in its own store
  v_res := public.pos_create_sale(
             p_merchant_id => v_mer,
             p_items => jsonb_build_array(jsonb_build_object('product_id', v_p2, 'qty', 1)),
             p_payment_method => 'cash', p_cash_tendered => 1000,
             p_idempotency_key => v_op2::text);
  ASSERT (v_res->>'ok')::boolean, format('997: the sale was refused: %s', v_res::text);
  v_sale := (v_res->>'sale_id')::uuid;
  ASSERT v_sale IS NOT NULL, '997: the sale returned no id';
  ASSERT (SELECT count(*) FROM public.pos_sales
           WHERE merchant_id = v_mer AND idempotency_key = v_op2::text) = 1,
    '997: the sale door must record exactly one sale for the op key';
  v_before := (SELECT stock_quantity FROM public.products WHERE id = v_p2);

  -- 2c. replay the sale door: same sale, no second row, no stock moved
  v_res := public.pos_create_sale(
             p_merchant_id => v_mer,
             p_items => jsonb_build_array(jsonb_build_object('product_id', v_p2, 'qty', 1)),
             p_payment_method => 'cash', p_cash_tendered => 1000,
             p_idempotency_key => v_op2::text);
  v_sale2 := (v_res->>'sale_id')::uuid;
  ASSERT (v_res->>'idempotent')::boolean IS TRUE,
    format('997: a replayed sale must answer idempotent, got %s', v_res::text);
  ASSERT v_sale2 = v_sale, '997: a replayed sale must return the original sale id';
  ASSERT (SELECT count(*) FROM public.pos_sales
           WHERE merchant_id = v_mer AND idempotency_key = v_op2::text) = 1,
    '997: a replayed sale wrote a second sale row';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = v_before,
    '997: a replayed sale moved stock again';

  -- 2d. replay the stock door with the same key: nothing moves.
  -- Counted before and after for the same reason as 1d: two sales have legitimately
  -- touched this product by now, 2a through the stock door and 2b through the till, so
  -- the absolute count is two and an assertion of one could never hold.
  SELECT count(*) INTO v_rows2 FROM public.pos_stock_moves
   WHERE product_id = v_p2 AND kind = 'sale';
  SELECT COALESCE(max(id), 0) INTO v_max_id2 FROM public.pos_stock_moves WHERE product_id = v_p2;
  v_res := public.pos_stock_apply(
             p_merchant_id => v_mer, p_product_id => v_p2, p_op => 'sale', p_qty => 1,
             p_client_op_id => v_op2);
  ASSERT (v_res->>'code') = 'ALREADY_APPLIED',
    format('997: a replayed sale op must answer ALREADY_APPLIED, got %s', v_res::text);
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_p2) = v_before,
    '997: a replayed sale op moved stock again';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves
           WHERE product_id = v_p2 AND kind = 'sale') = v_rows2,
    '997: a replayed sale op wrote a second movement';
  ASSERT (SELECT count(*) FROM public.pos_stock_moves WHERE id > v_max_id2) = 0,
    '997: a replayed sale op wrote a movement row above the id ceiling taken before it';
END $$;

ROLLBACK;
