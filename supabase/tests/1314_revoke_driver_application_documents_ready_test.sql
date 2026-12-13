-- 1314: `driver_application_documents_ready(uuid)` is not reachable from `anon` or
-- `authenticated`, and the predicate behind the door still answers.
--
-- FOUR PARTS. Part 3 is the one that keeps this file from becoming a test that
-- reports success because it never reached the code it names:
--
--   1. THE ACL, from the catalog, read before the session changes role: neither
--      `anon` nor `authenticated` holds EXECUTE, and `service_role` and
--      `postgres` still do. `postgres` is the positive control that matters most,
--      because the only callers in the chain are SECURITY DEFINER functions
--      (`complete_driver_onboarding`, `review_driver_application`) that reach
--      this predicate as the owner.
--
--   2. THE DOOR: an authenticated session is refused with 42501 by the ACL. The
--      message is checked as well as the SQLSTATE, because this function has no
--      guard of its own to refuse anything - it is SECURITY DEFINER, takes any
--      driver id and answers about that captain's paperwork - so a 42501 from
--      anywhere else would mean this file is passing for the wrong reason.
--
--   3. BOTH DIRECTIONS: EXECUTE is restored inside this transaction only, the
--      ACL assertion in part 1 is shown to be capable of being false, and the
--      predicate is then called successfully as `authenticated`. That second
--      half is why no rollback file ships with 1314: the door is not a broken
--      function behind a closed door, it is a working disclosure behind one, so
--      a rollback that re-grants reopens a live hole rather than restoring a
--      neutral state. The grant is rolled back with the rest.
--
--   4. THE OBJECT: exactly one function in `public` carries this name, and it is
--      SECURITY DEFINER. A revoke is a statement about one function, so a second
--      overload added later would sit outside this file's reach - the same
--      mistake the 790 overload made possible - and an invoker function would
--      make the ACL mean something different from what part 1 asserts.
--
-- Rolled back. No fixture: the function takes a driver id and answers, and a
-- random uuid is a captain with no documents, which is the answer it gives.

BEGIN;

DO $t$
DECLARE
  v_orig   text := current_user;
  v_probe  uuid := gen_random_uuid();
  v_state  text;
  v_err    text;
  v_bad    text[] := '{}';
  v_answer boolean;
  v_n      integer;
  v_secdef boolean;
BEGIN
  -- ── half 1: the ACL, from the catalog ──────────────────────────────────────
  IF has_function_privilege('authenticated', 'public.driver_application_documents_ready(uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1314: authenticated still holds EXECUTE on driver_application_documents_ready');
  END IF;
  IF has_function_privilege('anon', 'public.driver_application_documents_ready(uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1314: anon still holds EXECUTE on driver_application_documents_ready');
  END IF;
  IF NOT has_function_privilege('service_role', 'public.driver_application_documents_ready(uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1314: service_role lost EXECUTE - the revoke went too far for the background jobs');
  END IF;
  IF NOT has_function_privilege('postgres', 'public.driver_application_documents_ready(uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1314: postgres lost EXECUTE - the two SECURITY DEFINER callers reach this predicate as the owner and would break');
  END IF;

  -- ── half 2: the door, as an authenticated session ──────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_probe::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    v_answer := public.driver_application_documents_ready(v_probe);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_bad := v_bad || format('1314: an authenticated session could still execute driver_application_documents_ready (state %s, error %s)',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%permission denied for function%' THEN
    v_bad := v_bad || format('1314: authenticated was refused, but not by the ACL (%s)', v_err);
  END IF;

  -- ── half 3: both directions ────────────────────────────────────────────────
  -- Restore EXECUTE for the length of this transaction. If the assertion in half
  -- 1 could not be made false by a re-grant, half 1 would prove nothing.
  PERFORM set_config('role', v_orig, true);
  GRANT EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) TO authenticated;
  IF NOT has_function_privilege('authenticated', 'public.driver_application_documents_ready(uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1314: a re-grant did not restore EXECUTE, so half 1''s assertion cannot fail and proves nothing');
  END IF;

  -- And once reachable, the predicate answers: the door is a working disclosure,
  -- which is what makes a re-granting rollback a reopening rather than a restore.
  PERFORM set_config('request.jwt.claim.sub', v_probe::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_state := NULL; v_err := NULL; v_answer := NULL;
  BEGIN
    v_answer := public.driver_application_documents_ready(v_probe);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_bad := v_bad || format('1314: with EXECUTE restored the call still failed (state %s, error %s)', v_state, coalesce(v_err, 'none'));
  ELSIF v_answer IS NULL THEN
    v_bad := array_append(v_bad, '1314: with EXECUTE restored the call returned NULL - driver_application_documents_ready should answer true or false for any id');
  END IF;

  -- back to the connecting role, and take the probe grant away again
  PERFORM set_config('role', v_orig, true);
  REVOKE EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) FROM authenticated;
  IF has_function_privilege('authenticated', 'public.driver_application_documents_ready(uuid)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1314: the probe''s grant is still in place - the revoke above did not take');
  END IF;

  -- ── half 4: the object the revoke is about ─────────────────────────────────
  SELECT count(*), bool_and(p.prosecdef) INTO v_n, v_secdef
    FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
   WHERE ns.nspname = 'public' AND p.proname = 'driver_application_documents_ready';
  IF v_n <> 1 THEN
    v_bad := v_bad || format('1314: %s functions in public are named driver_application_documents_ready - the revoke covers one arity and the others would stay reachable', v_n);
  END IF;
  IF v_secdef IS DISTINCT FROM true THEN
    v_bad := array_append(v_bad, '1314: driver_application_documents_ready is not SECURITY DEFINER, so the ACL this file revokes is not the ACL the definer callers were relying on');
  END IF;

  -- the owner path the chain's two callers actually use
  v_state := NULL; v_err := NULL;
  BEGIN
    v_answer := public.driver_application_documents_ready(v_probe);
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS NOT NULL THEN
    v_bad := v_bad || format('1314: the owner cannot call the predicate after the revoke (state %s, error %s)', v_state, coalesce(v_err, 'none'));
  END IF;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1314: %s assertion(s) failed', array_length(v_bad, 1)),
      DETAIL  = array_to_string(v_bad, E'\n');
  END IF;
END
$t$;

ROLLBACK;
