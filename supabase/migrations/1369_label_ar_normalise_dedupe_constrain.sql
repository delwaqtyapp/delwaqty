-- 1369: label_ar is normalised, the rows that would collide are refused, and the CHECK is added.
--
-- WHY THIS FILE EXISTS. `uq_product_selling_units_bundle_piece` is a partial unique index:
--
--   CREATE UNIQUE INDEX uq_product_selling_units_bundle_piece
--     ON public.product_selling_units (product_id, unit_kind)
--     WHERE unit_kind IN ('bundle', 'piece') AND label_ar IS NULL;        (910:456-458, pinned at 1402:93)
--
-- A blank label is not NULL, so a row with label_ar = '' or '   ' is outside the index's
-- population and a product can hold any number of unnamed-by-blankness bundle rows that the index
-- exists to forbid. The table definition in the tree carries the guard that closes this
-- (704:77, `label_ar text CHECK (label_ar IS NULL OR btrim(label_ar) <> '')`), but 704 creates the
-- table with CREATE TABLE IF NOT EXISTS, so on a database where the table already existed that
-- CHECK was never added - which is why 910 exists at all ("repair align prod"). Whether production
-- carries the CHECK is still an open measurement, not a fact this file may assume.
--
-- WHAT MADE IT URGENT, 2026-12-19. The leftover two-value `unit_kind_check` that blocked a bundle
-- row from existing at all was dropped in production by 1403, verified that evening with two
-- rolled-back probes (`bundle` and `weight` both insert now). Until then this hole was theoretical
-- because the row could not exist; from 1403 on it is reachable.
--
-- ORDER: normalise, then de-duplicate, then constrain - main's condition of 2026-12-11 13:39, in
-- that order and in one file. The de-duplication half is deliberately a REFUSAL, not a delete:
-- merging or dropping rows on a live table is main's decision, so this file counts the rows that
-- would collide, names them, and stops with the counts. A file that guessed which of two live rows
-- a merchant meant would be a worse defect than the one it fixes.
--
-- WHAT IT DOES NOT DO. It does not touch any body, so it pins no body. It does not change the
-- index or its predicate; the postcheck pins the index definition so a later file that widens the
-- predicate is caught here rather than in a cart. It does not set updated_at on the rows it
-- normalises: the label's meaning does not change, only its spelling, and a data migration that
-- rewrites updated_at makes every downstream "changed since" read lie.
--
-- REVERSAL. There is no rollback file with this migration. What is reversible is the
-- constraint: DROP CONSTRAINT product_selling_units_label_ar_check restores the ability to
-- insert a blank label. What is not reversible is the normalisation - blanks became NULL and
-- nothing records which rows they were, because a blank and a NULL mean the same thing to
-- every reader of this column, and the index treats them the same once they are normalised.
-- Written down here rather than left to be worked out, so nobody later restores a
-- distinction that carried no meaning.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh). Idempotent: the normalise is a no-op on a
-- second run, and the CHECK is added only when an equivalent one is absent.

-- ─── A. Preflight: what is there now, and what normalising would collide ───
DO $pre$
DECLARE
  v_blanks     bigint;
  v_blank_ids  text;
  v_collisions bigint;
  v_pairs      text;
  v_check      text;
BEGIN
  IF to_regclass('public.product_selling_units') IS NULL THEN
    RAISE EXCEPTION '1369 pre: public.product_selling_units is not present';
  END IF;

  SELECT string_agg(c.conname || ' ' || pg_get_constraintdef(c.oid), '; ')
    INTO v_check
  FROM pg_constraint c
  WHERE c.conrelid = 'public.product_selling_units'::regclass
    AND c.contype = 'c'
    AND pg_get_constraintdef(c.oid) ILIKE '%label_ar%';

  SELECT count(*) INTO v_blanks
  FROM public.product_selling_units
  WHERE label_ar IS NOT NULL AND btrim(label_ar) = '';

  SELECT string_agg(format('%s (%s/%s)', id, product_id, unit_kind), ', ')
    INTO v_blank_ids
  FROM (SELECT id, product_id, unit_kind
          FROM public.product_selling_units
         WHERE label_ar IS NOT NULL AND btrim(label_ar) = ''
         ORDER BY id
         LIMIT 10) b;

  RAISE NOTICE '1369 pre: label_ar CHECK % ; blank label rows: %',
    coalesce('present as ' || v_check, 'ABSENT'), v_blanks;
  IF v_blanks > 0 THEN
    RAISE NOTICE '1369 pre: blank rows (first 10): %', v_blank_ids;
  END IF;

  -- The rows normalisation would push into the index's population that already have a row there.
  SELECT count(*), string_agg(format('%s/%s', product_id, unit_kind), ', ')
    INTO v_collisions, v_pairs
  FROM (
    SELECT product_id, unit_kind
      FROM public.product_selling_units
     WHERE unit_kind IN ('bundle', 'piece')
       AND (label_ar IS NULL OR btrim(label_ar) = '')
     GROUP BY product_id, unit_kind
    HAVING count(*) > 1
     LIMIT 10) c;

  IF v_collisions > 0 THEN
    RAISE EXCEPTION '1369 pre: normalising would collide % (product_id/unit_kind) pair(s) with an '
                    'existing unnamed row: %. Merging or dropping live rows is main''s decision; this '
                    'file stops here with the counts rather than choosing.', v_collisions, v_pairs;
  END IF;
END
$pre$;

-- ─── B. Normalise: a blank label becomes "no label" ───
DO $norm$
DECLARE
  v_changed bigint;
BEGIN
  UPDATE public.product_selling_units
     SET label_ar = NULL
   WHERE label_ar IS NOT NULL
     AND btrim(label_ar) = '';
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  RAISE NOTICE '1369 normalise: % row(s) moved from a blank label to no label', v_changed;
END
$norm$;

-- ─── C. De-duplicate: nothing to do, and the postcheck proves it ───
-- Normalisation cannot create a duplicate: the unique index forbids two NULL-label rows for the
-- same (product_id, unit_kind), and section A refused before any row moved. So the de-duplication
-- step is empty by construction, and section D proves the property holds rather than assuming it.
-- A future file that has to merge rows gets its own number and main's decision.

-- ─── D. Constrain: add the CHECK when an equivalent one is absent ───
DO $chk$
DECLARE
  v_present boolean;
BEGIN
  SELECT EXISTS (
           SELECT 1
             FROM pg_constraint c
            WHERE c.conrelid = 'public.product_selling_units'::regclass
              AND c.contype  = 'c'
              AND pg_get_constraintdef(c.oid) ILIKE '%label_ar%'
              AND pg_get_constraintdef(c.oid) ILIKE '%btrim%')
    INTO v_present;

  IF v_present THEN
    RAISE NOTICE '1369: an equivalent label_ar CHECK is already present; nothing to add';
  ELSE
    ALTER TABLE public.product_selling_units
      ADD CONSTRAINT product_selling_units_label_ar_check
      CHECK (label_ar IS NULL OR btrim(label_ar) <> '') NOT VALID;
    ALTER TABLE public.product_selling_units
      VALIDATE CONSTRAINT product_selling_units_label_ar_check;
    RAISE NOTICE '1369: label_ar CHECK added and validated';
  END IF;
END
$chk$;

-- ─── E. Postcheck: the property, the constraint, the index ───
DO $post$
DECLARE
  v_blanks     bigint;
  v_validated  boolean;
  v_dupes      bigint;
  v_want       text := 'CREATE UNIQUE INDEX uq_product_selling_units_bundle_piece ON public.product_selling_units USING btree (product_id, unit_kind) WHERE ((unit_kind = ANY (ARRAY[''bundle''::text, ''piece''::text])) AND (label_ar IS NULL))';
  v_got        text;
BEGIN
  SELECT count(*) INTO v_blanks
  FROM public.product_selling_units
  WHERE label_ar IS NOT NULL AND btrim(label_ar) = '';
  IF v_blanks > 0 THEN
    RAISE EXCEPTION '1369 postcheck: % blank label row(s) remain after normalisation', v_blanks;
  END IF;

  SELECT bool_and(c.convalidated) INTO v_validated
  FROM pg_constraint c
  WHERE c.conrelid = 'public.product_selling_units'::regclass
    AND c.contype  = 'c'
    AND pg_get_constraintdef(c.oid) ILIKE '%label_ar%';
  IF v_validated IS NOT TRUE THEN
    RAISE EXCEPTION '1369 postcheck: no validated label_ar CHECK on public.product_selling_units';
  END IF;

  SELECT count(*) INTO v_dupes
  FROM (SELECT product_id, unit_kind
          FROM public.product_selling_units
         WHERE unit_kind IN ('bundle', 'piece') AND label_ar IS NULL
         GROUP BY product_id, unit_kind
        HAVING count(*) > 1) d;
  IF v_dupes > 0 THEN
    RAISE EXCEPTION '1369 postcheck: % (product_id, unit_kind) pair(s) carry more than one unnamed row', v_dupes;
  END IF;

  SELECT i.indexdef INTO v_got
  FROM pg_indexes i
  WHERE i.schemaname = 'public'
    AND i.tablename  = 'product_selling_units'
    AND i.indexname  = 'uq_product_selling_units_bundle_piece';
  IF v_got IS DISTINCT FROM v_want THEN
    RAISE EXCEPTION '1369 postcheck: uq_product_selling_units_bundle_piece is not the pinned definition. want: % got: %',
      v_want, coalesce(v_got, '(absent)');
  END IF;

  RAISE NOTICE '1369 postcheck: zero blanks, label_ar CHECK validated, no duplicate unnamed rows, index pinned';
END
$post$;
