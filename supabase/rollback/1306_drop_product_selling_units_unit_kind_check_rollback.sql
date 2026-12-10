-- 1306_drop_product_selling_units_unit_kind_check_rollback.sql
-- Puts product_selling_units_unit_kind_check back, CHECK (unit_kind IN ('piece','kg')), validated, which
-- is the state 1306 found.
--
-- IT REFUSES ON A DATABASE THAT HAS STARTED USING THE LADDER, and that is the point rather than a
-- limitation. Once a weight or money row exists, the narrow check is false for it, so ADD CONSTRAINT would
-- fail with a bare violation and leave the operator to work out which rows caused it. This file will not
-- choose which rows to delete, and it will not add the constraint NOT VALID to make itself succeed: a
-- rollback that leaves a check the existing rows do not satisfy is a worse state than no rollback.
--
-- So the sequence is: run this first, before anything writes a rung; if it refuses, the database has used
-- the feature and the decision is a data decision, not a rollback.

DO $guard$
DECLARE
  v_kinds text;
  v_n integer;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1306_REFUSED: public.product_selling_units is absent, so there is nothing to restore the constraint on';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_check'
  ) THEN
    RAISE EXCEPTION 'ROLLBACK_1306_REFUSED: product_selling_units_unit_kind_check is already present, so there is nothing to put back';
  END IF;

  SELECT count(*), string_agg(DISTINCT unit_kind, ', ' ORDER BY unit_kind)
    INTO v_n, v_kinds
    FROM public.product_selling_units
   WHERE unit_kind NOT IN ('piece','kg');
  IF v_n > 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1306_REFUSED: % row(s) hold a unit_kind the narrow check would refuse (%). The ladder has been used here; restoring the check is a data decision, not a rollback.', v_n, v_kinds;
  END IF;
END
$guard$;

ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_unit_kind_check
  CHECK (unit_kind = ANY (ARRAY['piece'::text, 'kg'::text]));

DO $post$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_unit_kind_check'
       AND contype = 'c'
       AND convalidated
  ) THEN
    RAISE EXCEPTION 'ROLLBACK_1306_REFUSED: product_selling_units_unit_kind_check is not, afterwards, a validated check on (piece, kg)';
  END IF;
END
$post$;
