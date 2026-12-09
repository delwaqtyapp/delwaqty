-- 1265: authenticated and anon must not EXECUTE public.wallet_topup.
--
-- THE HOLE. public.wallet_topup(p_amount numeric, p_method text, p_reference text,
-- p_idempotency_key text) is SECURITY DEFINER and credits the CALLER's own wallet
-- (auth.uid()) with p_amount, with no payment reference, no gateway check and no
-- role test (601_admin_money_fixes.sql:752-830). The only guard on the amount is
-- `IF p_amount IS NULL OR p_amount <= 0` (601:776-778). An authenticated caller who
-- can EXECUTE it credits their own wallet with any positive amount by POSTing
-- /rest/v1/rpc/wallet_topup. The second overload,
-- wallet_topup(uuid, numeric, text, text, uuid), takes the target user id as a
-- parameter and is granted to authenticated too.
--
-- THE DECISION THAT NEVER REACHED THE TREE. supabase/migrations_archive/
-- 130_revoke_wallet_topup_from_clients.sql revokes EXECUTE on both overloads from
-- anon and authenticated, one statement each. It sits in the archive, so it was
-- written and applied at some point. But 000_baseline.sql - generated from live prod
-- catalogs on 2026-11-21T21:23:44Z - still carries
--   GRANT EXECUTE ON FUNCTION public.wallet_topup(...) TO authenticated;
-- for BOTH overloads (000_baseline.sql:24909 and :24912). The prod snapshot is the
-- live state, and 130's revoke is not in it. The revoke is put back here, in the
-- tree, where a baseline regenerate has to show it as a diff.
--
-- WHAT THIS DOES NOT DO. It changes no function body. The amount guard is the
-- neighbouring fix for create_topup_request (NaN and Infinity), and it stays
-- necessary after the customer screen is switched off: a crafted call does not need
-- a screen.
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
