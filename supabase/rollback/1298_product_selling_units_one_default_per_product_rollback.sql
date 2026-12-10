-- Rollback for 1298_product_selling_units_one_default_per_product.sql.
--
-- READ THIS BEFORE RUNNING IT ON PRODUCTION. On production this index is not 1298's own object: it
-- was created by the 704 that production ran, on 2026-12-07, and 1298 only asserts it exists under
-- that name. Dropping it there removes a rule production has enforced since that day and reopens
-- the hole 1298 closes: a product can then hold two defaults again. That may be what an operator
-- wants, but it is a decision about production, not the routine inverse of this file, and the file
-- name should not be allowed to imply otherwise.
--
-- On a database built from the tree the index is 1298's own and this is the ordinary inverse.
--
-- It refuses when the index is absent, so a rollback run twice reports the truth instead of
-- succeeding silently.
--
-- The proof that the index is gone afterwards is a catalogue read, not a reading of this file:
-- supabase/tests/1298_product_selling_units_one_default_per_product_test.sql applies the migration,
-- applies this rollback, and compares the catalogue before and after.

DO $guard$
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1298_REFUSED: public.product_selling_units is absent';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM pg_class i
      JOIN pg_namespace n ON n.oid = i.relnamespace
     WHERE n.nspname = 'public'
       AND i.relname = 'product_selling_units_one_default_idx'
       AND i.relkind = 'i'
  ) THEN
    RAISE EXCEPTION 'ROLLBACK_1298_REFUSED: public.product_selling_units_one_default_idx is not present, so there is nothing to remove';
  END IF;
END
$guard$;

DROP INDEX IF EXISTS public.product_selling_units_one_default_idx;
