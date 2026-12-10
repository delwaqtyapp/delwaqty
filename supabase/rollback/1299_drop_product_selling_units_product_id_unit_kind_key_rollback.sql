-- Rollback for 1299_drop_product_selling_units_product_id_unit_kind_key.sql.
--
-- The inverse of a drop that removed a restriction is not always available. Once 1299 has run a
-- product may hold two rungs of one kind, which is the point of the change, so re-adding
-- UNIQUE (product_id, unit_kind) can fail on rows that are legitimate under the new rule. This
-- rollback therefore reads the data first and refuses, naming the products, instead of letting
-- ALTER TABLE fail with a bare unique violation - and it never deletes rows to make room.
--
-- ON PRODUCTION this constraint is not 1299's own object: production had it from the substituted 704
-- before 1299 dropped it. Restoring it there puts back the rule that forbids the ladder, which is the
-- opposite of what 1299 was for. That may be what an operator wants, but they should be told so
-- rather than infer it from a file called "rollback".
--
-- Proof that the refusal fires, and that the restore works when the data allows it, is in
-- supabase/tests/1299_drop_product_selling_units_product_id_unit_kind_key_test.sql: it applies the
-- migration, then the rollback, on a substituted chain that carries the per-kind indexes.

DO $guard$
DECLARE
  v_dupes text;
  v_count integer;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1299_REFUSED: public.product_selling_units is absent';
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
    RAISE EXCEPTION 'ROLLBACK_1299_REFUSED: % product/kind pair(s) now hold more than one row: %. UNIQUE (product_id, unit_kind) cannot be restored without deleting rows, and this rollback will not delete data to make its own constraint fit. Resolve those rows by hand, then re-run.', v_count, v_dupes;
  END IF;
END
$guard$;

ALTER TABLE public.product_selling_units
  ADD CONSTRAINT product_selling_units_product_id_unit_kind_key UNIQUE (product_id, unit_kind);
