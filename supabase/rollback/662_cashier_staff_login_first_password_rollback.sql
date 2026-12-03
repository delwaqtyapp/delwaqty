-- Rollback for 662: put 650's cashier_staff_login_resolve body back (a staff row with
-- must_change_password resolves to NULL again, so such staff cannot sign in on the till).
-- The ACL stays service_role only.
--
-- ALSO REMOVE the 662 test line from the CI list, in the same change:
--   sed -i '/662_cashier_staff_login_first_password_test/d' .github/workflows/ci.yml
-- and restore the 650 test assertion that a must_change_password staff row resolves to NULL.
DO $r$
BEGIN
  IF position('must_change_password' in (SELECT prosrc FROM pg_proc
        WHERE oid = 'public.cashier_staff_login_resolve(uuid, text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '662 rollback: 662 not applied';
  END IF;
END $r$;

CREATE OR REPLACE FUNCTION public.cashier_staff_login_resolve(p_merchant_id uuid, p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $f$
DECLARE
  v_email text;
  v_staff uuid;
BEGIN
  IF p_merchant_id IS NULL OR p_username IS NULL
     OR char_length(btrim(p_username)) NOT BETWEEN 1 AND 64 THEN
    RETURN NULL;
  END IF;
  IF NOT public.feature_enabled('staff_accounts') THEN
    RETURN NULL;
  END IF;
  SELECT u.email, s.id INTO v_email, v_staff
    FROM public.merchant_staff s
    JOIN public.merchants m ON m.id = s.merchant_id
    JOIN public.users pu ON pu.id = s.user_id
    JOIN auth.users u ON u.id = s.user_id
   WHERE s.merchant_id = p_merchant_id
     AND lower(s.username) = lower(btrim(p_username))
     AND s.is_active
     AND NOT s.must_change_password
     AND m.status NOT IN ('suspended', 'rejected')
     AND pu.account_status = 'active'
     AND public._cashier_entitlement_ok(p_merchant_id);
  IF v_email IS NULL THEN
    RETURN NULL;
  END IF;
  RETURN jsonb_build_object('email', v_email, 'staff_id', v_staff);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_staff_login_resolve(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cashier_staff_login_resolve(uuid, text) TO service_role;
