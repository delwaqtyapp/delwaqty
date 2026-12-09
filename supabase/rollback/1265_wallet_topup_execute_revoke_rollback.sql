-- Rollback for 1265: give authenticated EXECUTE back on both wallet_topup overloads.
--
-- READ THIS BEFORE RUNNING IT. After it commits, any logged-in customer can credit
-- their own wallet with any amount again by POSTing /rest/v1/rpc/wallet_topup with
-- {"p_amount": <anything positive>}. That is the pre-1265 state, deliberately, and
-- it is a hole.
--
-- The grant restores exactly what 1265 removed and nothing else. The pre-1265 ACL was
-- read from 000_baseline.sql, the prod snapshot of 2026-11-21T21:23:44Z:
--   GRANT EXECUTE ... TO authenticated, postgres, service_role   (24909-24914)
--   REVOKE ALL ... FROM PUBLIC                                   (25334-25335)
-- anon held nothing, so anon gets nothing back here. 1265 revokes from anon as well
-- only so that the target state is stated rather than inherited.
--
-- Idempotent. No top-level BEGIN/COMMIT.

SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_sig  text;
  v_sigs text[] := ARRAY[
    'public.wallet_topup(numeric,text,text,text)',
    'public.wallet_topup(uuid,numeric,text,text,uuid)'
  ];
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      RAISE NOTICE '1265 rollback: % absent here, nothing to restore', v_sig;
      CONTINUE;
    END IF;

    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', v_sig);

    IF NOT has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      RAISE EXCEPTION '1265 rollback: the grant did not take on %', v_sig;
    END IF;
    RAISE NOTICE '1265 rollback: authenticated EXECUTE restored on %', v_sig;
  END LOOP;

  RAISE WARNING '1265 rollback: any authenticated customer can credit their own wallet again. This is the pre-1265 state, deliberately.';
END
$do$;
