-- Rollback for 1402_drop_product_selling_units_product_kind_unique.sql
-- (re-cut of #1626's 1299 rollback).
--
-- The inverse of a drop that removed a restriction is not always
-- available. Once 1402 has run a product may hold two rungs of one kind,
-- which is the point of the change, so re-adding UNIQUE (product_id,
-- unit_kind) can fail on rows that are legitimate under the new rule.
-- This rollback therefore reads the data first and refuses, naming the
-- products, instead of letting ALTER TABLE fail with a bare unique
-- violation - and it never deletes rows to make room.
--
-- ON PRODUCTION this constraint is not 1402's own object: production had
-- it from the substituted 704 before 1402 dropped it. Restoring it there
-- puts back the rule that forbids the ladder, which is the opposite of
-- what 1402 was for. That may be what an operator wants, but they should
-- be told so rather than infer it from a file called "rollback".
--
-- Proof that the refusal fires, and that the restore works when the
-- data allows it, is in
-- supabase/tests/1402_drop_product_selling_units_product_kind_unique_test.sql.

DO $guard$
DECLARE
  v_dupes text;
  v_count integer;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1402_REFUSED: public.product_selling_units is absent';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_product_id_unit_kind_key'
  ) THEN
    RAISE NOTICE '1402 rollback: product_selling_units_product_id_unit_kind_key is already present; nothing to restore.';
    RETURN;
  END IF;

  SELECT count(*),
         string_agg(product_id::text || ' (' || unit_kind || ' x' || n::text || ')', ', ' ORDER BY product_id)
    INTO v_count, v_dupes
    FROM (
      SELECT product_id, unit_kind, count(*) AS n
        FROM public.product_selling_units
       GROUP BY product_id, unit_kind
      HAVING count(*) > 1
    ) d;

  IF v_count > 0 THEN
    RAISE EXCEPTION 'ROLLBACK_1402_REFUSED: % product/kind pair(s) now hold more than one row: %. UNIQUE (product_id, unit_kind) cannot be restored without deleting rows, and this rollback will not delete data to make its own constraint fit. Resolve those rows by hand, then re-run.', v_count, v_dupes;
  END IF;

  EXECUTE 'ALTER TABLE public.product_selling_units ADD CONSTRAINT product_selling_units_product_id_unit_kind_key UNIQUE (product_id, unit_kind)';
END
$guard$;

DO $post$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.product_selling_units'::regclass
       AND conname = 'product_selling_units_product_id_unit_kind_key'
       AND pg_get_constraintdef(oid) = 'UNIQUE (product_id, unit_kind)'
  ) THEN
    RAISE EXCEPTION 'ROLLBACK_1402: product_selling_units_product_id_unit_kind_key is not on the table with the restored definition after the rollback. Do not report this rollback as run.';
  END IF;
END
$post$;
