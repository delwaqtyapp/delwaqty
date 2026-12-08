-- 1142: a weight line moves grams, a piece line moves pieces, and every quantity names its unit.
--
-- What this file pins, one assertion per promise:
--   1  a 0.5 kg line takes 500 out of stock_grams and leaves stock_quantity alone
--   2  its move records -500, in the same unit as the column it moved
--   3  its stamp is the amount it always was (0.5) and names its unit ('kg')
--   4  a 2.5 kg line takes 2500
--   5  a 3-piece line takes 3 out of stock_quantity and leaves stock_grams alone
--   6  a piece line's stamp names 'piece'
--   7  a count of 2.5 kg writes 2500, not 3
--   8  voiding the half-kilo sale puts 500 back into stock_grams
--   9  and leaves stock_quantity alone
--  10  a returned half-kilo line puts 500 back into stock_grams
--  11  and its return row records the unit it restored in
--
-- EVERY assertion here names a column, not a row count: with 1115's push and 985's void core in
-- place, stock_grams never moves at all while stock_quantity takes the piece round trip, so a
-- count of rows would pass on the code this migration fixes. The negative is that run: install
-- 1142's rollback over this database and assertions 1, 2, 4, 7, 8, 10 and 11 must fail.
--
-- Fixtures are synthetic and everything rolls back.

BEGIN;
SELECT plan(14);

CREATE TEMP TABLE t1142 (k text primary key, v text) ON COMMIT DROP;

DO $f$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_w uuid := gen_random_uuid();   -- sold by weight, grams is its record
  v_p uuid := gen_random_uuid();   -- sold by the piece
  v_s uuid := gen_random_uuid();
  v_t timestamptz := '2026-12-08 09:00:00+00';
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_owner, 'z1142.cashier@example.invalid');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
    VALUES (v_m, 'z1142-shop', v_owner, 'food', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days)
    VALUES (v_m, '1142-K1', 'core_monthly', true, 'active', 3);
  -- 704's columns: base_unit_kind is 'weight' and the record is grams. stock_quantity stays
  -- NULL for a weight product, which is what makes a piece write to it visible.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, stock_grams, base_unit_kind)
    VALUES (v_w, v_m, 'زيت بالكيلو', 100, NULL, 5000, 'weight');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, base_unit_kind)
    VALUES (v_p, v_m, 'علبة', 50, 10, 'piece');
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_s, v_m, v_owner, v_t - interval '1 hour', 0);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  INSERT INTO t1142 VALUES ('m', v_m::text), ('w', v_w::text), ('p', v_p::text), ('s', v_s::text);
END $f$;

-- 1-3: a half-kilo line
DO $a$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1142 WHERE k = 'm');
  v_w uuid := (SELECT v::uuid FROM t1142 WHERE k = 'w');
  v_s uuid := (SELECT v::uuid FROM t1142 WHERE k = 's');
  v_r jsonb;
  v_sale uuid;
BEGIN
  PERFORM set_config('z1142.op', gen_random_uuid()::text, true);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',current_setting('z1142.op')::uuid,'created_offline_at','2026-12-08 09:00:00+00',
    'payload', jsonb_build_object(
      'shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_w,'qty',0.5,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',50))))));
  IF NOT COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1142 sentinel: the half-kilo sale was refused: %', v_r::text;
  END IF;
  -- Identified by its own op id: created_at is now(), which is the transaction's start, so every
  -- sale this file makes carries the same timestamp and ordering by it picks an arbitrary row.
  SELECT id INTO v_sale FROM public.pos_sales
   WHERE merchant_id = v_m AND idempotency_key = current_setting('z1142.op');
  INSERT INTO t1142 VALUES ('sale_half', v_sale::text);

  PERFORM is((SELECT stock_grams FROM public.products WHERE id = v_w), 4500,
    '1142: a 0.5 kg line takes 500 out of stock_grams');
  PERFORM is((SELECT stock_quantity FROM public.products WHERE id = v_w), NULL,
    '1142: and leaves stock_quantity alone (it is NULL for a weight product)');
  PERFORM is((SELECT qty FROM public.pos_stock_moves
               WHERE product_id = v_w AND kind = 'sale' ORDER BY created_at DESC LIMIT 1), -500::numeric,
    '1142: the sale move records -500, the same unit as the column it moved');
  PERFORM is((SELECT items->0->>'stock_applied' FROM public.pos_sales WHERE id = v_sale), '0.5',
    '1142: the line stamp is the amount it always was');
  PERFORM is((SELECT items->0->>'stock_applied_unit' FROM public.pos_sales WHERE id = v_sale), 'kg',
    '1142: and it names its unit');
END $a$;

-- 4: two and a half kilos
DO $b$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1142 WHERE k = 'm');
  v_w uuid := (SELECT v::uuid FROM t1142 WHERE k = 'w');
  v_s uuid := (SELECT v::uuid FROM t1142 WHERE k = 's');
  v_r jsonb;
  v_sale uuid;
BEGIN
  PERFORM set_config('z1142.op', gen_random_uuid()::text, true);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',current_setting('z1142.op')::uuid,'created_offline_at','2026-12-08 09:05:00+00',
    'payload', jsonb_build_object(
      'shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_w,'qty',2.5,'unit_price',100)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',250))))));
  IF NOT COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1142 sentinel: the 2.5 kg sale was refused: %', v_r::text;
  END IF;
  -- Identified by its own op id: created_at is now(), which is the transaction's start, so every
  -- sale this file makes carries the same timestamp and ordering by it picks an arbitrary row.
  SELECT id INTO v_sale FROM public.pos_sales
   WHERE merchant_id = v_m AND idempotency_key = current_setting('z1142.op');
  INSERT INTO t1142 VALUES ('sale_two', v_sale::text);
  PERFORM is((SELECT stock_grams FROM public.products WHERE id = v_w), 2000,
    '1142: a 2.5 kg line takes 2500 out of stock_grams');
END $b$;

-- 5-6: a piece line is untouched by all of this
DO $c$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1142 WHERE k = 'm');
  v_p uuid := (SELECT v::uuid FROM t1142 WHERE k = 'p');
  v_s uuid := (SELECT v::uuid FROM t1142 WHERE k = 's');
  v_r jsonb;
  v_sale uuid;
BEGIN
  PERFORM set_config('z1142.op', gen_random_uuid()::text, true);
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','sale','op_id',current_setting('z1142.op')::uuid,'created_offline_at','2026-12-08 09:10:00+00',
    'payload', jsonb_build_object(
      'shift_id', v_s,
      'items', jsonb_build_array(jsonb_build_object('product_id',v_p,'qty',3,'unit_price',50)),
      'payments', jsonb_build_array(jsonb_build_object('method','cash','amount',150))))));
  IF NOT COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1142 sentinel: the piece sale was refused: %', v_r::text;
  END IF;
  -- Identified by its own op id: created_at is now(), which is the transaction's start, so every
  -- sale this file makes carries the same timestamp and ordering by it picks an arbitrary row.
  SELECT id INTO v_sale FROM public.pos_sales
   WHERE merchant_id = v_m AND idempotency_key = current_setting('z1142.op');

  PERFORM is((SELECT stock_quantity FROM public.products WHERE id = v_p), 7,
    '1142: a 3-piece line still takes 3 out of stock_quantity');
  PERFORM is((SELECT stock_grams FROM public.products WHERE id = v_p), NULL,
    '1142: and leaves stock_grams alone (NULL for a piece product)');
  PERFORM is((SELECT items->0->>'stock_applied_unit' FROM public.pos_sales WHERE id = v_sale), 'piece',
    '1142: a piece line stamps its unit too');
END $c$;

-- 7: a count in kilos
DO $d$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1142 WHERE k = 'm');
  v_w uuid := (SELECT v::uuid FROM t1142 WHERE k = 'w');
  v_r jsonb;
BEGIN
  v_r := public.cashier_sync_push(v_m, jsonb_build_array(jsonb_build_object(
    'type','stock_count','op_id',gen_random_uuid(),'created_offline_at','2026-12-08 09:15:00+00',
    'payload', jsonb_build_object('product_id', v_w, 'counted', 2.5))));
  IF NOT COALESCE((v_r->'results'->0->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1142 sentinel: the count was refused: %', v_r::text;
  END IF;
  PERFORM is((SELECT stock_grams FROM public.products WHERE id = v_w), 2500,
    '1142: a count of 2.5 kg writes 2500, not 3');
END $d$;

-- 8-9: voiding the half-kilo sale puts the grams back, and only into grams
DO $e$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1142 WHERE k = 'm');
  v_w uuid := (SELECT v::uuid FROM t1142 WHERE k = 'w');
  v_sale uuid := (SELECT v::uuid FROM t1142 WHERE k = 'sale_half');
  v_r jsonb;
BEGIN
  v_r := public.pos_void_sale(v_sale, '1142 test');
  IF NOT COALESCE((v_r->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1142 sentinel: the void was refused: %', v_r::text;
  END IF;
  PERFORM is((SELECT stock_grams FROM public.products WHERE id = v_w), 3000,
    '1142: voiding a half-kilo sale puts 500 back into stock_grams');
  PERFORM is((SELECT stock_quantity FROM public.products WHERE id = v_w), NULL,
    '1142: and never puts them into stock_quantity');
END $e$;

-- 10-11: a returned half-kilo line
DO $g$
DECLARE
  v_m uuid := (SELECT v::uuid FROM t1142 WHERE k = 'm');
  v_w uuid := (SELECT v::uuid FROM t1142 WHERE k = 'w');
  v_r jsonb;
  v_sale uuid;
  v_ref text;
BEGIN
  v_sale := (SELECT v::uuid FROM t1142 WHERE k = 'sale_two');
  v_ref := v_sale::text;
  v_r := public.cashier_return_sale(p_merchant_id => v_m, p_sale_ref => v_ref,
    p_lines => jsonb_build_array(jsonb_build_object('line_index', 0, 'qty', 0.5)),
    p_client_op_id => gen_random_uuid());
  IF NOT COALESCE((v_r->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1142 sentinel: the half-kilo return was refused: %', v_r::text;
  END IF;
  PERFORM is((SELECT stock_grams FROM public.products WHERE id = v_w), 3500,
    '1142: a returned half-kilo line puts 500 back into stock_grams');
  PERFORM is((SELECT stock_restored_unit FROM public.pos_return_lines
               WHERE sale_id = v_sale AND line_index = 0 ORDER BY id DESC LIMIT 1), 'gram',
    '1142: and the return row records the unit it restored in');
END $g$;

SELECT * FROM finish();
ROLLBACK;
