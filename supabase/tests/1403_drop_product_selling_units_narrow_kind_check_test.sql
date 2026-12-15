-- 1403_drop_product_selling_units_narrow_kind_check_test.sql
--
-- 1403 drops the narrow (piece, kg) check whose intersection with the
-- seven-kind check left 'piece' as the only storable kind. Two halves:
--
-- PROBE (red -> green on the production shape): a probe table carrying
-- both checks plus kind_value_chk and the weight ladder proves weight
-- and money inserts are refused 23514 on the narrow check before the
-- drop, accepted after it, and that 'kg' and an off-ladder weight stay
-- refused. A chain build never had the narrow check, so without this
-- half the test could pass where nothing was ever refused - the red
-- world is also proven live on production
-- (resume-1822/redworld1822.json: weight 250/500 and money 10 refused
-- 23514 on product_selling_units_unit_kind_check; 'kg' refused 23514
-- on product_selling_units_kind_value_chk).
--
-- REAL TABLE (post-migration state on the chain): the narrow check is
-- absent, unit_kind_chk and kind_value_chk stand validated, the backup
-- table exists, every 704 kind inserts (weight ladder, money, pack,
-- carton of 30, liter, bundle, piece), 'kg' and off-ladder values stay
-- refused, and a duplicate weight rung is refused by the per-kind
-- index 1402 leaves standing.
--
-- Runs in one transaction and rolls back.

BEGIN;

SELECT plan(13);

-- ── PROBE: the production shape, refusal first ──────────────────────
CREATE SCHEMA t1403;

CREATE TABLE t1403.psu (
  id          serial PRIMARY KEY,
  product_id  integer NOT NULL,
  unit_kind   text    NOT NULL,
  grams       integer,
  amount_egp  numeric,
  item_count  integer,
  liters      numeric,
  CONSTRAINT product_selling_units_unit_kind_check
    CHECK (unit_kind IN ('piece', 'kg')),
  CONSTRAINT product_selling_units_unit_kind_chk
    CHECK (unit_kind IN ('weight','money','bundle','piece','pack','carton','liter')),
  CONSTRAINT product_selling_units_kind_value_chk CHECK (
    (unit_kind = 'weight' AND grams IS NOT NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR (unit_kind = 'money' AND amount_egp IS NOT NULL AND grams IS NULL AND item_count IS NULL AND liters IS NULL)
    OR (unit_kind = 'bundle' AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR (unit_kind = 'piece' AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL AND liters IS NULL)
    OR (unit_kind = 'pack' AND item_count IS NOT NULL AND grams IS NULL AND amount_egp IS NULL AND liters IS NULL)
    OR (unit_kind = 'carton' AND item_count IS NOT NULL AND item_count = 30 AND grams IS NULL AND amount_egp IS NULL AND liters IS NULL)
    OR (unit_kind = 'liter' AND liters IS NOT NULL AND grams IS NULL AND amount_egp IS NULL AND item_count IS NULL)
  ),
  CONSTRAINT product_selling_units_weight_ladder_chk
    CHECK (unit_kind <> 'weight' OR grams IN (50, 100, 125, 250, 500, 750, 1000, 1250, 1500, 2000, 3000, 5000))
);

-- 1-2. RED: weight and money are refused by the narrow check, by name.
SELECT throws_ok(
  $$INSERT INTO t1403.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 250)$$,
  '23514', 'new row for relation "psu" violates check constraint "product_selling_units_unit_kind_check"',
  'RED: a weight rung is refused by the narrow (piece, kg) check'
);

SELECT throws_ok(
  $$INSERT INTO t1403.psu (product_id, unit_kind, amount_egp) VALUES (1, 'money', 10)$$,
  '23514', 'new row for relation "psu" violates check constraint "product_selling_units_unit_kind_check"',
  'RED: a money rung is refused by the narrow (piece, kg) check'
);

-- 3. The drop, as the migration performs it (after its backup).
ALTER TABLE t1403.psu DROP CONSTRAINT product_selling_units_unit_kind_check;

-- 4-5. GREEN: weight and money now insert.
SELECT lives_ok(
  $$INSERT INTO t1403.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 250), (1, 'weight', 500)$$,
  'GREEN: a weight ladder inserts after the drop'
);

SELECT lives_ok(
  $$INSERT INTO t1403.psu (product_id, unit_kind, amount_egp) VALUES (1, 'money', 10)$$,
  'GREEN: a money rung inserts after the drop'
);

-- 6-7. What stays refused: 'kg' (no kind_value branch) and an
-- off-ladder weight.
SELECT throws_ok(
  $$INSERT INTO t1403.psu (product_id, unit_kind) VALUES (1, 'kg')$$,
  '23514', NULL,
  'kg stays refused after the drop (kind vocabulary)'
);

SELECT throws_ok(
  $$INSERT INTO t1403.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 300)$$,
  '23514', 'new row for relation "psu" violates check constraint "product_selling_units_weight_ladder_chk"',
  'an off-ladder weight (300 g) stays refused by the weight ladder'
);

-- ── REAL TABLE: post-migration state ────────────────────────────────
CREATE TEMP TABLE _t1403 (owner_id uuid, merchant_id uuid, product_id uuid);

SELECT lives_ok($t$
DO $f$
DECLARE
  o uuid := gen_random_uuid(); m uuid := gen_random_uuid(); p uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id, email) VALUES (o, o::text || '@example.invalid');
  INSERT INTO public.users(id, email, full_name, role)
    VALUES (o, o::text || '@example.invalid', 'Fixture User', 'customer')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m, o, 'Fixture Units Shop', 15, 20, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price)
    VALUES (p, m, 'All-kinds product', 10);
  INSERT INTO _t1403 VALUES (o, m, p);
END
$f$;
$t$, 'fixture built');

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_check'
  ),
  'the narrow (piece, kg) check is absent after 1403'
);

SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_chk' AND contype = 'c' AND convalidated
  ) AND EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_kind_value_chk' AND contype = 'c' AND convalidated
  ),
  'unit_kind_chk and kind_value_chk stand validated'
);

SELECT ok(
  to_regclass('public._1403_constraint_before') IS NOT NULL,
  'the pre-drop definition backup table exists'
);

-- 12. GREEN on the real table: every 704 kind for one product.
SELECT lives_ok($t$
  INSERT INTO public.product_selling_units (product_id, unit_kind, grams, amount_egp, item_count, liters, label_ar)
  SELECT product_id, 'weight', 250, NULL::numeric, NULL::integer, NULL::numeric, '250' FROM _t1403
  UNION ALL SELECT product_id, 'weight', 500, NULL, NULL, NULL, '500' FROM _t1403
  UNION ALL SELECT product_id, 'money', NULL, 10::numeric, NULL, NULL, '10' FROM _t1403
  UNION ALL SELECT product_id, 'pack', NULL, NULL, 6, NULL, 'pack6' FROM _t1403
  UNION ALL SELECT product_id, 'carton', NULL, NULL, 30, NULL, 'carton30' FROM _t1403
  UNION ALL SELECT product_id, 'liter', NULL, NULL, NULL, 1.5::numeric, 'liter' FROM _t1403
  UNION ALL SELECT product_id, 'bundle', NULL, NULL, NULL, NULL, 'bundle' FROM _t1403
  UNION ALL SELECT product_id, 'piece', NULL, NULL, NULL, NULL, 'piece' FROM _t1403
$t$, 'GREEN: weight ladder, money, pack, carton, liter, bundle and piece all insert');

-- 13. 'kg' stays refused on the real table.
SELECT throws_ok($t$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar)
  SELECT product_id, 'kg', 'kg' FROM _t1403
$t$, '23514', NULL, 'kg stays refused on the real table');

-- 14. A duplicate weight rung is refused by the per-kind index.
SELECT throws_ok($t$
  INSERT INTO public.product_selling_units (product_id, unit_kind, grams, label_ar)
  SELECT product_id, 'weight', 250, '250 again' FROM _t1403
$t$, '23505', NULL, 'a duplicate (product, grams) rung is refused by uq_product_selling_units_weight');

SELECT * FROM finish();

ROLLBACK;
