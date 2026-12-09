-- 1265: authenticated and anon must not EXECUTE public.wallet_topup.
--
-- WHAT THE HOLE WAS. public.wallet_topup(p_amount numeric, p_method text, p_reference
-- text, p_idempotency_key text) is SECURITY DEFINER and credits the CALLER's own wallet
-- (auth.uid()) with p_amount, with no payment reference, no gateway check and no role
-- test (601_admin_money_fixes.sql:752-830). The only guard on the amount is
-- `IF p_amount IS NULL OR p_amount <= 0` (601:776-778). While authenticated held
-- EXECUTE, a caller could credit their own wallet with any positive amount by POSTing
-- /rest/v1/rpc/wallet_topup. The second overload, wallet_topup(uuid, numeric, text,
-- text, uuid), takes the target user id as a parameter and was granted to
-- authenticated too.
--
-- 218 ALREADY CLOSED THE TREE, ON 2026-11-22. supabase/migrations/
-- 218_rpc_grant_lockdown.sql (committed 2026-11-22 00:19 +0200) loops over pg_proc for
-- proname 'wallet_topup' and issues REVOKE EXECUTE ON FUNCTION <sig> FROM public, anon,
-- authenticated for every signature it finds, then revokes EXECUTE on functions created
-- by the postgres role from PUBLIC as a default. Nothing later undoes it: there is no
-- DROP FUNCTION on either wallet_topup overload anywhere in supabase/migrations, and the
-- later redefinitions at 410, 558 and 601 are CREATE OR REPLACE, which preserves a
-- function's ACL.
--
-- SO THIS FILE IS AN EXPLICIT RESTATEMENT WITH A GUARD, NOT THE FIX, AND THE HEADER SAYS
-- SO. An earlier version of this header claimed the revoke was being put back here, in
-- the tree. That was wrong, and the error is worth recording, because the next reader
-- will make it too: 000_baseline.sql is a snapshot of live prod catalogs taken
-- 2026-11-21T21:23:44Z, BEFORE 218, so it still carries
--   GRANT EXECUTE ON FUNCTION public.wallet_topup(...) TO authenticated;
-- at 24909 (4-arg) and 24912 (5-arg). Reading the baseline as the live state is what
-- produced the false claim. The baseline is a point-in-time image, not the current ACL;
-- 218 lands after it and revokes what it grants.
--
-- WHAT THE RESTATEMENT IS WORTH. 218 revokes by function name inside a DO loop, which is
-- broader than this file and stays correct for a third overload. What it does not close
-- is the default: its ALTER DEFAULT PRIVILEGES is FOR ROLE postgres only, while
-- 000_baseline.sql:25377-25378 leaves EXECUTE on functions created by supabase_admin
-- granted to anon and authenticated. A wallet_topup created by supabase_admin, or a new
-- overload created after the last 218 run, is open again. This file therefore names its
-- two signatures, revokes, and then asserts the four facts that matter on each:
-- authenticated and anon hold no EXECUTE, and postgres and service_role still do. It
-- raises instead of reporting success, so a database where the door reopens is red
-- rather than quiet. Its companion test
-- (supabase/tests/1265_wallet_topup_execute_revoke_test.sql, section D) opens the door on
-- purpose, re-runs this file, and asserts that it shuts - without that arm the test would
-- pass on a database where 218 already closed the door, and would keep passing with this
-- file deleted.
--
-- WHAT THIS DOES NOT DO. It changes no function body, so neither body's md5 moves. The
-- amount guard is the neighbouring fix for create_topup_request (NaN and Infinity), and
-- it stays necessary after the customer screen is switched off: a crafted call does not
-- need a screen.
--
-- SAFETY FOR ANYTHING THAT STILL CALLS IT. Checked before writing this file:
--   - no app call site: `rg wallet_topup lib/` returns nothing;
--   - the only callers in the tree are supabase/tests and supabase/rollback files,
--     which run as postgres or service_role;
--   - no other function body calls wallet_topup.
-- postgres and service_role keep EXECUTE. The postcheck proves both halves, because
-- a revoke that takes out the owner or the service path is the same defect pointing
-- the other way.
--
-- Idempotent: a second run finds the privilege already gone and only reports it.
--
-- NUMBER. 1265. High-water among files on master is 1260; open PRs hold 1262
-- (#1387), 1263 (#1391) and 1264 (#1393). 1265 is the first free number above them
-- and no open PR's file list carries it.

SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_sig  text;
  v_acl  text;
  v_sigs text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE '1265: % absent here, skipped', v_sig;
      CONTINUE;
    END IF;

    SELECT COALESCE(array_to_string(p.proacl, ' | '), 'NULL (owner defaults)')
      INTO v_acl
      FROM pg_proc p
     WHERE p.oid = v_sig::regprocedure;
    RAISE NOTICE '1265 pre-image %: %', v_sig, v_acl;

    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM authenticated, anon', v_sig);

    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1265: authenticated still has EXECUTE on %', v_sig;
    END IF;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1265: anon still has EXECUTE on %', v_sig;
    END IF;
    IF NOT has_function_privilege('service_role', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1265: service_role lost EXECUTE on % - the revoke was too wide', v_sig;
    END IF;
    IF NOT has_function_privilege('postgres', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1265: postgres lost EXECUTE on % - the revoke was too wide', v_sig;
    END IF;

    SELECT COALESCE(array_to_string(p.proacl, ' | '), 'NULL (owner defaults)')
      INTO v_acl
      FROM pg_proc p
     WHERE p.oid = v_sig::regprocedure;
    RAISE NOTICE '1265 post-image %: %', v_sig, v_acl;
  END LOOP;

  RAISE NOTICE '1265: wallet_topup is not executable by authenticated or anon; postgres and service_role keep it';
END
$do$;
