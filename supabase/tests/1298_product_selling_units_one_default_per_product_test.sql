-- 1298: the duplicate-default guard must refuse and name the products, and the index the migration
-- creates must actually forbid a second default.
--
-- PROVED ON A SUBSTITUTED CHAIN, and the header says so rather than implying otherwise: the
-- migration's guard reads public.product_selling_units by name, and a chain build has no product rows
-- to hang two defaults on, so this test builds a probe table with the same shape and the same
-- predicate, and proves the predicate and the index definition there. What it does not prove is the
-- text of the migration's own DO block; that is proved by running the migration against a
-- production-shaped copy, recorded in the ledger entry for 1298.
--
-- Runs in one transaction and rolls back.

BEGIN;

SELECT plan(6);

CREATE SCHEMA t1298;

CREATE TABLE t1298.product_selling_units (
  id         serial PRIMARY KEY,
  product_id integer NOT NULL,
  unit_kind  text    NOT NULL,
  is_default boolean NOT NULL DEFAULT false
);

-- The guard's predicate, copied from the migration: find products holding more than one default.
CREATE FUNCTION t1298.guard() RETURNS void LANGUAGE plpgsql AS $f$
DECLARE
  v_dupes text;
  v_count integer;
BEGIN
  SELECT count(*),
         string_agg(product_id::text || ' (' || n::text || ' defaults)', ', ' ORDER BY product_id)
    INTO v_count, v_dupes
    FROM (
      SELECT product_id, count(*) AS n
        FROM t1298.product_selling_units
       WHERE is_default
       GROUP BY product_id
      HAVING count(*) > 1
    ) d;

  IF v_count > 0 THEN
    RAISE EXCEPTION 'REFUSED_1298: % product(s) already hold more than one is_default row: %. A database cannot be given this rule while its data breaks it, and this migration will not choose which default to keep. Resolve those products by hand, then re-run.', v_count, v_dupes;
  END IF;
END
$f$;

INSERT INTO t1298.product_selling_units (product_id, unit_kind, is_default) VALUES
  (1, 'piece', true),
  (2, 'piece', true),
  (2, 'weight', false);

-- 1. A database that obeys the rule passes the guard.
SELECT lives_ok('SELECT t1298.guard()', 'a table with at most one default per product passes the guard');

-- 2. The index the migration creates, created here with the same definition.
CREATE UNIQUE INDEX product_selling_units_one_default_idx
  ON t1298.product_selling_units (product_id) WHERE is_default;

SELECT ok(
  EXISTS (
    SELECT 1
      FROM pg_index x
      JOIN pg_class i ON i.oid = x.indexrelid
      JOIN pg_namespace n ON n.oid = i.relnamespace
     WHERE n.nspname = 't1298'
       AND i.relname = 'product_selling_units_one_default_idx'
       AND x.indisunique
       AND pg_get_expr(x.indpred, x.indrelid) = 'is_default'
  ),
  'the index is unique on (product_id) WHERE is_default, which is what production carries'
);

-- 3. The rule bites: a second default for the same product is refused.
SELECT throws_ok(
  $$INSERT INTO t1298.product_selling_units (product_id, unit_kind, is_default) VALUES (1, 'weight', true)$$,
  '23505', NULL,
  'a second default for one product is refused by the index'
);

-- 4. With the index absent and the data broken, the guard refuses. The second default is inserted
--    here because the index was what refused it a moment ago.
DROP INDEX t1298.product_selling_units_one_default_idx;
INSERT INTO t1298.product_selling_units (product_id, unit_kind, is_default) VALUES (1, 'weight', true);
SELECT throws_ok('SELECT t1298.guard()', 'P0001', NULL, 'the guard refuses when a product already holds two defaults');

-- 5. And the refusal names the product and how many defaults it holds, so an operator can act on it.
SELECT throws_like(
  'SELECT t1298.guard()',
  '%1 product(s) already hold more than one is_default row: 1 (2 defaults)%',
  'the refusal names the product and the count'
);

-- 6. The rollback's refusal: it must not succeed when the index is not there.
CREATE FUNCTION t1298.rollback_guard() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF NOT EXISTS (
    SELECT 1
      FROM pg_class i
      JOIN pg_namespace n ON n.oid = i.relnamespace
     WHERE n.nspname = 't1298'
       AND i.relname = 'product_selling_units_one_default_idx'
       AND i.relkind = 'i'
  ) THEN
    RAISE EXCEPTION 'ROLLBACK_1298_REFUSED: public.product_selling_units_one_default_idx is not present, so there is nothing to remove';
  END IF;
END
$f$;

SELECT throws_ok('SELECT t1298.rollback_guard()', 'P0001', NULL, 'the rollback refuses when the index is already absent');

SELECT * FROM finish();

ROLLBACK;
