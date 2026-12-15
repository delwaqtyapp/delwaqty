-- 1389: create_topup_request refuses a NaN or infinite amount - re-cut of 1346 (PR #1787)
-- on master cd19c6d5, after 1380.
--
-- WHY THIS FILE WRITES NOTHING. 1346 carried 1266's NaN/Infinity predicate above the
-- production high-water by pinning the pre-1266 body (4069 / 1f92b330) and installing
-- 1266's body (4589 / 0a048a54) over it. Since then 1380 pinned that same 1266 body and
-- installed the composed body the chain now runs: 1266's predicate with 1380's customer
-- refusal in front of it (stripped 5433 / 264320b8), and 1380 is applied on production.
-- The predicate 1346 existed to deliver is therefore already delivered, on the chain and
-- on production, by the file that built on it. What remains undelivered is the proof that
-- it stays delivered: a later whole-body install of create_topup_request that dropped the
-- predicate would pass every check that does not read this body. This file is that read.
-- It pins the composed body by digest, certifies the predicate and the customer refusal
-- together with the closed table door 1380 left, and refuses - loudly, with the measured
-- length and md5 - every other state, including the two bodies 1346 used to accept.
--
-- THE STATES, AND WHY EACH NON-GREEN ONE REFUSES INSTEAD OF BEING REPAIRED HERE.
--   * The 1380 body (5433 / 264320b8): certified; nothing is written. This is the only
--     state the chain can reach, because 1380 requires 1266 and this file requires 1380.
--   * The 1266 body alone (4589 / 0a048a54): the predicate is present but the customer
--     door is open. Installing 1266's body here would be a no-op wearing a delivery's
--     clothes, and installing 1380's body here would duplicate 1380 under a second
--     number. Refused: apply 1380, whose dependency already orders it first.
--   * The pre-1266 body (4069 / 1f92b330): neither file has run, so the chain order this
--     file declares is broken. Refused rather than patched, because a database in this
--     state is missing more than a predicate and the missing pieces are 1266's and 1380's
--     to deliver, in order.
--   * A body carrying both the predicate and the one-line guard, or any other body:
--     refused with its measured digest. A drifted money body is read by a person, never
--     spliced by a carrier that cannot name what drifted.
--
-- WHAT IT DOES NOT DO: it changes no signature, grant, SECURITY DEFINER flag, search_path,
-- policy or table privilege. The table-door assertions repeat 1380's postcheck because the
-- state being certified is the composition, and a composition certified in halves is how
-- the direct-INSERT door stayed open behind a closed RPC once already.
--
-- The refusal order inside the body is 1380's and is certified as found: a customer is
-- refused TOPUP_DISABLED before the amount is read, so a customer NaN answers
-- TOPUP_DISABLED, and a payer NaN answers INVALID_AMOUNT. The test pins both answers.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1389_create_topup_request_rejects_nan_and_infinity_rollback.sql
-- Depends on 1266 (the predicate this file certifies) and 1380 (the composed body it pins
-- and the table door it re-asserts).

SET LOCAL lock_timeout = '10s';

DO $carrier1389$
DECLARE
  v_src text;
  v_len int;
  v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1389: create_topup_request(numeric,text,text,text,text,text) is missing';
  END IF;

  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1389 pre-image: stripped length %, md5 %', v_len, v_md5;

  -- A body carrying both guards is a state neither 1266 nor 1380 can leave, whatever its
  -- digest says, so it is refused before the digest states are read.
  IF position('-Infinity' in v_src) > 0
     AND position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_src) > 0 THEN
    RAISE EXCEPTION '1389: the body carries both the NaN/Infinity predicate and the one-line guard, which is not a state 1266 or 1380 can leave. Read the body before trusting it';
  END IF;

  IF v_len = 5433 AND v_md5 = '264320b83d43883e076994aa66985be1' THEN
    RAISE NOTICE '1389: create_topup_request is the composed 1380 body (1266 predicate + TOPUP_DISABLED). Certified; this carrier installs nothing.';
    RETURN;
  END IF;

  IF v_len = 4589 AND v_md5 = '0a048a545c7ef0b2547711941024eec5' THEN
    RAISE EXCEPTION '1389: create_topup_request is the 1266 body without 1380''s customer refusal - the predicate is present and the customer door is open. This carrier certifies the composed body only; apply 1380 first (it is this file''s declared dependency). Nothing has been changed';
  END IF;

  IF length(v_src) BETWEEN 4069 AND 4071 AND v_md5 = '1f92b3307d4ac0e5b7191a9b091e6285' THEN
    RAISE EXCEPTION '1389: create_topup_request is the pre-1266 body (4069 / 1f92b330) - neither 1266 nor 1380 has run here, so the chain order this file declares is broken. Apply 1266 then 1380; this carrier repairs neither. Nothing has been changed';
  END IF;

  RAISE EXCEPTION '1389: create_topup_request is not a body this carrier can certify (live stripped length %, md5 %; the composed body is 5433 / 264320b83d43883e076994aa66985be1) - re-pin after reading the difference', v_len, v_md5;
END
$carrier1389$;

DO $post$
DECLARE
  v_prosrc text;
  v_secdef boolean;
  v_cfg    text[];
  v_pol    text;
  v_n      int;
BEGIN
  SELECT p.prosrc, p.prosecdef, p.proconfig
    INTO v_prosrc, v_secdef, v_cfg
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1389: the function is gone after the carrier ran';
  END IF;

  -- The digest first: it names the exact body being certified, so a token that happens
  -- to be present in some other body certifies nothing.
  IF length(rtrim(v_prosrc, E'\n')) <> 5433
     OR md5(rtrim(v_prosrc, E'\n')) <> '264320b83d43883e076994aa66985be1' THEN
    RAISE EXCEPTION '1389 postcheck: the certified body is stripped length %, md5 %, not the composed 1380 body 5433 / 264320b83d43883e076994aa66985be1',
      length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n'));
  END IF;
  RAISE NOTICE '1389 post-image: stripped length %, md5 % (raw prosrc length %)',
    length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n')), length(v_prosrc);

  IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '1389: the one-line guard is in the body - NaN and both infinities pass it';
  END IF;
  IF position('NaN' in v_prosrc) = 0 OR position('-Infinity' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1389: the NaN/Infinity predicate is not in the body';
  END IF;
  IF position('TOPUP_DISABLED' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1389: the 1380 customer refusal is not in the body';
  END IF;
  IF NOT v_secdef THEN
    RAISE EXCEPTION '1389: create_topup_request lost SECURITY DEFINER';
  END IF;
  IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE c LIKE 'search_path=%') THEN
    RAISE EXCEPTION '1389: create_topup_request lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_topup_request(numeric,text,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1389: authenticated lost EXECUTE - this file changes no grant';
  END IF;

  -- The table door, re-asserted as 1380 left it: the RPC guards are the creation
  -- contract only while no direct row can bypass them.
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NOT NULL THEN
    RAISE EXCEPTION '1389 postcheck: topup_owner_insert is back on topup_requests: % - a direct row bypasses the predicate this file certifies', v_pol;
  END IF;
  SELECT count(*) INTO v_n FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('INSERT','UPDATE','ALL')
     AND roles && ARRAY['authenticated','anon','public']::name[];
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1389 postcheck: % permissive write policy(ies) for authenticated/anon/public on topup_requests - a direct door survives', v_n;
  END IF;
  IF has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '1389 postcheck: authenticated holds INSERT on topup_requests';
  END IF;
  IF has_table_privilege('anon', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '1389 postcheck: anon holds INSERT on topup_requests';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
              WHERE c.oid = 'public.topup_requests'::regclass
                AND a.grantee = 0 AND a.privilege_type = 'INSERT') THEN
    RAISE EXCEPTION '1389 postcheck: PUBLIC holds INSERT on topup_requests';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.topup_requests'::regclass) THEN
    RAISE EXCEPTION '1389 postcheck: row-level security is off on topup_requests';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'topup_requests'
                    AND policyname = 'topup_admin_region_select' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '1389 postcheck: the admin SELECT policy topup_admin_region_select is gone - this file changes no read';
  END IF;
  RAISE NOTICE '1389: create_topup_request refuses NULL, NaN, +Infinity, -Infinity and <= 0 with INVALID_AMOUNT behind the TOPUP_DISABLED customer refusal; direct inserts on topup_requests stay closed';
END
$post$;
