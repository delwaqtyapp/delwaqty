-- 1349 on both worlds: the chain it was written into, and production's shape.
--
-- The carrier has to be correct twice. On a fresh chain 1190 already built the table, so every
-- statement in 1349 has to be a no-op; on production 1190 never ran, so the same statements have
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
BEGIN
  ASSERT to_regclass('public.cashier_refusal_clearing') IS NOT NULL,
    '1349: the table is not installed after the chain';
  SELECT count(*) INTO v_rows FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale';
  ASSERT v_rows = 13,
    format('1349: expected 13 seeded codes, found %s', v_rows);
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.cashier_refusal_clearing'::regclass),
    '1349: row level security is off, so the grants below it decide nothing';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='public'
                  AND tablename='cashier_refusal_clearing' AND policyname='cashier_refusal_clearing_read'),
    '1349: the read policy is missing';
  SELECT string_agg(DISTINCT clears_with_rpc, ', ') INTO v_bad
    FROM public.cashier_refusal_clearing c
   WHERE c.clears_with_rpc IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.proname = c.clears_with_rpc);
  ASSERT v_bad IS NULL,
    format('1349: the seed names clearing functions that do not exist: %s', v_bad);
  -- The two rows that say NOT CLEARABLE have to be the two that say it, and they have to say it
  -- rather than name a function: a row that reads as clearable and is not is the defect.
  ASSERT (SELECT count(*) FROM public.cashier_refusal_clearing
           WHERE clears_with LIKE 'NOT CLEARABLE%' AND clears_with_rpc IS NULL) = 2,
    '1349: the NOT CLEARABLE rows are not the two rows 1140 wrote';
END $$;

-- ── world 2: production's shape, where the table was never created ──────────
DROP TABLE public.cashier_refusal_clearing;

DO $$
BEGIN
  ASSERT to_regclass('public.cashier_refusal_clearing') IS NULL,
    '1349: the table survived the drop, so the production half of this test proves nothing';
END $$;

\i supabase/migrations/1349_cashier_refusal_clearing.sql

DO $$
DECLARE
  v_rows int;
BEGIN
  ASSERT to_regclass('public.cashier_refusal_clearing') IS NOT NULL,
    '1349: the carrier did not recreate the table on a database that never had it - the production path is the one that matters';
  SELECT count(*) INTO v_rows FROM public.cashier_refusal_clearing WHERE entry = 'pos_create_sale';
  ASSERT v_rows = 13,
    format('1349: the carrier recreated the table with %s rows, not 13', v_rows);
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.cashier_refusal_clearing'::regclass),
    '1349: the carrier recreated the table without row level security';
END $$;

-- ── and the third run, which has to change nothing ──────────────────────────
CREATE TEMP TABLE zz1349_before ON COMMIT DROP AS
SELECT code, entry, clears_with, clears_with_rpc, note FROM public.cashier_refusal_clearing;

\i supabase/migrations/1349_cashier_refusal_clearing.sql

DO $$
DECLARE
  v_diff int;
BEGIN
  SELECT count(*) INTO v_diff
    FROM (SELECT * FROM zz1349_before EXCEPT SELECT code, entry, clears_with, clears_with_rpc, note
            FROM public.cashier_refusal_clearing) d;
  ASSERT v_diff = 0,
    format('1349: re-applying the carrier changed %s row(s); it is not idempotent', v_diff);
END $$;

ROLLBACK;
