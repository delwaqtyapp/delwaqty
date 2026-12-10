-- Test for 1265. Written to run after the migration, as postgres.
--
--   A  the static ACL, both overloads: authenticated has no EXECUTE; postgres and
--      service_role keep it. Both halves, because a revoke that takes the owner or
--      the service path with it is a different bug wearing a fix's clothes.
--   B  the behaviour, not the catalogue: as the authenticated role, a call to each
--      overload is refused with insufficient_privilege; as service_role the same
--      call reaches the function body. The privilege check is the thing being
--      proved, so it is exercised rather than inferred from proacl.
--      The service_role arm asserts "not 42501", not "succeeds": wallet_topup
--      needs auth.uid(), so under service_role the body raises 'Not authenticated'.
--      Reaching that error is the proof that EXECUTE passed.
--   C  the functions are still there, SECURITY DEFINER, with search_path pinned.
--      This file only revokes a privilege; a test that passes because a body was
--      dropped would be measuring nothing. The body's md5 is deliberately not
--      pinned here: a later migration may legitimately change wallet_topup, and a
--      test that fails on every legitimate change gets deleted.
--   D  the revoke is what closes it. 218_rpc_grant_lockdown.sql already revoked
--      EXECUTE on both overloads in the tree on 2026-11-22, so a database built from
--      master arrives here closed and A and B would pass with 1265 deleted. D owns its
--      pre-state: it GRANTs EXECUTE back to authenticated on both overloads, proves the
--      grant took, re-runs the migration file itself, and asserts the refusal is back.
--      It runs inside a transaction that is rolled back, so the grant never outlives
--      this file.
--
-- Note on the anon arms: anon held no EXECUTE on either overload in the prod
-- snapshot (000_baseline.sql:25334-25335 revoke PUBLIC, and no anon grant). The
-- anon assertions state the target state; the arm that can fail today is the
-- authenticated one.
--
-- Written, not yet run: there is no PostgreSQL server in this environment. CI is
-- the first execution.

-- A: static ACL --------------------------------------------------------------
DO $a$
DECLARE
  v_bad  text[] := '{}';
  v_sig  text;
  v_sigs text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE 'A: % absent here, skipped', v_sig;
      CONTINUE;
    END IF;
    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('authenticated still has EXECUTE on ' || v_sig);
    END IF;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('anon still has EXECUTE on ' || v_sig);
    END IF;
    IF NOT has_function_privilege('service_role', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('service_role lost EXECUTE on ' || v_sig);
    END IF;
    IF NOT has_function_privilege('postgres', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('postgres lost EXECUTE on ' || v_sig);
    END IF;
  END LOOP;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'A: % ACL defect(s): %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE 'A: authenticated and anon have no EXECUTE on wallet_topup; postgres and service_role keep it';
END
$a$;

-- B: the behaviour, as the role itself ---------------------------------------
DO $b$
DECLARE
  v_state text;
BEGIN
  IF to_regprocedure('public.wallet_topup(numeric,text,text,text)') IS NULL THEN
    RAISE NOTICE 'B: public.wallet_topup absent here, skipped';
    RETURN;
  END IF;

  -- B1: authenticated is refused the 4-arg overload.
  BEGIN
    SET LOCAL ROLE authenticated;
    PERFORM public.wallet_topup(1, 'test');
    RESET ROLE;
    RAISE EXCEPTION 'B1: authenticated was NOT refused the 4-arg wallet_topup - the hole is open';
  EXCEPTION WHEN insufficient_privilege THEN
    RESET ROLE;
    RAISE NOTICE 'B1: authenticated refused the 4-arg overload';
  END;

  -- B2: authenticated is refused the 5-arg overload.
  BEGIN
    SET LOCAL ROLE authenticated;
    PERFORM public.wallet_topup('00000000-0000-0000-0000-000000000000'::uuid, 1, 'test');
    RESET ROLE;
    RAISE EXCEPTION 'B2: authenticated was NOT refused the 5-arg wallet_topup - the hole is open';
  EXCEPTION WHEN insufficient_privilege THEN
    RESET ROLE;
    RAISE NOTICE 'B2: authenticated refused the 5-arg overload';
  END;

  -- B3: service_role gets past the privilege check and into the body.
  BEGIN
    SET LOCAL ROLE service_role;
    PERFORM public.wallet_topup(1, 'test');
    RESET ROLE;
    RAISE NOTICE 'B3: service_role reached the body of the 4-arg overload (the call returned)';
  EXCEPTION WHEN insufficient_privilege THEN
    RESET ROLE;
    RAISE EXCEPTION 'B3: service_role was refused too - the revoke was too wide';
  WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RESET ROLE;
    RAISE NOTICE 'B3: service_role reached the body of the 4-arg overload (it raised SQLSTATE %, not 42501)', v_state;
  END;
END
$b$;

-- C: the functions are still the same functions -------------------------------
DO $c$
DECLARE
  v_sig    text;
  v_secdef boolean;
  v_cfg    text[];
  v_sigs   text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE 'C: % absent here, skipped', v_sig;
      CONTINUE;
    END IF;

    SELECT p.prosecdef, p.proconfig
      INTO v_secdef, v_cfg
      FROM pg_proc p
     WHERE p.oid = v_sig::regprocedure;

    IF NOT v_secdef THEN
      RAISE EXCEPTION 'C: % is no longer SECURITY DEFINER - 1265 revokes a privilege and must not change the body', v_sig;
    END IF;
    IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE c LIKE 'search_path=%') THEN
      RAISE EXCEPTION 'C: % lost its pinned search_path', v_sig;
    END IF;
  END LOOP;

  RAISE NOTICE 'C: both wallet_topup overloads still SECURITY DEFINER with search_path pinned';
END
$c$;

-- D: the revoke is what closes it --------------------------------------------
BEGIN;

DO $d0$
DECLARE
  v_sig  text;
  v_open int := 0;
  v_sigs text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE 'D: % absent here, skipped', v_sig;
      CONTINUE;
    END IF;

    BEGIN
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', v_sig);
    EXCEPTION WHEN insufficient_privilege THEN
      RAISE EXCEPTION 'D: cannot open the pre-state - this role may not GRANT on % because it does not own it, so D would prove nothing', v_sig;
    END;

    IF NOT has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION 'D: the GRANT did not take on % - the pre-state is not open and D proves nothing', v_sig;
    END IF;
    v_open := v_open + 1;
  END LOOP;

  IF v_open = 0 THEN
    RAISE EXCEPTION 'D: neither overload is installed here, so D proves nothing';
  END IF;
  RAISE NOTICE 'D: pre-state opened on % overload(s) - authenticated holds EXECUTE again', v_open;
END
$d0$;

-- Re-run the migration itself, not a copy of its statement: a copy would keep passing
-- after the file stopped revoking.
\i supabase/migrations/1265_wallet_topup_execute_revoke.sql

DO $d1$
DECLARE
  v_bad  text[] := '{}';
  v_sig  text;
  v_sigs text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      CONTINUE;
    END IF;
    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('authenticated still has EXECUTE on ' || v_sig);
    END IF;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('anon still has EXECUTE on ' || v_sig);
    END IF;
    IF NOT has_function_privilege('service_role', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('service_role lost EXECUTE on ' || v_sig);
    END IF;
    IF NOT has_function_privilege('postgres', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('postgres lost EXECUTE on ' || v_sig);
    END IF;
  END LOOP;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'D: re-running the file left % defect(s): % - the revoke in 1265 does not close what it names',
      array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE 'D: re-running the file shut the door it opened, and postgres and service_role still hold EXECUTE';
END
$d1$;

ROLLBACK;
