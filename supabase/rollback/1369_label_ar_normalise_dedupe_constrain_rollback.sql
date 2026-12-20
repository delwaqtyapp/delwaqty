-- Rollback for 1369_label_ar_normalise_dedupe_constrain.sql: drop the label_ar CHECK.
--
-- 1369 did two things and only one of them can be undone. It normalised blank labels to NULL,
-- and it added CHECK (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10)
-- || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194)
-- || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201)
-- || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') <> ''), named
-- product_selling_units_label_ar_not_blank. This file drops that constraint and only that one:
-- 704's narrower `product_selling_units_label_ar_check` (btrim) is another migration's object
-- and is left exactly as it is. It does NOT restore the blanks, deliberately: a blank and a NULL mean the same
-- thing to every reader of this column, the unique index treats them the same, and nothing
-- recorded which rows carried which - so restoring the distinction would mean inventing it.
-- The migration's own REVERSAL paragraph says the same thing, and this is the file that acts
-- on it.
--
-- The drop is by name, and the name is checked first. A database where the constraint is
-- absent, or where something else answers to that name, is not the database this rollback was
-- written for: the first is reported and left alone, the second refuses rather than dropping
-- whatever happens to be there.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).

DO $r$
DECLARE
  v_def text;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION '1369 rollback: public.product_selling_units is not present, so there is nothing this rollback could undo';
  END IF;

  SELECT pg_get_constraintdef(c.oid)
    INTO v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'public.product_selling_units'::regclass
     AND c.conname  = 'product_selling_units_label_ar_not_blank'
     AND c.contype  = 'c';

  IF v_def IS NULL THEN
    RAISE NOTICE '1369 rollback: product_selling_units_label_ar_not_blank is not present; nothing to drop';
    RETURN;
  END IF;

  -- Recognise the constraint this file's migration adds, by the predicate that distinguishes it
  -- from 704's: the whitespace set, which pg_get_constraintdef renders as chr() calls. A btrim
  -- test here would refuse 1369's own constraint, since it does not mention btrim at all.
  IF v_def NOT ILIKE '%label_ar%' OR position('chr(8239)' in v_def) = 0 THEN
    RAISE EXCEPTION '1369 rollback: product_selling_units_label_ar_not_blank is not the constraint 1369 added (%). Refusing to drop a constraint this file does not recognise.', v_def;
  END IF;

  EXECUTE 'ALTER TABLE public.product_selling_units DROP CONSTRAINT product_selling_units_label_ar_not_blank';
  RAISE NOTICE '1369 rollback: dropped product_selling_units_label_ar_not_blank (%). Blank labels are insertable again; the rows 1369 normalised stay NULL by design.', v_def;
END
$r$;

-- The index goes back too. 1369 widened uq_product_selling_units_bundle_piece's predicate to
-- treat a whitespace-only label as unnamed; leaving that behind after the CHECK is gone would
-- mean the rollback kept half the fix, and a duplicate unnamed row would still be refused by an
-- index whose stated meaning no longer matches the table's. Restoring the original predicate is
-- the other half of putting the database back where it was.
DO $i$
DECLARE
  v_def text;
BEGIN
  SELECT i.indexdef INTO v_def
  FROM pg_indexes i
  WHERE i.schemaname = 'public'
    AND i.tablename  = 'product_selling_units'
    AND i.indexname  = 'uq_product_selling_units_bundle_piece';

  IF v_def IS NULL THEN
    RAISE EXCEPTION '1369 rollback: uq_product_selling_units_bundle_piece is missing; this rollback restores its predicate, it does not create it from nothing';
  END IF;

  IF position('chr(8239)' in v_def) = 0 THEN
    RAISE NOTICE '1369 rollback: the index predicate is already the pre-1369 one; nothing to restore';
    RETURN;
  END IF;

  DROP INDEX public.uq_product_selling_units_bundle_piece;
  CREATE UNIQUE INDEX uq_product_selling_units_bundle_piece
    ON public.product_selling_units (product_id, unit_kind)
    WHERE unit_kind IN ('bundle', 'piece')
      AND label_ar IS NULL;
  RAISE NOTICE '1369 rollback: uq_product_selling_units_bundle_piece restored to label_ar IS NULL';
END
$i$;

-- The postcheck proves the drop happened, the same way the migration proves the add did.
DO $post$
BEGIN
  IF EXISTS (SELECT 1
               FROM pg_constraint c
              WHERE c.conrelid = 'public.product_selling_units'::regclass
                AND c.conname  = 'product_selling_units_label_ar_not_blank') THEN
    RAISE EXCEPTION '1369 rollback postcheck: product_selling_units_label_ar_not_blank is still present';
  END IF;
END
$post$;
