-- 1306_drop_product_selling_units_unit_kind_check_test.sql
-- What this file tests, in both directions: after 1306, the six kinds the seven-kind check names and the
-- narrow one never allowed are writable, and everything the surviving checks refuse is still refused.
--
-- THIS IS A RUN AGAINST THE REAL FILE, not a case against synthetic input: the migration is applied to the
-- database this test runs on, and the rows below go into public.product_selling_units itself. It was run on
-- a copy of the 2026-12-07 public schema carrying production's exact product_selling_units (its columns,
-- its 14 constraints, its 12 indexes, its policy), twice: with 1306 applied, every case green; without it,
-- cases 3 to 8 red with 23514 on product_selling_units_unit_kind_check, which is the state the migration
-- exists to end.
--
-- The cases, and what each one is for:
--   1. the narrow check is gone.
--   2. the seven-kind check is present and validated - the vocabulary that survives.
--   3-8. a weight row at 500 g, a money row at 10, a pack of 6, a liter row at 2.5, a carton of 30 and a
--        bundle row all insert. These are the kinds production refused; 'weight' and 'money' are the two
--        the ladder is about.
--   9. a piece row still inserts - the one kind both lists allowed is not collateral.
--  10. an unknown kind ('foo') is refused 23514 by the surviving check.
--  11. 'kg' - the narrow list's other value - is refused 23514, so dropping the narrow check did not make
--      a kind that no other rule names writable.
--  12. a weight row at 333 g is refused 23514 by the weight ladder: the per-kind value rule and the ladders
--      are still doing their job, which is what makes the wider vocabulary safe.
--  13. a money row at 7 is refused 23514 by the money ladder, the same check on the other kind.
--
-- Runs in one transaction and rolls back.

BEGIN;

SELECT plan(13);

CREATE TEMP TABLE t1306_p AS SELECT NULL::uuid AS id WHERE false;

INSERT INTO public.products (merchant_id, name, price)
VALUES ((SELECT merchant_id FROM public.products WHERE merchant_id IS NOT NULL LIMIT 1), 't1306 probe', 1);

INSERT INTO t1306_p SELECT id FROM public.products WHERE name = 't1306 probe';

SELECT ok(
  NOT EXISTS (SELECT 1 FROM pg_constraint
               WHERE conrelid = 'public.product_selling_units'::regclass
                 AND conname = 'product_selling_units_unit_kind_check'),
  'the narrow kind check is gone');

SELECT ok(
  EXISTS (SELECT 1 FROM pg_constraint
           WHERE conrelid = 'public.product_selling_units'::regclass
             AND conname = 'product_selling_units_unit_kind_chk'
             AND contype = 'c'
             AND convalidated),
  'the seven-kind check is present and validated');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, grams)
  SELECT id, 'weight', 'w500', false, 500 FROM t1306_p
$$, 'a weight row at 500 g inserts');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, amount_egp)
  SELECT id, 'money', 'm10', false, 10 FROM t1306_p
$$, 'a money row at 10 inserts');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, item_count)
  SELECT id, 'pack', 'p6', false, 6 FROM t1306_p
$$, 'a pack of 6 inserts');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, liters)
  SELECT id, 'liter', 'l25', false, 2.5 FROM t1306_p
$$, 'a liter row at 2.5 inserts');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, item_count)
  SELECT id, 'carton', 'c30', false, 30 FROM t1306_p
$$, 'a carton of 30 inserts');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default)
  SELECT id, 'bundle', 'b1', false FROM t1306_p
$$, 'a bundle row inserts');

SELECT lives_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default)
  SELECT id, 'piece', 'pc1', false FROM t1306_p
$$, 'a piece row still inserts');

SELECT throws_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default)
  SELECT id, 'foo', 'x', false FROM t1306_p
$$, '23514', NULL, 'an unknown kind is refused by the surviving check');

SELECT throws_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default)
  SELECT id, 'kg', 'x', false FROM t1306_p
$$, '23514', NULL, '''kg'' is refused: the narrow list''s other value is not writable');

SELECT throws_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, grams)
  SELECT id, 'weight', 'w333', false, 333 FROM t1306_p
$$, '23514', NULL, 'the weight ladder still refuses a rung it does not name');

SELECT throws_ok($$
  INSERT INTO public.product_selling_units (product_id, unit_kind, label_ar, is_default, amount_egp)
  SELECT id, 'money', 'm7', false, 7 FROM t1306_p
$$, '23514', NULL, 'the money ladder still refuses an amount it does not name');

SELECT * FROM finish();

ROLLBACK;
