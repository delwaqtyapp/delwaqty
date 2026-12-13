-- 971: the trigger-guard and cash-audit-helper ACLs, at last.
--
-- 424a_hardening_acl_and_helpers.sql already carries these eleven revokes and the
-- CLI never applied it anywhere. `supabase db start` applies a migration only when
-- its filename matches the CLI's own pattern, <digits>_<name>.sql, and skips
-- everything else with one log line - 424a_ and 424b_ match nothing, so both were
-- skipped on every run, on every database, since they were written. The revokes
-- were correct on 2026-11-23 and have never executed.
--
-- This file carries ONLY the ACL part, per the owner's scope decision at 10:31 EET:
--   - nine REVOKE EXECUTE on the table trigger guards (424a:88-96)
--   - two REVOKE ALL on the cash-audit helpers (424a:82-83)
-- The five behavioural backports in 424b are NOT here. Each needs a live pre-state
-- measurement and they go one at a time, in their own migration, after that check.
--
-- WHY THE REVOKES ARE SAFE FOR THE TRIGGERS THEY GUARD
-- PostgreSQL does not check EXECUTE privilege on a trigger function when the
-- trigger fires; the privilege is consulted only for a direct call. A guard can
-- therefore be uncallable by clients and still do its job on every insert and
-- update. The test proves that on a real database rather than asserting it, and
-- also proves the triggers are still attached after this file runs.
--
-- WHY THE HELPERS GET service_role BACK
-- 424a's header states the intended end state for the two helpers is "service_role
-- only". A REVOKE ALL FROM PUBLIC, anon, authenticated on a function whose EXECUTE
-- came only through PUBLIC would leave the service role unable to call it, turning
-- a lockdown into an outage on the cash-audit path. So the two helpers are revoked
-- and then granted to service_role. That grant is the one line here that 424a's
-- revoke list does not literally contain, and it is deliberate.
--
-- Missing functions are skipped and named, not assumed present: this must run on a
-- database that does not carry every one of the eleven. The postcheck is strict
-- about the ones that do exist - a skip is reported, never silent.

-- No top-level BEGIN/COMMIT: the applier wraps each file in one transaction, and an
-- internal COMMIT would defeat that (the lint bans it for files >= 470).
-- Give up rather than queue behind a long query holding a lock we need.
SET LOCAL lock_timeout = '10s';

-- THE PRE-IMAGE IS RECORDED HERE, BEFORE ANYTHING IS REVOKED.
--
-- 971 revokes EXECUTE from PUBLIC, anon and authenticated on these eleven functions.
-- A rollback can only restore what it can still see, and by the time one runs the
-- pre-971 ACL is gone. The earlier draft of the rollback granted anon and
-- authenticated on every guard unconditionally - which, on a database where the
-- guards never carried those grants, is a new grant wearing a rollback's clothes.
-- So the ACL each function actually has is captured here, per function, first.
--
-- proacl is stored exactly as found, NULL included. A NULL proacl is not "no ACL": it
-- means the built-in default, which grants EXECUTE to PUBLIC. The rollback keeps the
-- two apart, because restoring PUBLIC where PUBLIC held nothing would be inventing
-- access, not restoring it.
CREATE TABLE IF NOT EXISTS public._971_acl_snapshot (
  fn          text        PRIMARY KEY,
  proacl      aclitem[],
  captured_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public._971_acl_snapshot ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public._971_acl_snapshot FROM PUBLIC, anon, authenticated;
COMMENT ON TABLE public._971_acl_snapshot IS
  'The pre-971 EXECUTE ACL of each function 971 touched, captured before it was revoked. Read only by the 971 rollback, which restores exactly this and then drops the table. No client role has access.';

DO $do$
DECLARE
  v_sig    text;
  v_kind   text;
  v_skip   text[] := '{}';
  v_done   int := 0;
BEGIN
  FOR v_sig, v_kind IN
    SELECT * FROM (VALUES
      -- the two cash-audit helpers (424a:82-83): ACL target is service_role only
      ('public._audit_cash_collection(text,uuid,numeric)',    'ALL'),
      ('public._audit_cash_pair_mismatch(text,uuid,jsonb)',   'ALL'),
      -- the nine table trigger guards (424a:88-96)
      ('public.orders_guard_sensitive()',                     'EXECUTE'),
      ('public.rides_guard_client_writes()',                  'EXECUTE'),
      ('public.service_bookings_guard_client_writes()',       'EXECUTE'),
      ('public.reservations_guard_customer_updates()',        'EXECUTE'),
      ('public.freeze_review_identity()',                     'EXECUTE'),
      ('public.freeze_service_review_identity()',             'EXECUTE'),
      ('public.complaints_guard_admin_fields()',              'EXECUTE'),
      ('public.guard_vehicle_verification()',                 'EXECUTE'),
      ('public.service_providers_guard_sensitive_fields()',   'EXECUTE')
    ) AS v(sig, kind)
  LOOP
    IF to_regprocedure(v_sig) IS NULL THEN
      v_skip := v_skip || v_sig;
      CONTINUE;
    END IF;

    -- Captured before the revoke below, and ON CONFLICT DO NOTHING on purpose: a
    -- second run of this file must not record the post-971 ACL as if it were the
    -- pre-971 one, or the rollback would faithfully restore the revoke.
    INSERT INTO public._971_acl_snapshot(fn, proacl)
    SELECT v_sig, p.proacl FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig)
    ON CONFLICT (fn) DO NOTHING;

    IF v_kind = 'ALL' THEN
      EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated', v_sig);
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', v_sig);
    ELSE
      EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', v_sig);
    END IF;
    v_done := v_done + 1;
  END LOOP;

  RAISE NOTICE '971: revoked on % function(s); absent here and skipped: %',
    v_done, coalesce(array_to_string(v_skip, ', '), 'none');
END
$do$;

-- Postcheck: strict about every function that exists, and it asserts BOTH halves.
-- The negative (nobody can call it) proves the hole is closed. The positive (the
-- service role can still call the two helpers) proves the audit still writes. A
-- postcheck that asserted only the negative would pass on the day the grant was
-- dropped, while the cash-audit path silently stopped writing - the same shape as a
-- guard that runs before the thing it guards. Both are read from the effective ACL,
-- not from this file.
DO $do$
DECLARE
  v_sig  text;
  v_bad  text[] := '{}';
  v_n    int := 0;
BEGIN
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
      CONTINUE;
    END IF;
    v_n := v_n + 1;

    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || (v_sig || ': anon can EXECUTE');
    END IF;
    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || (v_sig || ': authenticated can EXECUTE');
    END IF;
    -- PUBLIC is not a role, so it is read off the ACL itself. A NULL proacl means
    -- the default, which grants EXECUTE to PUBLIC - the worst case, not a pass.
    IF (SELECT coalesce(bool_or(a.grantee = 0 AND a.privilege_type = 'EXECUTE'), false)
          FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
         WHERE p.oid = to_regprocedure(v_sig)) THEN
      v_bad := v_bad || (v_sig || ': PUBLIC can EXECUTE');
    END IF;
  END LOOP;

  -- the positive half, on purpose: a closed ACL with a broken audit is not a fix
  IF to_regprocedure('public._audit_cash_collection(text,uuid,numeric)') IS NOT NULL
     AND NOT has_function_privilege('service_role',
           'public._audit_cash_collection(text,uuid,numeric)', 'EXECUTE') THEN
    v_bad := v_bad || '_audit_cash_collection: service_role lost EXECUTE';
  END IF;
  IF to_regprocedure('public._audit_cash_pair_mismatch(text,uuid,jsonb)') IS NOT NULL
     AND NOT has_function_privilege('service_role',
           'public._audit_cash_pair_mismatch(text,uuid,jsonb)', 'EXECUTE') THEN
    v_bad := v_bad || '_audit_cash_pair_mismatch: service_role lost EXECUTE';
  END IF;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '971 postcheck: % problem(s): %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE '971 postcheck: % function(s) present, ACL closed to PUBLIC, anon and authenticated; service_role retains EXECUTE on both helpers', v_n;
END
$do$;

-- The guards must still be attached: a revoke that came with a detached trigger
-- would pass the ACL check and stop guarding.
DO $do$
DECLARE
  v_bad text[] := '{}';
  r     record;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      ('public.orders',             'orders_guard_sensitive'),
      ('public.rides',              'rides_guard_client_writes'),
      ('public.service_bookings',   'service_bookings_guard_client_writes'),
      ('public.reservations',       'reservations_guard_customer_updates'),
      ('public.reviews',            'freeze_review_identity'),
      ('public.service_reviews',    'freeze_service_review_identity'),
      ('public.complaints',         'complaints_guard_admin_fields'),
      ('public.vehicles',           'guard_vehicle_verification'),
      ('public.service_providers',  'service_providers_guard_sensitive_fields')
    ) AS v(tbl, fn)
  LOOP
    IF to_regclass(r.tbl) IS NULL THEN
      CONTINUE;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger tg
        JOIN pg_proc p ON p.oid = tg.tgfoid
       WHERE tg.tgrelid = to_regclass(r.tbl) AND p.proname = r.fn AND NOT tg.tgisinternal
    ) THEN
      v_bad := v_bad || format('%s has no %s trigger', r.tbl, r.fn);
    END IF;
  END LOOP;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION '971 postcheck: % trigger(s) not attached: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE '971 postcheck: every guard that exists is still attached to its table';
END
$do$;

