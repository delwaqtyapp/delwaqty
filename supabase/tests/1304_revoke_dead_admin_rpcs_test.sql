-- 1304: the two dead admin RPCs are not reachable from `authenticated`, and the
-- guards behind that door still refuse a non-owner.
--
-- THREE PARTS. The third is the one that keeps this file from becoming a test
-- that reports success because it never reached the code it names:
--
--   1. THE GRANT, from the catalog: neither `admin_apply_role_template` nor
--      `create_admin_account` grants EXECUTE to `authenticated` or `anon`, and
--      `service_role` still holds both. Read before the session changes role,
--      because it is a question about the ACL and not about what this session
--      can reach.
--
--   2. THE DOOR: an authenticated owner - the most privileged client there is,
--      and the one whose calls the revoke also closes - is refused with 42501
--      by the ACL, before either function body runs. A 42501 from the function's
--      own guard would look identical by SQLSTATE, which is why the message is
--      checked and why part 3 exists.
--
--   3. THE GUARD BEHIND THE DOOR: EXECUTE is restored inside this transaction
--      only, and a non-owner authenticated caller is then refused by the
--      function's own guard with its own message. Without this, a future
--      re-grant would reopen both RPCs with nothing behind the door and every
--      assertion here would still pass. The grant is rolled back with the rest.
--
-- The positive control is `service_role` still holding both, so a revoke that
-- closed the function to the backend as well would fail here rather than pass.
--
-- Rolled back. The fixture is the signup trigger's own row: `on_auth_user_created`
-- inserts into `public.users` with ON CONFLICT (id) DO UPDATE, so this file
-- inserts into `auth.users` and then UPDATEs the role. A second INSERT into
-- `public.users` would collide on the primary key before any assertion ran.

BEGIN;

DO $$
DECLARE
  v_orig  text := current_user;
  v_owner uuid := gen_random_uuid();
  v_probe uuid := gen_random_uuid();
  v_state text;
  v_err   text;
  v_def   text;
  v_bad   text[] := '{}';
BEGIN
  -- ── half 1: the ACL, from the catalog ──────────────────────────────────────
  IF has_function_privilege('authenticated', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: authenticated still holds EXECUTE on admin_apply_role_template');
  END IF;
  IF has_function_privilege('anon', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: anon still holds EXECUTE on admin_apply_role_template');
  END IF;
  IF has_function_privilege('authenticated', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: authenticated still holds EXECUTE on create_admin_account');
  END IF;
  IF has_function_privilege('anon', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: anon still holds EXECUTE on create_admin_account');
  END IF;
  IF NOT has_function_privilege('service_role', 'public.admin_apply_role_template(uuid,text,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: service_role lost admin_apply_role_template - the revoke went too far');
  END IF;
  IF NOT has_function_privilege('service_role', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: service_role lost create_admin_account - the revoke went too far');
  END IF;

  -- ── fixtures, as the connecting role ───────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, v_owner::text || '@zz1304w.invalid'),
    (v_probe, v_probe::text || '@zz1304w.invalid')
    ON CONFLICT DO NOTHING;
  -- the signup trigger has created both rows as customers; only the role moves
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;

  -- the probe must not be the owner, or half 3 would pass for the wrong reason
  IF public._is_owner_uid(v_probe) THEN
    v_bad := array_append(v_bad, '1304: the probe is the owner account, so half 3 proves nothing');
  END IF;

  -- ── half 2: the door, as an authenticated owner ────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_apply_role_template(v_owner, 'zz1304w_role', 'probe');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_bad := v_bad || format('1304: an authenticated owner could still execute admin_apply_role_template (state %s, error %s)',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%permission denied for function%' THEN
    v_bad := v_bad || format('1304: the owner was refused, but not by the ACL (%s) - a guard refusal here would hide a missing revoke', v_err);
  END IF;

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.create_admin_account(v_owner, NULL::uuid, NULL::uuid, 'descendants');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' THEN
    v_bad := v_bad || format('1304: an authenticated owner could still execute create_admin_account (state %s, error %s)',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  ELSIF v_err NOT LIKE '%permission denied for function%' THEN
    v_bad := v_bad || format('1304: the owner was refused create_admin_account, but not by the ACL (%s)', v_err);
  END IF;

  -- ── half 3: the guard behind the door ──────────────────────────────────────
  -- The grant is restored for the length of this transaction so the guard is
  -- reached rather than assumed. This is the only place in the tree that
  -- exercises either guard, and it rolls back with everything else.
  PERFORM set_config('role', v_orig, true);
  GRANT EXECUTE ON FUNCTION public.admin_apply_role_template(uuid, text, text) TO authenticated;
  GRANT EXECUTE ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) TO authenticated;

  PERFORM set_config('request.jwt.claim.sub', v_probe::text, true);
  PERFORM set_config('role', 'authenticated', true);

  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.create_admin_account(v_probe, NULL::uuid, NULL::uuid, 'descendants');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' OR v_err NOT LIKE '%forbidden: owner only%' THEN
    v_bad := v_bad || format('1304: with EXECUTE restored, a non-owner was not refused by create_admin_account''s own guard (state %s, error %s) - the revoke is then the only lock and a re-grant reopens the RPC',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  -- The two guards are not the same guard, and 885 is why. 885:226-232 replaces
  -- the 534 owner-only guard in admin_apply_role_template by anchor surgery - the
  -- anchor is 534:89's sentence itself - with `IF auth.uid() IS NULL THEN RAISE
  -- EXCEPTION 'APPOINT_NO_PERMISSION'` followed by _assert_may_appoint(...). A
  -- non-owner therefore gets APPOINT_NO_PERMISSION from this wrapper and never
  -- reaches 534:89's sentence, which is no longer in the body.
  -- create_admin_account is not in that table: 885:249-259 asserts it still
  -- carries 534's `forbidden: owner only` and no gate, so that is what it raises.
  -- Expecting one message from both, as an earlier revision of this test did, is
  -- expecting a message one of them cannot raise.
  v_state := NULL; v_err := NULL;
  BEGIN
    PERFORM public.admin_apply_role_template(v_probe, 'zz1304w_role', 'probe');
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE; v_err := SQLERRM; END;
  IF v_state IS DISTINCT FROM '42501' OR v_err NOT LIKE '%APPOINT_NO_PERMISSION%' THEN
    v_bad := v_bad || format('1304: with EXECUTE restored, a non-owner was not refused by admin_apply_role_template''s own gate (state %s, error %s)',
                             coalesce(v_state, 'no error'), coalesce(v_err, 'none'));
  END IF;

  -- back to the connecting role, and take the restored grant away again
  PERFORM set_config('role', v_orig, true);
  REVOKE EXECUTE ON FUNCTION public.admin_apply_role_template(uuid, text, text) FROM authenticated;
  REVOKE EXECUTE ON FUNCTION public.create_admin_account(uuid, uuid, uuid, text) FROM authenticated;

  IF has_function_privilege('authenticated', 'public.create_admin_account(uuid,uuid,uuid,text)', 'EXECUTE') THEN
    v_bad := array_append(v_bad, '1304: the probe''s grant is still in place - the revoke above did not take');
  END IF;

  -- ── body pins: the definition, not only the message ───────────────────────
  -- The message assertions above separate the two functions only because the
  -- two raise different strings, so a body rewritten from 534's text would pass
  -- by luck. These read the definition itself, the way 885:243-259 postchecks.
  v_def := pg_get_functiondef('public.admin_apply_role_template(uuid,text,text)'::regprocedure);
  IF position('_assert_may_appoint' in v_def) = 0 THEN
    v_bad := array_append(v_bad, '1304: admin_apply_role_template lost 885''s gate - the body no longer calls _assert_may_appoint');
  END IF;
  IF position('forbidden: owner only' in v_def) > 0 THEN
    v_bad := array_append(v_bad, '1304: admin_apply_role_template is back on 534''s owner-only guard');
  END IF;

  v_def := pg_get_functiondef('public.create_admin_account(uuid,uuid,uuid,text)'::regprocedure);
  IF position('forbidden: owner only' in v_def) = 0 THEN
    v_bad := array_append(v_bad, '1304: create_admin_account lost 534''s owner-only guard');
  END IF;
  IF position('_assert_may_appoint' in v_def) > 0 THEN
    v_bad := array_append(v_bad, '1304: create_admin_account carries 885''s gate - it is owner-only, with no gate');
  END IF;

  IF array_length(v_bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION USING ERRCODE = 'assert_failure',
      MESSAGE = format('1304: %s assertion(s) failed', array_length(v_bad, 1)),
      DETAIL  = array_to_string(v_bad, E'\n');
  END IF;
END
$$;

ROLLBACK;
