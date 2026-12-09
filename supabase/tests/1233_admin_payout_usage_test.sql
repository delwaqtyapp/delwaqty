-- 1233_admin_payout_usage_test.sql
--
-- Run after the migration is applied. Synthetic fixtures, rolled back.
--
-- THIS FILE RUNS IN CI. The pgtap-rls job, step "Run every SQL test under
-- supabase/tests", discovers every .sql file under this directory because it
-- exists - there is no list to register it in - and runs it against a throwaway
-- local Supabase with PGOPTIONS="-c plpgsql.check_asserts=on" and psql -v
-- ON_ERROR_STOP=1, so an ASSERT that fires fails the job. It is not named in the
-- step's exclusion table, and the job's own guard enumerates tests from
-- `git ls-files -- supabase/tests`, so a file that runs nowhere fails the job.
--
-- "DISPOSABLE DATABASE ONLY" means only that: it writes fixtures and rolls them
-- back, so it is safe on a database you can throw away and never on production.
-- To run it by hand:
--   PGOPTIONS="-c plpgsql.check_asserts=on" psql "$DB" -v ON_ERROR_STOP=1 \
--     -f supabase/tests/1233_admin_payout_usage_test.sql
--
-- NUMBER IS PROVISIONAL. 1233 is a local handle; this file is re-cut with the
-- migration above the registry's high-water at merge (master top 1207 on 2026-12-09).
--
-- What this file proves:
--   A. the function is the same signature and the grants are unchanged - 1233
--      replaces a body, it does not widen the surface;
--   B. every row the admin list returns carries used_today, daily_limit,
--      remaining_today and per_request_limit;
--   C. used_today is 1023's own measure and not a second definition of it: it
--      equals _payout_daily_used(merchant_id) for the same merchant, which counts
--      today's approvals by reviewed_at plus today's pending requests by
--      created_at;
--   D. remaining_today is GREATEST(daily_limit - used_today, 0), the arithmetic
--      1023 puts in its own refusal payload - so the list and the refusal cannot
--      disagree;
--   E. a merchant with nothing committed today reads 0 used and the full ceiling
--      remaining, and the two limit figures are 1023's, read from the functions
--      rather than copied into this file;
--   F. the list changes nothing: no amount, no status, no new row.
--
-- Every fixture is inserted inside this file's transaction and the file ends in
-- ROLLBACK, so a failing run leaves nothing behind.

BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE TEMP TABLE t1233 AS
SELECT gen_random_uuid() AS owner_id,
       gen_random_uuid() AS m1,
       gen_random_uuid() AS m2;
GRANT SELECT ON t1233 TO PUBLIC;

INSERT INTO auth.users(id, email)
SELECT owner_id, 'zz1233-owner@example.invalid' FROM t1233;
UPDATE public.users SET role='owner', user_type='owner', account_status='active'
 WHERE id = (SELECT owner_id FROM t1233);

INSERT INTO public.merchants(id, owner_user_id, name, status)
SELECT m1, owner_id, 'zz1233 merchant one', 'active' FROM t1233 UNION ALL
SELECT m2, owner_id, 'zz1233 merchant two', 'active' FROM t1233;

-- m1 has 1500 committed today: 1000 pending (counted by created_at) and 500
-- approved (counted by reviewed_at). m2 has nothing today.
INSERT INTO public.merchant_payout_requests(merchant_id, amount, status, requested_by, reviewed_by, reviewed_at)
SELECT m1, 1000, 'pending',  owner_id, NULL,     NULL::timestamptz FROM t1233 UNION ALL
SELECT m1, 500,  'approved', owner_id, owner_id, now()             FROM t1233;

-- The independent figures, computed once as postgres and frozen: the two limit
-- functions and _payout_daily_used are revoked from clients, so the test reads
-- them here and the RPC is then compared against these numbers rather than
-- against numbers copied into this file.
CREATE TEMP TABLE t1233_expected AS
SELECT (SELECT public._payout_daily_used(m1) FROM t1233) AS m1_used,
       (SELECT public._payout_daily_used(m2) FROM t1233) AS m2_used,
       public._payout_daily_limit()   AS day_limit,
       public._payout_request_limit() AS req_limit;
GRANT SELECT ON t1233_expected TO PUBLIC;

CREATE TEMP TABLE t1233_before AS
SELECT id, amount, status FROM public.merchant_payout_requests
 WHERE merchant_id IN (SELECT m1 FROM t1233 UNION ALL SELECT m2 FROM t1233);
GRANT SELECT ON t1233_before TO PUBLIC;

-- A: existence and grants, unchanged by 1233.
DO $t$
BEGIN
  ASSERT to_regprocedure('public.admin_list_payout_requests(text,integer)') IS NOT NULL,
    'A: function missing';
  ASSERT NOT has_function_privilege('anon', 'public.admin_list_payout_requests(text,integer)', 'EXECUTE'),
    'A: anon can execute';
  ASSERT has_function_privilege('authenticated', 'public.admin_list_payout_requests(text,integer)', 'EXECUTE'),
    'A: authenticated cannot execute';
END $t$;

SET LOCAL ROLE authenticated;

-- B: the list answers, every row carries the four fields, and the figures are
--    1023's for that merchant. E is folded in here: m2 is the untouched merchant.
DO $t$
DECLARE t record; x record; v jsonb; v_rows jsonb;
BEGIN
  SELECT * INTO t FROM t1233;
  SELECT * INTO x FROM t1233_expected;
  PERFORM pg_temp.as_user(t.owner_id);

  ASSERT x.m1_used = 1500,
    'fixture: _payout_daily_used(m1) reads ' || x.m1_used || ', expected 1500 (1000 pending today + 500 approved today)';

  v := public.admin_list_payout_requests('all', 50);
  ASSERT (v->>'ok')::boolean,
    'B: the owner could not list payout requests (' || coalesce(v->>'code', 'no code') || ')';
  v_rows := v->'requests';
  ASSERT jsonb_array_length(v_rows) >= 2,
    'B: ' || jsonb_array_length(v_rows) || ' rows returned, expected at least 2';

  ASSERT NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_rows) e
     WHERE NOT (e ? 'used_today' AND e ? 'daily_limit'
                AND e ? 'remaining_today' AND e ? 'per_request_limit')),
    'B: a row is missing one of used_today, daily_limit, remaining_today, per_request_limit';

  ASSERT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_rows) e
     WHERE (e->>'merchant_id')::uuid = t.m1
       AND (e->>'used_today')::numeric = x.m1_used
       AND (e->>'daily_limit')::numeric = x.day_limit
       AND (e->>'remaining_today')::numeric = GREATEST(x.day_limit - x.m1_used, 0)
       AND (e->>'per_request_limit')::numeric = x.req_limit),
    'B: the merchant with 1500 committed today does not read 1500 used of ' || x.day_limit;

  ASSERT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_rows) e
     WHERE (e->>'merchant_id')::uuid = t.m2
       AND (e->>'used_today')::numeric = 0
       AND (e->>'remaining_today')::numeric = x.day_limit
       AND (e->>'daily_limit')::numeric = x.day_limit),
    'B: a merchant with nothing committed today does not read 0 used and the full ceiling remaining';
END $t$;

-- C: the same call again, so the figures are stable rather than order-dependent.
DO $t$
DECLARE t record; x record; v jsonb;
BEGIN
  SELECT * INTO t FROM t1233;
  SELECT * INTO x FROM t1233_expected;
  PERFORM pg_temp.as_user(t.owner_id);
  v := public.admin_list_payout_requests('all', 50);
  ASSERT (v->>'ok')::boolean, 'C: the second call did not answer';
  ASSERT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v->'requests') e
     WHERE (e->>'merchant_id')::uuid = t.m1
       AND (e->>'used_today')::numeric = x.m1_used),
    'C: used_today changed between two calls with no write in between';
END $t$;

RESET ROLE;

-- F: the list is a read. No amount, no status and no row changed.
DO $t$
DECLARE v_diff int; v_rows int;
BEGIN
  SELECT count(*) INTO v_diff
    FROM public.merchant_payout_requests r
    JOIN t1233_before b ON b.id = r.id
   WHERE r.amount IS DISTINCT FROM b.amount OR r.status IS DISTINCT FROM b.status;
  ASSERT v_diff = 0, 'F: the list changed ' || v_diff || ' request row(s)';

  SELECT count(*) INTO v_rows FROM public.merchant_payout_requests
   WHERE merchant_id IN (SELECT m1 FROM t1233 UNION ALL SELECT m2 FROM t1233);
  ASSERT v_rows = (SELECT count(*) FROM t1233_before),
    'F: the list added or removed a request row (' || v_rows || ' now, '
      || (SELECT count(*) FROM t1233_before) || ' before)';
END $t$;

ROLLBACK;
