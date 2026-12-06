-- Run after 971. Everything it creates is rolled back.
--
-- NOT YET EXECUTED ANYWHERE. This file was written when no Postgres was reachable
-- from the workspace that wrote it, so it is unproven until CI or an operator runs
-- it. Treat a green as the first evidence, not as confirmation of an earlier one.
--
-- Proves, in order:
--   A. every function in 971's list that exists here is uncallable by anon,
--      authenticated and PUBLIC, read from the effective ACL;
--   B. the two helpers are still callable by service_role;
--   C. every guard that exists is still attached to its table by a non-internal
--      trigger - a revoke that quietly detached one would pass A and stop guarding;
--   D. the mechanism 971 depends on, proved on a scratch schema with a role that
--      has no EXECUTE: a trigger function with EXECUTE revoked still fires and
--      still raises. If PostgreSQL did check EXECUTE for triggers, this case would
--      come back 42501 instead of the guard's own error, and D fails;
--   E. a direct call to a real guard as `authenticated` fails with 42501 naming the
--      function, not with a schema-permission error that would pass for the wrong
--      reason.

BEGIN;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501')
RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

-- A + B ---------------------------------------------------------------------
DO $do$
DECLARE
  v_sig text;
  v_bad text[] := '{}';
  v_n   int := 0;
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
    IF to_regprocedure(v_sig) IS NULL THEN CONTINUE; END IF;
    v_n := v_n + 1;
    IF has_function_privilege('anon', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || (v_sig || ': anon');
    END IF;
    IF has_function_privilege('authenticated', v_sig, 'EXECUTE') THEN
      v_bad := v_bad || (v_sig || ': authenticated');
    END IF;
    IF (SELECT coalesce(bool_or(a.grantee = 0 AND a.privilege_type = 'EXECUTE'), false)
          FROM pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
         WHERE p.oid = to_regprocedure(v_sig)) THEN
      v_bad := v_bad || (v_sig || ': PUBLIC');
    END IF;
  END LOOP;

  IF to_regprocedure('public._audit_cash_collection(text,uuid,numeric)') IS NOT NULL
     AND NOT has_function_privilege('service_role', 'public._audit_cash_collection(text,uuid,numeric)', 'EXECUTE') THEN
    v_bad := v_bad || 'service_role lost _audit_cash_collection';
  END IF;
  IF to_regprocedure('public._audit_cash_pair_mismatch(text,uuid,jsonb)') IS NOT NULL
     AND NOT has_function_privilege('service_role', 'public._audit_cash_pair_mismatch(text,uuid,jsonb)', 'EXECUTE') THEN
    v_bad := v_bad || 'service_role lost _audit_cash_pair_mismatch';
  END IF;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'A: % problem(s): %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE 'A: % function(s) present, all closed to PUBLIC/anon/authenticated; helpers still service_role-callable', v_n;
END $do$;

-- C ------------------------------------------------------------------------
DO $do$
DECLARE
  v_bad text[] := '{}';
  r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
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
    IF to_regclass(r.tbl) IS NULL THEN CONTINUE; END IF;
    -- Skip when the guard function itself is absent: a database that does not carry
    -- this guard cannot have it detached, and failing here would make the test
    -- database-specific instead of state-specific.
    IF to_regprocedure('public.' || r.fn || '()') IS NULL THEN CONTINUE; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_trigger tg JOIN pg_proc p ON p.oid = tg.tgfoid
                    WHERE tg.tgrelid = to_regclass(r.tbl) AND p.proname = r.fn AND NOT tg.tgisinternal) THEN
      v_bad := v_bad || format('%s missing %s', r.tbl, r.fn);
    END IF;
  END LOOP;
  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'C: % guard(s) detached: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE 'C: every guard that exists is attached to its table';
END $do$;

-- D: the mechanism, on a scratch schema, as a role with no EXECUTE ----------
CREATE SCHEMA acl_probe971;
CREATE FUNCTION acl_probe971.refuse_always() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  RAISE EXCEPTION 'scratch guard fired';
END $f$;
CREATE TABLE acl_probe971.t (id int primary key);
CREATE TRIGGER acl_probe971_guard BEFORE INSERT ON acl_probe971.t
  FOR EACH ROW EXECUTE FUNCTION acl_probe971.refuse_always();

REVOKE ALL ON SCHEMA acl_probe971 FROM PUBLIC;
GRANT USAGE ON SCHEMA acl_probe971 TO authenticated;
GRANT INSERT ON acl_probe971.t TO authenticated;
REVOKE ALL ON FUNCTION acl_probe971.refuse_always() FROM PUBLIC, anon, authenticated;

DO $do$
DECLARE
  v_prev text := current_user;
  v_fired boolean := false;
  v_err   text;
BEGIN
  IF has_function_privilege('authenticated', 'acl_probe971.refuse_always()', 'EXECUTE') THEN
    RAISE EXCEPTION 'D: setup is wrong - authenticated still holds EXECUTE on the scratch function';
  END IF;

  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    INSERT INTO acl_probe971.t VALUES (1);
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLSTATE || ' ' || SQLERRM;
    v_fired := (SQLERRM LIKE '%scratch guard fired%');
  END;
  PERFORM set_config('role', v_prev, true);

  IF NOT v_fired THEN
    RAISE EXCEPTION 'D: the trigger did not fire for a role without EXECUTE (got %). If that is 42501, PostgreSQL checks EXECUTE on trigger functions and 971''s premise is wrong', coalesce(v_err, 'no error');
  END IF;
  RAISE NOTICE 'D: a trigger function with EXECUTE revoked from PUBLIC still fires and still raises (%)', v_err;
END $do$;

-- E: a client cannot call a real guard directly -----------------------------
DO $do$
DECLARE
  v_prev text := current_user;
  v_err  text;
BEGIN
  IF to_regprocedure('public.orders_guard_sensitive()') IS NULL THEN
    RAISE NOTICE 'E: orders_guard_sensitive absent here, skipped';
    RETURN;
  END IF;

  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    PERFORM public.orders_guard_sensitive();
    v_err := NULL;
  EXCEPTION WHEN insufficient_privilege THEN
    v_err := SQLERRM;
  END;
  PERFORM set_config('role', v_prev, true);

  IF v_err IS NULL THEN
    RAISE EXCEPTION 'E: authenticated called orders_guard_sensitive() directly and was allowed';
  END IF;
  IF position('orders_guard_sensitive' in v_err) = 0 THEN
    RAISE EXCEPTION 'E: the refusal does not name the function, so it may be a schema permission error: %', v_err;
  END IF;
  RAISE NOTICE 'E: direct call as authenticated refused: %', v_err;
END $do$;

DROP SCHEMA acl_probe971 CASCADE;

ROLLBACK;

-- F: absolute ACL assertion over the union of BOTH files' object lists ------
-- A diff can only prove nothing changed; what we want to prove is what the ACL
-- IS. So this asserts the post-971 end state directly, with no before-state.
-- The object list is the union of the migration's eleven signatures and the
-- rollback's nine (the rollback's nine are a subset), because a rollback that
-- forgets an object also forgets to mention it.
--
--
-- WHY THIS IS AN ABSOLUTE ASSERTION AND NOT A DIFF, AND WHY A ROLLBACK-STATE
-- ASSERTION WOULD BE WRONG IF SOMEONE WRITES ONE LATER: 971 revokes from PUBLIC,
-- anon and authenticated on every guard regardless of what each database started
-- with, so the post-971 end state is identical on staging and on prod even though
-- the pre-971 state was not. That is the only reason this test can be written once
-- and hold on both. The rollback's pre-state cannot be asserted that way: staging
-- carried anon and authenticated on the guards from the 000_baseline GRANT lines
-- while prod had only service_providers_guard_sensitive_fields leaked, and neither
-- state is derivable from these files. A test that asserts the rollback restored
-- the pre-state would have to differ per database, and if it does not, it is
-- asserting a state that does not exist on one of them.
-- Both halves are asserted for every object that exists here: the negative
-- (anon, authenticated and PUBLIC cannot execute) proves the hole closed, and
-- the positive (service_role still can, on the two cash-audit helpers) proves
-- the thing it protects still works. A proacl of NULL means the default PUBLIC
-- EXECUTE is in force, so NULL counts as PUBLIC having the privilege.
DO $acl$
DECLARE
  r record;
  v_bad text[] := '{}';
  v_public boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
      ('public._audit_cash_collection(text,uuid,numeric)', true),
      ('public._audit_cash_pair_mismatch(text,uuid,jsonb)', true),
      ('public.orders_guard_sensitive()', false),
      ('public.rides_guard_client_writes()', false),
      ('public.service_bookings_guard_client_writes()', false),
      ('public.reservations_guard_customer_updates()', false),
      ('public.freeze_review_identity()', false),
      ('public.freeze_service_review_identity()', false),
      ('public.complaints_guard_admin_fields()', false),
      ('public.guard_vehicle_verification()', false),
      ('public.service_providers_guard_sensitive_fields()', false)
    ) AS v(sig, needs_service_role)
  LOOP
    IF to_regprocedure(r.sig) IS NULL THEN CONTINUE; END IF;

    IF has_function_privilege('anon', r.sig, 'EXECUTE') THEN
      v_bad := v_bad || (r.sig || ' anon');
    END IF;
    IF has_function_privilege('authenticated', r.sig, 'EXECUTE') THEN
      v_bad := v_bad || (r.sig || ' authenticated');
    END IF;

    SELECT (p.proacl IS NULL OR EXISTS (
              SELECT 1 FROM aclexplode(p.proacl) a
               WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'))
      INTO v_public
      FROM pg_proc p WHERE p.oid = to_regprocedure(r.sig);
    IF v_public THEN
      v_bad := v_bad || (r.sig || ' PUBLIC');
    END IF;

    IF r.needs_service_role AND NOT has_function_privilege('service_role', r.sig, 'EXECUTE') THEN
      v_bad := v_bad || (r.sig || ' service_role lost EXECUTE');
    END IF;
  END LOOP;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'F: % ACL defect(s) after 971: %', array_length(v_bad, 1), array_to_string(v_bad, ' | ');
  END IF;
  RAISE NOTICE 'F: every object in the union that exists here has the ACL 971 leaves';
END
$acl$;
