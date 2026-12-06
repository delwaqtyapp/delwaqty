-- Rollback for 971: undo the revokes 971 applied, and nothing else.
--
-- READ THIS BEFORE RUNNING IT. This file re-opens a security hole on purpose. After
-- it commits, the nine trigger guards are client-callable again on the databases
-- where 971 closed them - which is the state 424a was written to end.
--
-- WHAT IT DOES NOT TOUCH, AND WHY (this is the part that was wrong before)
-- 971's two cash-audit-helper statements are REVOKE ALL ... FROM PUBLIC, anon,
-- authenticated and GRANT EXECUTE ... TO service_role. On both databases those
-- statements changed nothing: 392_cash_handoff_collection_gate.sql:91-93 and
-- :133-135 already did exactly that -
--   REVOKE ALL ON FUNCTION public._audit_cash_collection(text, uuid, numeric) FROM PUBLIC;
--   GRANT EXECUTE ON FUNCTION public._audit_cash_collection(text, uuid, numeric) TO postgres;
--   GRANT EXECUTE ON FUNCTION public._audit_cash_collection(text, uuid, numeric) TO service_role;
-- and the same three lines for _audit_cash_pair_mismatch. So the helpers' ACL before
-- 971 is the helpers' ACL after 971: PUBLIC has nothing, service_role has EXECUTE.
-- There is nothing there for a rollback to restore, and an earlier draft of this
-- file granted PUBLIC EXECUTE and revoked service_role - which would have undone
-- 392 in the name of undoing 971. A revoked PUBLIC grant that comes back is a
-- privilege escalation wearing a rollback's clothes, and it reads as routine in
-- review because GRANT lines look like housekeeping.
--
-- The inverse of "revoke X from R" is "grant X to R" ONLY where R held X before.
-- For the helpers, nobody held it, so the rollback does nothing.
--
-- WHAT IT RESTORES ON THE GUARDS
-- 971 revoked EXECUTE on nine table guards from PUBLIC, anon and authenticated. The
-- pre-971 state was not the same on both databases: on staging the guards carried
-- anon and authenticated EXECUTE from the 000_baseline GRANT lines they were
-- bootstrapped with; on prod only service_providers_guard_sensitive_fields had
-- leaked, to authenticated. This file restores anon + authenticated on every guard
-- that exists, which is exactly what 971 removed where it removed anything.
-- On a database where a guard never carried those grants, this re-grant IS an
-- escalation, and the correct undo there is the backup, not this file. The NOTICE
-- below names every function it touched so the operator can see the scope.
--
-- Safe to run twice: every GRANT here is idempotent. Missing functions are skipped
-- and named, never assumed present.
--
-- No top-level BEGIN/COMMIT: the applier wraps each file in one transaction.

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

  -- The two cash-audit helpers are deliberately absent from this file. See the
  -- header: 392 already revoked PUBLIC and granted service_role, so 971 changed
  -- nothing there and there is nothing to restore.

  RAISE NOTICE '971 rollback: guards re-granted on % function(s); absent here: %',
    v_done, coalesce(array_to_string(v_skip, ', '), 'none');
  RAISE WARNING '971 rollback: the guards are client-callable again. This is the pre-971 state, deliberately.';
END
$do$;
