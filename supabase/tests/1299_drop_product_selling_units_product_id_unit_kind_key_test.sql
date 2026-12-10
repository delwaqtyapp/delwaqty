-- 1299: the constraint must forbid the ladder before the drop and allow it after, the rollback must
-- refuse when the data no longer fits the constraint, and the post-check must refuse when the
-- per-kind indexes are missing.
--
-- PROVED ON A SUBSTITUTED CHAIN, stated rather than implied: the migration and its rollback act on
-- public.product_selling_units, and a chain build has no rows to put a ladder in, so this test builds
-- a probe table carrying the same constraint and a per-kind index, and proves the four behaviours
-- there. The migration's own guards are exercised by running it against a production-shaped copy,
-- recorded in the ledger entry for 1299.
--
-- Runs in one transaction and rolls back.

BEGIN;

SELECT plan(8);

CREATE SCHEMA t1299;

CREATE TABLE t1299.psu (
  id         serial PRIMARY KEY,
  product_id integer NOT NULL,
  unit_kind  text    NOT NULL,
  grams      integer
);

ALTER TABLE t1299.psu
  ADD CONSTRAINT product_selling_units_product_id_unit_kind_key UNIQUE (product_id, unit_kind);

CREATE UNIQUE INDEX uq_product_selling_units_weight
  ON t1299.psu (product_id, grams) WHERE unit_kind = 'weight';

-- 1. Before the drop, the second rung of one kind is impossible. This is what 1299 removes.
SELECT throws_ok(
  $$INSERT INTO t1299.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 500), (1, 'weight', 1000)$$,
  '23505', NULL,
  'UNIQUE (product_id, unit_kind) forbids a second rung of one kind'
);

-- 2. The drop, as the migration performs it.
ALTER TABLE t1299.psu DROP CONSTRAINT IF EXISTS product_selling_units_product_id_unit_kind_key;

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 't1299.psu'::regclass
       AND conname = 'product_selling_units_product_id_unit_kind_key'
  ),
  'after the drop the constraint is gone'
);

-- 3. After the drop the ladder exists, and the per-kind index still forbids a duplicate rung.
SELECT lives_ok(
  $$INSERT INTO t1299.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 500), (1, 'weight', 1000)$$,
  'after the drop a product can hold two rungs of one kind'
);

SELECT throws_ok(
  $$INSERT INTO t1299.psu (product_id, unit_kind, grams) VALUES (1, 'weight', 500)$$,
  '23505', NULL,
  'a duplicate rung is still refused, by the per-kind index rather than the dropped constraint'
);

-- 4. The rollback's refusal: with a product now holding two rungs, restoring the constraint cannot
--    succeed and the rollback says so instead of deleting a row.
CREATE FUNCTION t1299.rollback_guard() RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_dupes text;
  v_count integer;
BEGIN
  SELECT count(*),
         string_agg(product_id::text || ' (' || unit_kind || ' x' || n::text || ')', ', ' ORDER BY product_id)
    INTO v_count, v_dupes
    FROM (
      SELECT product_id, unit_kind, count(*) AS n
        FROM t1299.psu
       GROUP BY product_id, unit_kind
      HAVING count(*) > 1
    ) d;

  IF v_count > 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1299_REFUSED: % product/kind pair(s) now hold more than one row: %. UNIQUE (product_id, unit_kind) cannot be restored without deleting rows, and this rollback will not delete data to make its own constraint fit. Resolve those rows by hand, then re-run.', v_count, v_dupes;
  END IF;
END
$f$;

SELECT throws_ok('SELECT t1299.rollback_guard()', 'P0001', NULL, 'the rollback refuses when the data holds a ladder');

-- 5. And it refuses by name, so an operator knows which product to look at.
SELECT throws_like(
  'SELECT t1299.rollback_guard()',
  '%1 (weight x2)%',
  'the refusal names the product and the kind'
);

-- 6. The post-check: a missing per-kind index must fail the migration rather than leave a table with
--    no uniqueness at all.
CREATE FUNCTION t1299.post_check(p_schema text, p_names text[]) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(want, ', ' ORDER BY want)
    INTO v_missing
    FROM unnest(p_names) AS want
   WHERE NOT EXISTS (
     SELECT 1
       FROM pg_class i
       JOIN pg_namespace n ON n.oid = i.relnamespace
      WHERE n.nspname = p_schema AND i.relname = want AND i.relkind = 'i'
   );

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'REFUSED_1299: after the drop the per-kind uniqueness indexes are missing (%), so this database would allow a duplicate rung. Stop and read the state before going further.', v_missing;
  END IF;
END
$f$;

SELECT lives_ok(
  $$SELECT t1299.post_check('t1299', ARRAY['uq_product_selling_units_weight'])$$,
  'the post-check passes when the per-kind index is present'
);

SELECT throws_ok(
  $$SELECT t1299.post_check('t1299', ARRAY['uq_product_selling_units_weight', 'uq_product_selling_units_money'])$$,
  'P0001', NULL,
  'the post-check refuses when a per-kind index is missing'
);

SELECT * FROM finish();

ROLLBACK;
