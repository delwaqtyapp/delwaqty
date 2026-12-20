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
-- TWO CHECKS ON THIS COLUMN IS DELIBERATE, and this file adds the second without touching the
-- first. 704 created `product_selling_units_label_ar_check` with a btrim predicate and that
-- constraint keeps its name and its definition; this file's constraint is
-- `product_selling_units_label_ar_not_blank`, so on a database that has run both, the column
-- carries two CHECKs whose predicates overlap and AND together. Overlap is not redundancy here:
-- the btrim one is 704's, is already on production, and is the narrower of the two, so anything
-- this file's constraint accepts the other accepts too. Reusing 704's name would have meant
-- either silently redefining a constraint another migration owns or colliding with it, and the
-- first is an edit to an applied migration's object and the second is a failure at apply time.
-- D and E therefore recognise this file's constraint by its own name, never by "the only
-- label_ar CHECK on the table".
--
-- WHICH BLANKS. `btrim` strips U+0020 only, so a label of a tab, a non-breaking space or any
-- other Unicode space would pass a btrim-based CHECK, stay non-NULL, and sit outside the index
-- predicate exactly as '' did - the hole stays open against a phone keyboard in Arabic, where a
-- non-breaking space is an ordinary thing to type. The predicate below strips every character in
-- Unicode's Zs category plus the ASCII controls a paste can carry: U+0020, the tab and the other
-- ASCII whitespace controls, U+00A0, U+1680, U+2000-U+200A, U+202F, U+205F and U+3000. It is one
-- string, repeated verbatim in the preflight, the normalise, the CHECK, the index predicate and
-- both postchecks, because four slightly different predicates is how a file repairs a target and
-- then refuses it.
--
-- THE LOCK, recorded because it is a cost and not a detail. ADD CONSTRAINT ... NOT VALID followed
-- by VALIDATE CONSTRAINT takes ACCESS EXCLUSIVE twice inside one transaction, so the table is
-- locked for the whole scan and splitting the two statements across a transaction buys nothing.
-- Recreating the unique index below takes the same lock again. This file runs in one transaction
-- by construction; on a busy table that is one window, not three, and it is the price of closing
-- the hole rather than a reason to spread it over three migrations.
--
-- REVERSAL. The reversal is supabase/rollback/1369_label_ar_normalise_dedupe_constrain_rollback.sql.
-- It drops product_selling_units_label_ar_not_blank and only that one, so 704's
-- product_selling_units_label_ar_check is left in place on any database that has it; it restores
-- the pre-1369 index predicate, so the widened one does not outlive the CHECK it belongs with;
-- and it does NOT restore the normalisation, because a blank and a NULL mean the same thing to
-- every reader of this column and nothing recorded which rows carried which.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh). Idempotent: the normalise is a no-op on a
-- second run; the CHECK is added when no equivalent one is present, and an equivalent one that is
-- present but NOT VALID is validated rather than skipped - which is also what makes a second run
-- able to recover from a half-applied first one.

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
  WHERE label_ar IS NOT NULL AND translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '';

  SELECT string_agg(format('%s (%s/%s)', id, product_id, unit_kind), ', ')
    INTO v_blank_ids
  FROM (SELECT id, product_id, unit_kind
          FROM public.product_selling_units
         WHERE label_ar IS NOT NULL AND translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = ''
         ORDER BY id
         LIMIT 10) b;

  RAISE NOTICE '1369 pre: label_ar CHECK % ; blank label rows: %',
    coalesce('present as ' || v_check, 'ABSENT'), v_blanks;
  IF v_blanks > 0 THEN
    RAISE NOTICE '1369 pre: blank rows (first 10): %', v_blank_ids;
  END IF;

  -- The rows normalisation would push into the index's population that already have a row there.
  -- The count and the sample are two separate reads on purpose: counting the limited subquery
  -- reported min(actual, 10), and that figure is what decides how much merging a person does by
  -- hand. The count is exact; the list beside it is the first ten.
  SELECT count(*) INTO v_collisions
  FROM (
    SELECT product_id, unit_kind
      FROM public.product_selling_units
     WHERE unit_kind IN ('bundle', 'piece')
       AND (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '')
     GROUP BY product_id, unit_kind
    HAVING count(*) > 1) c;

  SELECT string_agg(format('%s/%s', product_id, unit_kind), ', ')
    INTO v_pairs
  FROM (
    SELECT product_id, unit_kind
      FROM public.product_selling_units
     WHERE unit_kind IN ('bundle', 'piece')
       AND (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '')
     GROUP BY product_id, unit_kind
    HAVING count(*) > 1
     ORDER BY product_id, unit_kind
     LIMIT 10) p;

  IF v_collisions > 0 THEN
    RAISE EXCEPTION '1369 pre: normalising would collide % (product_id/unit_kind) pair(s) with an '
                    'existing unnamed row. The first 10 of them: %. Merging or dropping live rows is '
                    'main''s decision; this file stops here with the counts rather than choosing.',
                    v_collisions, coalesce(v_pairs, '(none listed)');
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
     AND translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '';
  GET DIAGNOSTICS v_changed = ROW_COUNT;
  RAISE NOTICE '1369 normalise: % row(s) moved from a blank label to no label', v_changed;
END
$norm$;

-- ─── C. De-duplicate: nothing to do, and the postcheck proves it ───
-- Normalisation cannot create a duplicate: the unique index forbids two NULL-label rows for the
-- same (product_id, unit_kind), and section A refused before any row moved. So the de-duplication
-- step is empty by construction, and section D proves the property holds rather than assuming it.
-- A future file that has to merge rows gets its own number and main's decision.

-- ─── D. Constrain: add the CHECK when absent, validate it when present and NOT VALID ───
DO $chk$
DECLARE
  v_conname text;
  v_valid   boolean;
BEGIN
  SELECT c.conname, c.convalidated
    INTO v_conname, v_valid
    FROM pg_constraint c
   WHERE c.conrelid = 'public.product_selling_units'::regclass
     AND c.contype  = 'c'
     AND c.conname  = 'product_selling_units_label_ar_not_blank'
     AND pg_get_constraintdef(c.oid) ILIKE '%label_ar%'
     AND pg_get_constraintdef(c.oid) ILIKE '%chr(8239)%'
   LIMIT 1;

  IF v_conname IS NULL THEN
    ALTER TABLE public.product_selling_units
      ADD CONSTRAINT product_selling_units_label_ar_not_blank
      CHECK (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') <> '') NOT VALID;
    ALTER TABLE public.product_selling_units
      VALIDATE CONSTRAINT product_selling_units_label_ar_not_blank;
    RAISE NOTICE '1369: label_ar CHECK added and validated';
  ELSIF NOT v_valid THEN
    -- A present-but-NOT VALID CHECK is the ordinary way anyone adds one to a live table, and it
    -- states exactly the property this file wants. Skipping it left this file aborting at its own
    -- postcheck and unable to recover on a second run; validating it is the whole fix.
    EXECUTE format('ALTER TABLE public.product_selling_units VALIDATE CONSTRAINT %I', v_conname);
    RAISE NOTICE '1369: the existing label_ar CHECK % was NOT VALID and is now validated', v_conname;
  ELSE
    RAISE NOTICE '1369: product_selling_units_label_ar_not_blank is already present and validated; nothing to add';
  END IF;
END
$chk$;

-- ─── D2. The index predicate carries the same string ───
-- The CHECK stops a new blank label; the index stops a duplicate unnamed row. Both have to mean
-- the same thing by "unnamed", or a row can sit outside both. The index is widened rather than
-- created from nothing: this file does not own the index, it owns the definition of blank.
DO $idx$
DECLARE
  v_def text;
BEGIN
  SELECT i.indexdef INTO v_def
  FROM pg_indexes i
  WHERE i.schemaname = 'public'
    AND i.tablename  = 'product_selling_units'
    AND i.indexname  = 'uq_product_selling_units_bundle_piece';

  IF v_def IS NULL THEN
    RAISE EXCEPTION '1369: uq_product_selling_units_bundle_piece is missing; this file widens it, it does not create it from nothing';
  END IF;

  IF position('chr(8239)' in v_def) > 0 THEN
    RAISE NOTICE '1369: the index predicate already carries the whitespace set; nothing to recreate';
    RETURN;
  END IF;

  DROP INDEX public.uq_product_selling_units_bundle_piece;
  CREATE UNIQUE INDEX uq_product_selling_units_bundle_piece
    ON public.product_selling_units (product_id, unit_kind)
    WHERE unit_kind IN ('bundle', 'piece')
      AND (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '');
  RAISE NOTICE '1369: uq_product_selling_units_bundle_piece recreated with the whitespace set in its predicate';
END
$idx$;

-- ─── E. Postcheck: the property, the constraint, the index ───
DO $post$
DECLARE
  v_blanks     bigint;
  v_validated  boolean;
  v_dupes      bigint;
  v_got        text;
BEGIN
  SELECT count(*) INTO v_blanks
  FROM public.product_selling_units
  WHERE label_ar IS NOT NULL AND translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '';
  IF v_blanks > 0 THEN
    RAISE EXCEPTION '1369 postcheck: % blank label row(s) remain after normalisation', v_blanks;
  END IF;

  SELECT bool_and(c.convalidated) INTO v_validated
  FROM pg_constraint c
  WHERE c.conrelid = 'public.product_selling_units'::regclass
    AND c.contype  = 'c'
    AND c.conname  = 'product_selling_units_label_ar_not_blank'
    AND pg_get_constraintdef(c.oid) ILIKE '%label_ar%';
  IF v_validated IS NOT TRUE THEN
    RAISE EXCEPTION '1369 postcheck: product_selling_units_label_ar_not_blank is absent or not validated on public.product_selling_units';
  END IF;

  SELECT count(*) INTO v_dupes
  FROM (SELECT product_id, unit_kind
          FROM public.product_selling_units
         WHERE unit_kind IN ('bundle', 'piece')
           AND (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = '')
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
  -- Pinned by its parts, not by one exact string: D2 has just rewritten the predicate, and a
  -- literal comparison would fail on the rendering rather than on the meaning. The three parts are
  -- the ones a later file would have to remove to reopen the hole.
  IF v_got IS NULL
     OR position('chr(8239)' in v_got) = 0
     OR position('label_ar IS NULL' in v_got) = 0
     OR position('bundle' in v_got) = 0 THEN
    RAISE EXCEPTION '1369 postcheck: uq_product_selling_units_bundle_piece does not carry the unnamed predicate. got: %',
      coalesce(v_got, '(absent)');
  END IF;

  RAISE NOTICE '1369 postcheck: zero blanks, label_ar CHECK validated, no duplicate unnamed rows, index pinned';
END
$post$;
