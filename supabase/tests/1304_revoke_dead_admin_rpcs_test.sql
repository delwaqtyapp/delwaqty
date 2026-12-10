-- 1304: the two dead admin RPCs are not reachable from `authenticated`.
--
-- Two halves, the same shape as 1239 and 1302:
--
--   1. THE GRANT, from the catalog: neither `admin_apply_role_template` nor
--      `create_admin_account` grants EXECUTE to `authenticated` or `anon`, and
--      `service_role` still holds both. Read before the session changes role,
--      because it is a question about the ACL and not about what this session
--      can reach.
--
--   2. THE OUTCOME: an authenticated owner - the most privileged client there
--      is, and the one whose calls the revoke also closes - is refused with
--      42501 when it calls either function. The owner rather than a plain admin
--      is the point: a plain admin might be refused by the function's own guard,
--      which is what this file is trying to stop being the only control.
--
-- The positive control is `service_role` still holding both, so a revoke that
-- closed the function to the backend as well would fail here rather than pass.
--
-- Rolled back. No fixtures: nothing is written, only refused.

BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_state text;
  v_err   text;
  v_bad   text[] := '{}';
BEGIN
  -- ── half 1: the ACL ────────────────────────────────────────────────────────
  IF has_function_privilege('authenticated', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_bad := v_bad || '1304: authenticated still holds EXECUTE on admin_apply_role_template';
  END IF;
  IF has_function_privilege('anon', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_bad := v_bad || '1304: anon still holds EXECUTE on admin_apply_role_template';
  END IF;
  IF has_function_privilege('authenticated', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := v_bad || '1304: authenticated still holds EXECUTE on create_admin_account';
  END IF;
  IF has_function_privilege('anon', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := v_bad || '1304: anon still holds EXECUTE on create_admin_account';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_bad := v_bad || '1304: service_role lost admin_apply_role_template - the revoke went too far';
  END IF;
  IF NOT has_function_privilege('service_role', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := v_bad || '1304: service_role lost create_admin_account - the revoke went too far';
  END IF;

  -- ── half 2: the outcome, as an authenticated owner ─────────────────────────
  INSERT INTO auth.users(id, email) VALUES (v_owner, v_owner::text || '@zz1304w.invalid')
    ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES (v_owner, v_owner::text || '@zz1304w.invalid', 'owner');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_apply_role_template(v_owner, 'zz1304w_role', 'probe');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_bad := v_bad || format('1304: an authenticated owner could still execute admin_apply_role_template (state %s, error %s) - the grant is the control here, so a 42501 from the function''s own guard would also look like a pass and is why the ACL half above is read separately',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.create_admin_account(v_owner, NULL::uuid, NULL::uuid, 'descendants');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_bad := v_bad || format('1304: an authenticated owner could still execute create_admin_account (state %s, error %s)',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1304: %s assertion(s) failed', array_length(v_bad, 1)),
      DETAIL  = array_to_string(v_bad, E'\n');
  END IF;
END
$$;

ROLLBACK;
