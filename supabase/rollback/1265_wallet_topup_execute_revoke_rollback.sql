-- Rollback for 1265: there is nothing to give back.
--
-- 1265 is a restatement, not the fix. 218_rpc_grant_lockdown.sql (committed 2026-11-22
-- 00:19 +0200) already revoked EXECUTE on every wallet_topup overload from public, anon
-- and authenticated, and nothing later in the tree restores it: no DROP FUNCTION on either
-- overload exists, and the redefinitions at 410, 558 and 601 are CREATE OR REPLACE, which
-- preserves the ACL. So the state before 1265 and the state after it are the same, and the
-- inverse of 1265 is to leave that state alone.
--
-- AN EARLIER VERSION OF THIS FILE GRANTED EXECUTE BACK TO authenticated, and called the
-- grant "the pre-1265 state read from 000_baseline.sql". That provenance was wrong and it
-- is worth recording, because it is the same mistake 1265's header made: 000_baseline.sql
-- is a snapshot of live prod catalogs taken 2026-11-21T21:23:44Z, BEFORE 218, so its
-- GRANT ... TO authenticated at 24909 (4-arg) and 24912 (5-arg) is the pre-218 state, not
-- the pre-1265 state. Running that grant would reopen a hole 218 closed, under the label of
-- a rollback - the last place anyone expects a money hole to appear.
--
-- WHAT THIS DOES. It verifies the target state and reports it: authenticated and anon hold
-- no EXECUTE on either overload, and postgres and service_role still do. It grants nothing
-- and revokes nothing. A mismatch raises, because a database that is not in the pre-1265
-- state needs a person, not a silent correction. If a future change wants EXECUTE back on
-- wallet_topup for a client role, that is a deliberate migration with its own review, not
-- the rollback of a restatement.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $do$
DECLARE
  v_sig  text;
  v_bad  text[] := '{}';
  v_seen int := 0;
  v_sigs text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE '1265 rollback: % absent here, nothing to check', v_sig;
      CONTINUE;
    END IF;
    v_seen := v_seen + 1;

    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('authenticated holds EXECUTE on ' || v_sig);
    END IF;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('anon holds EXECUTE on ' || v_sig);
    END IF;
    IF NOT has_function_privilege('service_role', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('service_role lost EXECUTE on ' || v_sig);
    END IF;
    IF NOT has_function_privilege('postgres', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || ('postgres lost EXECUTE on ' || v_sig);
    END IF;
  END LOOP;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '1265 rollback: this database is not in the pre-1265 state (%), so there is nothing here to roll back safely: %',
      CASE WHEN v_seen = 0 THEN 'neither overload is installed' ELSE v_seen || ' overload(s) present' END,
      array_to_string(v_bad, ' | ');
  END IF;

  RAISE NOTICE '1265 rollback: nothing to restore. 218 already holds wallet_topup closed to authenticated and anon, 1265 only restated it, and postgres and service_role keep EXECUTE.';
END
$do$;
