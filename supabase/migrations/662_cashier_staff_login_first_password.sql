-- 662: first-password flow on the till (rewrites 650's cashier_staff_login_resolve).
--
-- 650 returned NULL for a staff row with must_change_password = true, so the
-- till answered the generic 401 and a newly created staff member could never
-- get a session, never reach staff_password_changed (444), and so could never
-- sign in. This version returns that row too, with the flag:
--   {email, staff_id, must_change_password}
-- The edge function puts must_change_password into the 200 body ONLY after
-- GoTrue accepted the password, so it adds no oracle: unknown, disabled,
-- not-entitled and wrong-password cases still look identical.
--
-- Why this is safe: _cashier_actor (471) requires NOT must_change_password, so
-- a session in this state is refused by every cashier RPC. It can change its
-- own password and nothing else, the same state GoTrue already gives the
-- mobile staff app.
--
-- Everything else in the function is unchanged from 650: same gates (flag,
-- shop live and entitled, staff active, account active), same case-insensitive
-- lookup, same service_role-only ACL.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF to_regprocedure('public.cashier_staff_login_resolve(uuid, text)') IS NULL THEN
    RAISE EXCEPTION '662 A0: 650 not applied';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.cashier_staff_login_resolve(p_merchant_id uuid, p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $f$
DECLARE
  v_email text;
  v_staff uuid;
  v_must boolean;
BEGIN
  IF p_merchant_id IS NULL OR p_username IS NULL
     OR char_length(btrim(p_username)) NOT BETWEEN 1 AND 64 THEN
    RETURN NULL;
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RETURN NULL;
  END IF;
  SELECT u.email, s.id, s.must_change_password INTO v_email, v_staff, v_must
    FROM public.merchant_staff s
    JOIN public.merchants m ON m.id = s.merchant_id
    JOIN public.users pu ON pu.id = s.user_id
    JOIN auth.users u ON u.id = s.user_id
   WHERE s.merchant_id = p_merchant_id
     AND lower(s.username) = lower(btrim(p_username))
     AND s.is_active
     AND m.status NOT IN ('suspended', 'rejected')
     AND pu.account_status = 'active'
     AND public._cashier_entitlement_ok(p_merchant_id);
  IF v_email IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN jsonb_build_object('email', v_email, 'staff_id', v_staff,
                            'must_change_password', COALESCE(v_must, false));
END;
$f$;
-- ACL stays exactly as 650 set it: service_role only.
REVOKE ALL ON FUNCTION public.cashier_staff_login_resolve(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cashier_staff_login_resolve(uuid, text) TO service_role;

-- Post-check: the ACL did not move.
DO $post$
BEGIN
  IF has_function_privilege('anon', 'public.cashier_staff_login_resolve(uuid,text)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.cashier_staff_login_resolve(uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.cashier_staff_login_resolve(uuid,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '662 post-check: cashier_staff_login_resolve ACL moved';
  END IF;
END $post$;
