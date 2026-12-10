-- 1306_drop_product_selling_units_unit_kind_check.sql
-- Production carries two CHECK constraints on public.product_selling_units.unit_kind. This file drops the
-- narrower one and leaves the wider one, because the two lists intersect at one value and the ladder 704
-- was written for cannot be written at all while both exist.
--
-- WHAT IS THERE, measured on production (bttnlkmwhorjamzemwda, read-only, 2026-12-10 11:13 EET):
--   product_selling_units_unit_kind_check  CHECK (unit_kind IN ('piece','kg'))                   validated
--   product_selling_units_unit_kind_chk    CHECK (unit_kind IN ('weight','money','bundle','piece',
--                                                              'pack','carton','liter'))          validated
--   product_selling_units_kind_value_chk   the per-kind value rule (weight needs grams, money needs
--                                          amount_egp, pack needs item_count, carton needs item_count
--                                          = 30, liter needs liters, bundle and piece carry none)   validated
--   product_selling_units_weight_ladder_chk, product_selling_units_money_ladder_chk                validated
--   rows 15, every one of them 'piece'; rows whose unit_kind is outside the seven: 0; dependents on
--   the narrow constraint in pg_depend: 0.
--
-- WHY THE NARROW ONE GOES. The two lists intersect at 'piece' alone, so production accepts a new row of
-- exactly one kind today. A weight row and a money row are refused by the narrow constraint before the
-- per-kind value rule or either ladder is ever reached - measured on production's own shape: 23514 on
-- product_selling_units_unit_kind_check for both, and still 23514 after 1299 drops the UNIQUE
-- (product_id, unit_kind). Selling by weight is a feature the cashier side already has, so the ladder is
-- not a design nobody uses; it is a design the server refuses to store.
--
-- WHAT THE DROP LETS THROUGH: nothing the seven-kind check does not name. The narrow list is
-- {piece, kg}. 'piece' is in the seven-kind list. 'kg' is in neither the seven-kind list nor
-- kind_value_chk, which has no 'kg' branch, so a 'kg' row cannot be written today and cannot be written
-- after this file either - measured, a 'kg' insert is refused 23514 on kind_value_chk. No row carries
-- 'kg': 0 of 15. Nothing else is relaxed. kind_value_chk, the weight ladder and the money ladder all
-- stay, and those are what make the wider list safe to hold.
--
-- WHAT THIS FILE DOES NOT DO. It does not touch product_selling_units_unit_kind_chk, kind_value_chk,
-- either ladder, the UNIQUE (product_id, unit_kind) that 1299 drops, the one-default index 1298
-- creates, or the plain (product_id) index this ledger records as tidying deliberately not done. It
-- writes no data.
--
-- ORDER. Independent of 1299, and both are needed: 1299 removes the one-row-per-kind limit, this file
-- removes the kind-vocabulary limit, and a weight ladder needs both. Its number is above both, so it
-- merges after them, which is the order the ledger requires.
--
-- PRODUCTION DDL. It goes out in a window, with its rollback rehearsed against a restored copy, on the
-- same terms as 1299.

-- The guards run in this order on purpose: the table first, then the rows, then the two checks that have to
-- survive. A row whose kind no check names is the state an operator can act on, so it is reported before a
-- missing check is, and each of the four refuses in a case the test proves.
DO $guard$
DECLARE
  v_kinds text;
  v_n integer;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'REFUSED_1306: public.product_selling_units is absent, so there is nothing to change';
  END IF;

  SELECT count(*), string_agg(DISTINCT unit_kind, ', ' ORDER BY unit_kind)
    INTO v_n, v_kinds
    FROM public.product_selling_units
   WHERE unit_kind NOT IN ('weight','money','bundle','piece','pack','carton','liter');
  IF v_n > 0 THEN
    RAISE EXCEPTION 'REFUSED_1306: % row(s) carry a unit_kind the seven-kind check does not name (%). This file does not choose what happens to those rows; resolve them first.', v_n, v_kinds;
  END IF;

  -- The constraint this file leaves behind has to be there, validated, before the other one goes. Without
  -- it the column would end up with no kind vocabulary at all, which is worse than the state this file
  -- finds.
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_chk'
       AND contype = 'c'
       AND convalidated
  ) THEN
    RAISE EXCEPTION 'REFUSED_1306: product_selling_units_unit_kind_chk is absent or not validated. That is the kind vocabulary this file leaves in place; dropping the narrow check without it would leave unit_kind unconstrained. Stop and read the state.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_kind_value_chk'
       AND contype = 'c'
       AND convalidated
  ) THEN
    RAISE EXCEPTION 'REFUSED_1306: product_selling_units_kind_value_chk is absent or not validated. The wider kind list is only safe with the per-kind value rule in place; a kind with no value rule stores a rung nothing can price.';
  END IF;
END
$guard$;

ALTER TABLE public.product_selling_units
  DROP CONSTRAINT IF EXISTS product_selling_units_unit_kind_check;

-- What exists afterwards is what this file meant, or it fails here rather than leaving a database that
-- believes it has the wider vocabulary.
DO $post$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_check'
  ) THEN
    RAISE EXCEPTION 'REFUSED_1306: product_selling_units_unit_kind_check is still present after the drop';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_chk'
       AND contype = 'c'
       AND convalidated
  ) THEN
    RAISE EXCEPTION 'REFUSED_1306: product_selling_units_unit_kind_chk is not, afterwards, a validated check on the seven kinds';
  END IF;
END
$post$;
