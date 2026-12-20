-- 1369_label_ar_normalise_dedupe_constrain_test.sql
--
-- Two halves, because the file has two jobs.
--
-- PROBE (the defect, then its closure). A probe table carries the real index definition and no
-- label_ar CHECK - the shape production has if 704's CREATE TABLE IF NOT EXISTS was a no-op there.
-- On that shape a blank label is not NULL, so it sits outside the index's population and a product
-- can hold two "unnamed" bundle rows. The probe proves that hole exists, then proves the CHECK
-- closes it: a blank insert is refused 23514, and a second unnamed row is refused 23505. This half
-- is what makes the test fail on the OLD index rather than pass on a database that never had the
-- hole - a test that passes on both proves nothing.
--
-- REAL TABLE (post-migration state): the label_ar CHECK exists and is validated, and no row
-- carries a blank label.
--
-- Runs in one transaction and rolls back.

BEGIN;

SELECT plan(13);

-- ── PROBE: the shape before 1369 ─────────────────────────────────────
CREATE SCHEMA t1369;

CREATE TABLE t1369.psu (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL,
  unit_kind text NOT NULL CHECK (unit_kind IN ('bundle', 'piece', 'weight')),
  label_ar text
);

CREATE UNIQUE INDEX psu_bundle_piece ON t1369.psu (product_id, unit_kind)
  WHERE unit_kind IN ('bundle', 'piece') AND label_ar IS NULL;

-- C1: the hole. A blank label is not NULL, so it is outside the index and does not collide.
INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
VALUES ('11111111-1111-1111-1111-111111111111', 'bundle', '');
INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
VALUES ('11111111-1111-1111-1111-111111111111', 'bundle', '   ');

SELECT is(
  (SELECT count(*) FROM t1369.psu
    WHERE product_id = '11111111-1111-1111-1111-111111111111' AND unit_kind = 'bundle'),
  2::bigint,
  'C1 before 1369: two blank-label bundle rows exist for one product - the index cannot see either'
);

-- C2: what the index does forbid, so the probe is not vacuous.
INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
VALUES ('22222222-2222-2222-2222-222222222222', 'bundle', NULL);

SELECT throws_ok(
  $$INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
    VALUES ('22222222-2222-2222-2222-222222222222', 'bundle', NULL)$$,
  '23505', NULL,
  'C2 before 1369: a second NULL-label bundle row for the same product is refused 23505'
);

-- C3: normalising two blank rows for ONE product collides - which is exactly why 1369 refuses
-- with the counts instead of merging live rows.
SELECT throws_ok(
  $$UPDATE t1369.psu SET label_ar = NULL WHERE label_ar IS NOT NULL AND btrim(label_ar) = ''$$,
  '23505', NULL,
  'C3 normalising two blank rows for one product collides 23505 - the case 1369 refuses'
);

-- C4: the clean case - one blank row, no unnamed sibling - normalises without complaint.
INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
VALUES ('33333333-3333-3333-3333-333333333333', 'bundle', '   ');

SELECT lives_ok(
  $$UPDATE t1369.psu SET label_ar = NULL
     WHERE product_id = '33333333-3333-3333-3333-333333333333'
       AND label_ar IS NOT NULL AND btrim(label_ar) = ''$$,
  'C4 a lone blank row normalises cleanly'
);

SELECT is(
  (SELECT count(*) FROM t1369.psu
    WHERE product_id = '33333333-3333-3333-3333-333333333333' AND label_ar IS NOT NULL),
  0::bigint,
  'C5 the normalised row carries no label at all'
);

-- C6: the CHECK closes the hole for new rows.
-- NOT VALID on purpose: the probe still holds the two blank rows C1 inserted, and that is the
-- live-table case 1369 is written for - normalise first, then validate. A validating ADD here
-- would fail on the very rows the test is about.
-- The predicate is the migration's own string, not btrim: btrim strips U+0020 only, so a tab or a
-- non-breaking space would pass it and sit outside the index exactly as '' did. C8 and C9 are the
-- cases that would have passed under the old predicate.
ALTER TABLE t1369.psu
  ADD CONSTRAINT psu_label_ar_check CHECK (label_ar IS NULL OR translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') <> '') NOT VALID;

SELECT throws_ok(
  $$INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
    VALUES ('33333333-3333-3333-3333-333333333333', 'bundle', '   ')$$,
  '23514', NULL,
  'C6 after the CHECK: a blank label is refused 23514'
);

SELECT throws_ok(
  $$INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
    VALUES ('33333333-3333-3333-3333-333333333333', 'bundle', '')$$,
  '23514', NULL,
  'C7 after the CHECK: an empty label is refused 23514'
);

-- C8/C9: the characters btrim does not strip. Under `btrim(label_ar) <> ''` both of these were
-- accepted, stayed non-NULL, and sat outside the unique index - the same hole as '' with a
-- different keystroke, and on an Arabic phone keyboard a non-breaking space is ordinary input.
SELECT throws_ok(
  $$INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
    VALUES ('33333333-3333-3333-3333-333333333333', 'bundle', E'\t')$$,
  '23514', NULL,
  'C8 after the CHECK: a tab-only label is refused 23514'
);

SELECT throws_ok(
  $$INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
    VALUES ('33333333-3333-3333-3333-333333333333', 'bundle', chr(160))$$,
  '23514', NULL,
  'C9 after the CHECK: a non-breaking-space-only label is refused 23514'
);

SELECT lives_ok(
  $$INSERT INTO t1369.psu (product_id, unit_kind, label_ar)
    VALUES ('33333333-3333-3333-3333-333333333333', 'bundle', 'ربطة كزبرة')$$,
  'C10 after the CHECK: a named bundle still inserts'
);

-- ── REAL TABLE: the state 1369 leaves behind ─────────────────────────
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_constraint c
     WHERE c.conrelid = 'public.product_selling_units'::regclass
       AND c.contype = 'c'
       AND c.conname = 'product_selling_units_label_ar_not_blank'
       AND pg_get_constraintdef(c.oid) ILIKE '%label_ar%'
       AND pg_get_constraintdef(c.oid) ILIKE '%chr(8239)%'
       AND c.convalidated),
  'R1 public.product_selling_units carries a validated label_ar CHECK named product_selling_units_label_ar_not_blank'
);

SELECT is(
  (SELECT count(*) FROM public.product_selling_units
    WHERE label_ar IS NOT NULL AND translate(label_ar, ' ' || chr(9) || chr(10) || chr(11) || chr(12) || chr(13) || chr(160) || chr(5760) || chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) || chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8239) || chr(8287) || chr(12288), '') = ''),
  0::bigint,
  'R2 no row on the real table carries a blank label'
);

SELECT is(
  (SELECT count(*) FROM (
     SELECT product_id, unit_kind
       FROM public.product_selling_units
      WHERE unit_kind IN ('bundle', 'piece') AND label_ar IS NULL
      GROUP BY product_id, unit_kind
     HAVING count(*) > 1) d),
  0::bigint,
  'R3 no product holds more than one unnamed bundle or piece row'
);

SELECT * FROM finish();

ROLLBACK;
