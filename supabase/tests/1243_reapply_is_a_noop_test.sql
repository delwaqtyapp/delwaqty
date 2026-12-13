-- 1243 re-applied must be a no-op, not a raise.
--
-- 1243 re-creates products_stock_accounting, so it carries a pre-image guard that pins the
-- body it is replacing by md5 and length, plus a skip branch for "the installed body is
-- already this file's body". That skip branch only runs on a database where 1243 has already
-- applied - which no fresh chain ever is. It shipped once pinned to the PREVIOUS body and
-- nothing noticed, because every run in CI was a first run. This test is the second run.
--
-- It proves the pin without repeating the constant: the guard does not raise, the accountant
-- is not rewritten, and therefore the md5/length in the file is the body's own. A stale pin
-- fails here, because the guard's other branch raises when the live body carries this file's
-- derivation but is not this file's body.
BEGIN;

CREATE TEMP TABLE zz1135_before ON COMMIT DROP AS
SELECT md5(prosrc) AS m, length(prosrc) AS n
  FROM pg_proc WHERE oid = to_regprocedure('public.products_stock_accounting()');

\i supabase/migrations/1243_pos_stock_availability_expiry_and_scope.sql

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
  ASSERT v_after.m = v_before.m AND v_after.n = v_before.n,
    format('1215: re-applying the file rewrote the accountant (%s/%s became %s/%s), so the pre-image guard did not recognise its own body',
           v_before.m, v_before.n, v_after.m, v_after.n);
END $$;

ROLLBACK;
