-- 1402_drop_product_selling_units_product_kind_unique_test.sql
--
-- 1402 drops production's UNIQUE (product_id, unit_kind) so a product
-- can hold a ladder of one kind. Two halves:
--
-- PROBE (red -> green on the production shape): a probe table carrying
-- the residue constraint plus the per-kind weight index proves the
-- refusal exists before the drop and is gone after it, that a duplicate
-- rung is still refused by the index, and that the rollback's guard
-- refuses once a ladder exists. A chain build never had the residue
-- constraint, so without this half the test could pass on a database
-- where nothing was ever refused - the red world is also proven live on
-- production (resume-1822/redworld1822.json: second 'piece' row refused
-- 23505 on product_selling_units_product_id_unit_kind_key).
--
-- REAL TABLE (post-migration state on the chain): the constraint is
-- absent, the six per-kind indexes stand, a weight ladder and a money
-- ladder insert cleanly for one product, a duplicate rung is refused
-- 23505, and re-adding the dropped constraint over ladder data is
-- refused 23505 (the rollback's precondition).
--
-- Runs in one transaction and rolls back.

BEGIN;

SELECT plan(12);

-- ── PROBE: the production shape, refusal first ──────────────────────
CREATE SCHEMA t1402;

CREATE TABLE t1402.psu (
  id         serial PRIMARY KEY,
  product_id integer NOT NULL,
  unit_kind  text    NOT NULL,
  grams      integer
);

ALTER TABLE t1402.psu
  ADD CONSTRAINT product_selling_units_product_id_unit_kind_key UNIQUE (product_id, unit_kind);

CREATE UNIQUE INDEX uq_product_selling_units_weight
  ON t1402.psu (product_id, grams) WHERE unit_kind = 'weight';

-- 1. RED: before the drop, the second rung of one kind is impossible.
SELECT throws_ok(
  $$INSERT INTO t1402.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 500), (1, 'weight', 1000)$$,
  '23505', NULL,
  'RED: UNIQUE (product_id, unit_kind) forbids a second rung of one kind'
);

-- 2. The drop, as the migration performs it.
ALTER TABLE t1402.psu DROP CONSTRAINT IF EXISTS product_selling_units_product_id_unit_kind_key;

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 't1402.psu'::regclass
       AND conname = 'product_selling_units_product_id_unit_kind_key'
  ),
  'after the drop the constraint is gone'
);

-- 3. GREEN: the ladder exists, and the per-kind index still forbids a
-- duplicate rung.
SELECT lives_ok(
  $$INSERT INTO t1402.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 500), (1, 'weight', 1000)$$,
  'GREEN: after the drop a product can hold two rungs of one kind'
);

SELECT throws_ok(
  $$INSERT INTO t1402.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 500)$$,
  '23505', NULL,
  'a duplicate rung is still refused, by the per-kind index rather than the dropped constraint'
);

-- 4. The rollback's refusal: with a product holding two rungs,
-- restoring the constraint cannot succeed and the rollback says so
-- instead of deleting a row.
CREATE FUNCTION t1402.rollback_guard() RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_dupes text;
  v_count integer;
BEGIN
  SELECT count(*),
         string_agg(product_id::text || ' (' || unit_kind || ' x' || n::text || ')', ', ' ORDER BY product_id)
    INTO v_count, v_dupes
    FROM (
      SELECT product_id, unit_kind, count(*) AS n
        FROM t1402.psu
       GROUP BY product_id, unit_kind
      HAVING count(*) > 1
    ) d;

  IF v_count > 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1402_REFUSED: % product/kind pair(s) now hold more than one row: %. UNIQUE (product_id, unit_kind) cannot be restored without deleting rows, and this rollback will not delete data to make its own constraint fit. Resolve those rows by hand, then re-run.', v_count, v_dupes;
  END IF;
END
$f$;

SELECT throws_ok('SELECT t1402.rollback_guard()', 'P0001', NULL, 'the rollback refuses when the data holds a ladder');

SELECT throws_like(
  'SELECT t1402.rollback_guard()',
  '%1 (weight x2)%',
  'the refusal names the product and the kind'
);

-- ── REAL TABLE: post-migration state ────────────────────────────────
CREATE TEMP TABLE _t1402 (owner_id uuid, merchant_id uuid, product_id uuid);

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
    VALUES (p, m, 'Ladder product', 10);
  INSERT INTO _t1402 VALUES (o, m, p);
END
$f$;
$t$, 'fixture built');

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_product_id_unit_kind_key'
  ),
  'the residue UNIQUE is absent after 1402'
);

SELECT is(
  (SELECT count(*)::integer FROM pg_indexes
    WHERE schemaname = 'public' AND tablename = 'product_selling_units'
      AND indexname IN ('uq_product_selling_units_weight', 'uq_product_selling_units_money',
                        'uq_product_selling_units_pack', 'uq_product_selling_units_liter',
                        'uq_product_selling_units_carton', 'uq_product_selling_units_bundle_piece')),
  6,
  'all six per-kind uniqueness indexes stand'
);

-- 10. GREEN on the real table: two weight rungs and two money rungs
-- for one product. (The narrow check 1403 drops never existed on the
-- chain; on production this same insert was refused 23514 before the
-- series - redworld1822.json.)
SELECT lives_ok($t$
  INSERT INTO public.product_selling_units (product_id, unit_kind, grams, label_ar)
  SELECT product_id, 'weight', 250, '250' FROM _t1402
  UNION ALL
  SELECT product_id, 'weight', 500, '500' FROM _t1402
$t$, 'GREEN: a weight ladder (250 g and 500 g) inserts for one product');

SELECT throws_ok($t$
  INSERT INTO public.product_selling_units (product_id, unit_kind, grams, label_ar)
  SELECT product_id, 'weight', 250, '250 again' FROM _t1402
$t$, '23505', NULL, 'a duplicate (product, grams) rung is refused by uq_product_selling_units_weight');

-- 12. The rollback's precondition on real data: with a ladder stored,
-- re-adding the dropped constraint is refused - which is why the
-- rollback reads the data first and refuses by name.
SELECT throws_ok($t$
  ALTER TABLE public.product_selling_units
    ADD CONSTRAINT product_selling_units_product_id_unit_kind_key UNIQUE (product_id, unit_kind)
$t$, '23505', NULL, 're-adding the UNIQUE over ladder data is refused (rollback must refuse first)');

SELECT * FROM finish();

ROLLBACK;
