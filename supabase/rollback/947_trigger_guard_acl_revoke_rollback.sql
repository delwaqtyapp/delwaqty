-- Rollback for 947: restore the ACLs the revokes closed.
--
-- READ THIS BEFORE RUNNING IT. This file re-opens a security hole on purpose. It
-- exists to undo 947 deliberately, and nothing else. After it commits, anon and
-- authenticated can call the trigger guards directly again, exactly as they could
-- before 947 - which is the state 424a was written to end.
--
-- The pre-state was NOT the same on both databases, so the restore is written to
-- 424a's own account of it (header, 2026-11-23) rather than to one guess:
--   - staging: the eight guards below had anon + authenticated EXECUTE from the
--     000_baseline.sql GRANT lines they were bootstrapped with.
--   - prod: only service_providers_guard_sensitive_fields had leaked, to
--     authenticated.
--   - both: the two helpers had their default PUBLIC EXECUTE.
-- This file restores the union of that, on every database, because a rollback that
-- silently restores less than what was there is worse than one that restores too
-- much: the operator can always revoke again, and cannot recover a grant nobody
-- wrote down.
--
-- Safe to run twice: every GRANT and REVOKE here is idempotent. Missing functions
-- are skipped and named.

BEGIN;
SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_sig  text;
  v_skip text[] := '{}';
  v_done int := 0;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.orders_guard_sensitive()',
    'public.rides_guard_client_writes()',
    'public.service_bookings_guard_client_writes()',
    'public.reservations_guard_customer_updates()',
    'public.freeze_review_identity()',
    'public.freeze_service_review_identity()',
    'public.complaints_guard_admin_fields()',
    'public.guard_vehicle_verification()',
    'public.service_providers_guard_sensitive_fields()'
  ]
  LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      v_skip := v_skip || v_sig;
      CONTINUE;
    END IF;
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated', v_sig);
    v_done := v_done + 1;
  END LOOP;

  FOREACH v_sig IN ARRAY ARRAY[
    'public._audit_cash_collection(text,uuid,numeric)',
    'public._audit_cash_pair_mismatch(text,uuid,jsonb)'
  ]
  LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      v_skip := v_skip || v_sig;
      CONTINUE;
    END IF;
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO PUBLIC', v_sig);
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM service_role', v_sig);
    v_done := v_done + 1;
  END LOOP;

  RAISE NOTICE '947 rollback: pre-state restored on % function(s); absent here: %',
    v_done, coalesce(array_to_string(v_skip, ', '), 'none');
  RAISE WARNING '947 rollback: the guards are client-callable again. This is the pre-947 state, deliberately.';
END
$do$;

COMMIT;
