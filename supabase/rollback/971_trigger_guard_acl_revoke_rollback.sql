-- Rollback for 971: restore the EXECUTE ACL each function had before 971, exactly.
--
-- READ THIS BEFORE RUNNING IT. On any database where 971 removed a grant, this
-- re-opens what 971 closed. That is what a rollback does, deliberately.
--
-- IT REPLAYS A RECORDED PRE-IMAGE, NOT A GUESS. 971 captured each function's
-- pg_proc.proacl into public._971_acl_snapshot before revoking anything. This file
-- takes the current ACL down to nothing for PUBLIC, anon, authenticated and
-- service_role, then re-grants exactly the entries the snapshot records, with grant
-- option where it was held. The owner's entry is left alone: ownership rights are
-- implicit and cannot be revoked.
--
-- PUBLIC COMES BACK ONLY WHERE PUBLIC HELD EXECUTE. A NULL snapshot is not "no
-- access": it is the built-in default, which grants EXECUTE to PUBLIC, and that case
-- is replayed as an explicit grant to PUBLIC - the same access, written down. Where
-- PUBLIC held nothing, nothing is granted to it. Restoring PUBLIC there would be
-- inventing access, not restoring it.
--
-- NO SNAPSHOT ROW MEANS NO GRANT. If the table is absent, or a function has no row,
-- this file leaves that function's ACL untouched and names it. A database where 971
-- never ran needs nothing undone, and a rollback that grants on a guess is exactly
-- the defect this file replaces. Skipping can only leave a revoke in place, never
-- add a grant.
--
-- The two cash-audit helpers are included. 971 touched their ACL too (REVOKE ALL
-- from PUBLIC, anon, authenticated, then GRANT to service_role). On the current
-- databases that changed nothing, because 392 already left them at postgres plus
-- service_role. The snapshot shows that, so the restore there is a no-op that still
-- proves itself against the recorded ACL.
--
-- The verification is a comparison against the snapshot, not a re-statement of
-- intent: after the restore, each function's effective ACL (proacl, or the default
-- where proacl is NULL) must equal the captured one. A rollback that half-applied
-- fails here instead of reporting success.
--
-- Idempotent: a second run restores the same ACL from the same snapshot. Missing
-- functions are skipped and named, never assumed present.
-- No top-level BEGIN/COMMIT: the applier wraps each file in one transaction.

SET LOCAL lock_timeout = '10s';

DO $do$
DECLARE
  v_sig    text;
  v_skip   text[] := '{}';
  v_rest   text[] := '{}';
  v_nosnap text[] := '{}';
  v_bad    text[] := '{}';
  v_have   boolean;
  v_acl    aclitem[];
  v_cur    aclitem[];
  v_own    oid;
  v_now_t  text[];
  v_want_t text[];
  r        record;
BEGIN
  SELECT to_regclass('public._971_acl_snapshot') IS NOT NULL INTO v_have;

  FOREACH v_sig IN ARRAY ARRAY[
    'public._audit_cash_collection(text,uuid,numeric)',
    'public._audit_cash_pair_mismatch(text,uuid,jsonb)',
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

    v_acl := NULL;
    IF v_have THEN
      SELECT s.proacl INTO v_acl
        FROM public._971_acl_snapshot s WHERE s.fn = v_sig;
      IF NOT FOUND THEN
        v_nosnap := v_nosnap || v_sig;
        CONTINUE;
      END IF;
    ELSE
      v_nosnap := v_nosnap || v_sig;
      CONTINUE;
    END IF;

    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', v_sig);

    IF v_acl IS NULL THEN
      -- the built-in default for a function: EXECUTE to PUBLIC
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO PUBLIC', v_sig);
    ELSE
      SELECT p.proowner INTO v_own FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
      FOR r IN
        SELECT a.grantee, a.privilege_type, a.is_grantable FROM aclexplode(v_acl) a
      LOOP
        -- the owner's own entry is implicit ownership, not a grant to replay
        CONTINUE WHEN r.grantee = v_own;
        EXECUTE format('GRANT %s ON FUNCTION %s TO %s%s',
          r.privilege_type,
          v_sig,
          CASE WHEN r.grantee = 0 THEN 'PUBLIC'
               ELSE quote_ident(r.grantee::regrole::text) END,
          CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
      END LOOP;
    END IF;

    v_rest := v_rest || v_sig;
  END LOOP;

  -- Verification: the restored ACL must equal the captured one, entry for entry.
  FOREACH v_sig IN ARRAY v_rest
  LOOP
    SELECT p.proacl, p.proowner INTO v_cur, v_own
      FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
    SELECT s.proacl INTO v_acl
      FROM public._971_acl_snapshot s WHERE s.fn = v_sig;

    SELECT coalesce(array_agg(x::text ORDER BY x::text), '{}') INTO v_now_t
      FROM unnest(coalesce(v_cur, acldefault('f', v_own))) x;
    SELECT coalesce(array_agg(x::text ORDER BY x::text), '{}') INTO v_want_t
      FROM unnest(coalesce(v_acl, acldefault('f', v_own))) x;

    IF v_now_t IS DISTINCT FROM v_want_t THEN
      v_bad := v_bad || format('%s: restored {%s}, snapshot {%s}',
        v_sig, array_to_string(v_now_t, ','), array_to_string(v_want_t, ','));
    END IF;
  END LOOP;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '971 rollback: % function(s) do not match the recorded pre-971 ACL: %',
      array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;

  -- The snapshot has served its purpose once every function it covered is restored.
  -- If any function had no row, the table stays: it is still the only record of what
  -- the others were.
  IF array_length(v_nosnap, 1) IS NULL AND v_have THEN
    DROP TABLE IF EXISTS public._971_acl_snapshot;
  END IF;

  RAISE NOTICE '971 rollback: restored the recorded pre-971 ACL on % function(s); absent here: %',
    coalesce(array_length(v_rest, 1), 0), coalesce(array_to_string(v_skip, ', '), 'none');
  IF array_length(v_nosnap, 1) IS NOT NULL THEN
    RAISE WARNING '971 rollback: no snapshot row for % - left untouched, nothing granted on a guess',
      array_to_string(v_nosnap, ', ');
  END IF;
  RAISE WARNING '971 rollback: on any database where 971 removed a grant, those grants are back. That is the pre-971 state, deliberately.';
END
$do$;
