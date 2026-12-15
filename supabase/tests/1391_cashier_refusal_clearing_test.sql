-- 1391 on both worlds: the chain it was written into, and production's shape.
--
-- The carrier has to be correct twice. On a fresh chain 1190 already built the table, so every
-- statement in 1391 has to be a no-op; on production 1190 never ran, so the same statements have
-- to do the work. A test that only ever sees the first world proves the no-op and nothing else -
-- the defect 1243's re-apply test was written for, one layer down.
--
-- So this file runs both. The first block reads the chain's own end state. The second drops the
-- table to make this transaction look like production, re-runs the carrier with \i, and asserts it
-- came back whole; then runs it a third time and asserts nothing moved. All of it is inside one
-- transaction that rolls back, so the chain is untouched afterwards.
BEGIN;

-- ── world 1: the fresh chain ────────────────────────────────────────────────
DO $$
DECLARE
  v_rows int;
  v_bad  text;
  v_src  text;
BEGIN
  ASSERT to_regclass('public.cashier_refusal_clearing') IS NOT NULL,
    '1391: the table is not installed after the chain';
  SELECT count(*) INTO v_rows FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale';
  ASSERT v_rows = 15,
    format('1391: expected 15 seeded codes, found %s', v_rows);
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.cashier_refusal_clearing'::regclass),
    '1391: row level security is off, so the grants below it decide nothing';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public'
                  AND tablename='cashier_refusal_clearing' AND policyname='cashier_refusal_clearing_read'),
    '1391: the read policy is missing';
  SELECT string_agg(DISTINCT clears_with_rpc, ', ') INTO v_bad
    FROM public.cashier_refusal_clearing c
   WHERE c.clears_with_rpc IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = c.clears_with_rpc);
  ASSERT v_bad IS NULL,
    format('1391: the seed names clearing functions that do not exist: %s', v_bad);
  -- The two rows that say NOT CLEARABLE have to be the two that say it, and they have to say it
  -- rather than name a function: a row that reads as clearable and is not is the defect.
  ASSERT (SELECT count(*) FROM public.cashier_refusal_clearing
           WHERE clears_with LIKE 'NOT CLEARABLE%' AND clears_with_rpc IS NULL) = 2,
    '1391: the NOT CLEARABLE rows are not the two rows 1140 wrote';
  -- Both directions against the live body: a seeded code the body cannot raise is a stale
  -- row, and a raised literal with no row is the silence this re-cut exists to close.
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)');
  SELECT string_agg(distinct c.code, ', ') INTO v_bad
    FROM public.cashier_refusal_clearing c
   WHERE c.entry = 'pos_create_sale' AND position(c.code in v_src) = 0;
  ASSERT v_bad IS NULL,
    format('1391: row(s) name a code pos_create_sale cannot raise: %s', v_bad);
  SELECT string_agg(distinct m[1], ', ') INTO v_bad
    FROM regexp_matches(v_src, 'RAISE EXCEPTION ''([A-Z][A-Z0-9_]*)''', 'g') m
   WHERE m[1] NOT IN (SELECT code FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale');
  ASSERT v_bad IS NULL,
    format('1391: pos_create_sale raises code(s) with no clearing row: %s', v_bad);
END $$;

-- ── world 2: production's shape, where the table was never created ──────────
DROP TABLE public.cashier_refusal_clearing;

DO $$
BEGIN
  ASSERT to_regclass('public.cashier_refusal_clearing') IS NULL,
    '1391: the table survived the drop, so the production half of this test proves nothing';
END $$;

\i supabase/migrations/1391_cashier_refusal_clearing.sql

DO $$
DECLARE
  v_rows int;
BEGIN
  ASSERT to_regclass('public.cashier_refusal_clearing') IS NOT NULL,
    '1391: the carrier did not recreate the table on a database that never had it - the production path is the one that matters';
  SELECT count(*) INTO v_rows FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale';
  ASSERT v_rows = 15,
    format('1391: the carrier recreated the table with %s rows, not 15', v_rows);
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.cashier_refusal_clearing'::regclass),
    '1391: the carrier recreated the table without row level security';
END $$;

-- ── world 3 (red): a raised code with its row deleted ───────────────────────
-- The failure this re-cut's postcheck direction exists to catch, built by hand: delete the
-- PHARMACY_LICENSE_REQUIRED row and prove the body-to-seed read names it (red), then run
-- the carrier and prove the row is back (green). A postcheck that only ever sees a whole
-- table proves nothing about the direction that went stale.
DELETE FROM public.cashier_refusal_clearing
 WHERE code = 'PHARMACY_LICENSE_REQUIRED' AND entry = 'pos_create_sale';

DO $$
DECLARE
  v_src text;
  v_bad text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)');
  SELECT string_agg(distinct m[1], ', ') INTO v_bad
    FROM regexp_matches(v_src, 'RAISE EXCEPTION ''([A-Z][A-Z0-9_]*)''', 'g') m
   WHERE m[1] NOT IN (SELECT code FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale');
  ASSERT v_bad = 'PHARMACY_LICENSE_REQUIRED',
    format('1391: the red state did not read as red - the body-to-seed read found %s, so this test cannot prove the carrier heals it', coalesce(v_bad, '(nothing)'));
  RAISE NOTICE '1391: red proven - pos_create_sale raises PHARMACY_LICENSE_REQUIRED with no clearing row';
END $$;

\i supabase/migrations/1391_cashier_refusal_clearing.sql

DO $$
DECLARE
  v_rows int;
BEGIN
  SELECT count(*) INTO v_rows FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale';
  ASSERT v_rows = 15,
    format('1391: the carrier left %s rows after the red state, not 15 - the deleted pharmacy row was not restored', v_rows);
  ASSERT EXISTS (SELECT 1 FROM public.cashier_refusal_clearing
                  WHERE code = 'PHARMACY_LICENSE_REQUIRED' AND entry = 'pos_create_sale'),
    '1391: PHARMACY_LICENSE_REQUIRED is still missing after the carrier';
END $$;

-- ── and the third run, which has to change nothing ──────────────────────────
CREATE TEMP TABLE zz1391_before ON COMMIT DROP AS
SELECT code, entry, clears_with, clears_with_rpc, note FROM public.cashier_refusal_clearing;

\i supabase/migrations/1391_cashier_refusal_clearing.sql

DO $$
DECLARE
  v_diff int;
BEGIN
  SELECT count(*) INTO v_diff
    FROM (SELECT * FROM zz1391_before EXCEPT SELECT code, entry, clears_with, clears_with_rpc, note
            FROM public.cashier_refusal_clearing) d;
  ASSERT v_diff = 0,
    format('1391: re-applying the carrier changed %s row(s); it is not idempotent', v_diff);
END $$;

ROLLBACK;
