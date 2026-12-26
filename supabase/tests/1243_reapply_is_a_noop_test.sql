-- 1243 re-applied after 1423 must refuse, not rewrite the accountant.
--
-- 1243 re-creates products_stock_accounting, so it carries a pre-image guard that pins the
-- body it is replacing by md5 and length, plus a skip branch for "the installed body is
-- already this file's body". While 1243's body was the live one, re-applying it was a
-- no-op and this test was that second run. 1423 then rewrote the accountant's three
-- round(...)::int into round(..., 3), so the live body is 1423's
-- (79dd9f5745f079013732962d532f0115 / 7479, which is 1243's 51d579c5... / 7485 with
-- those three replacements) and the guard's other branch is the one that must run:
-- the body carries 1243's derivation but is not 1243's body, so re-applying the file
-- raises and the accountant keeps the fraction.
--
-- The re-apply runs behind a savepoint with ON_ERROR_STOP off, because the refusal is
-- the expected outcome and psql must survive it to read the body back. What proves the
-- refusal, rather than a silent skip, is that the accountant is byte-identical
-- afterwards: had the guard skipped, the CREATE OR REPLACE below it would have put
-- 1243's integer rounding back and the md5 would have moved.
BEGIN;

CREATE TEMP TABLE zz1135_before ON COMMIT DROP AS
SELECT md5(prosrc) AS m, length(prosrc) AS n
  FROM pg_proc WHERE oid = to_regprocedure('public.products_stock_accounting()');

SAVEPOINT zz1243_reapply;
\set ON_ERROR_STOP off
\i supabase/migrations/1243_pos_stock_availability_expiry_and_scope.sql
\set ON_ERROR_STOP on
ROLLBACK TO SAVEPOINT zz1243_reapply;

DO $$
DECLARE
  v_before record;
  v_after  record;
BEGIN
  SELECT * INTO v_before FROM zz1135_before;
  SELECT md5(prosrc) AS m, length(prosrc) AS n INTO v_after
    FROM pg_proc WHERE oid = to_regprocedure('public.products_stock_accounting()');
  ASSERT v_before.m IS NOT NULL,
    '1215: products_stock_accounting is not installed, so this test proves nothing';
  ASSERT v_before.m = '79dd9f5745f079013732962d532f0115' AND v_before.n = 7479,
    format('1423: the live accountant is %s/%s, not the fractional body 1423 left (79dd9f57.../7479)',
           v_before.m, v_before.n);
  ASSERT v_after.m = v_before.m AND v_after.n = v_before.n,
    format('1215: re-applying 1243 rewrote the accountant (%s/%s became %s/%s), so its guard did not refuse the body 1423 left',
           v_before.m, v_before.n, v_after.m, v_after.n);
END $$;

ROLLBACK;
