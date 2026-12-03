-- 650: server-side resolver for the cashier-staff-login edge function.
--
-- Staff auth emails are random (staff_<uuid>@delwaqty.app, 444), so a staff
-- login (merchant_id, username) must be mapped to the auth email on the
-- server. This function is callable by the SERVICE ROLE ONLY: it hands an
-- email to the edge function, never to a client.
--
-- It returns a row only when the person could really sign in right now:
-- staff_accounts flag on, shop live and entitled, staff row active and past
-- the first-password change, account active. Every other case returns no
-- row, so the edge function cannot tell "no such user" from "disabled".
--
-- Also adds the case-insensitive unique username index (#1460).
-- Idempotent. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF to_regclass('public.merchant_staff') IS NULL
     OR to_regprocedure('public.feature_enabled(text)') IS NULL
     OR to_regprocedure('public._cashier_entitlement_ok(uuid)') IS NULL THEN
    RAISE EXCEPTION '650 A0: 442/471 staff foundation missing';
  END IF;
END $a0$;

-- #1460: staff usernames are unique per shop CASE-INSENSITIVELY. 442 made
-- (merchant_id, username) unique case-sensitively, so 'Ali' and 'ali' could
-- coexist and make a login a coin flip. This must go in before duplicates
-- exist; if any do, stop and have them renamed first.
DO $dup$
DECLARE v_n integer;
BEGIN
  SELECT count(*) INTO v_n FROM (
    SELECT 1 FROM public.merchant_staff
     GROUP BY merchant_id, lower(username) HAVING count(*) > 1) d;
  IF v_n > 0 THEN
    RAISE EXCEPTION '650: % shop(s) have staff usernames that differ only by case; rename them first', v_n;
  END IF;
END $dup$;

CREATE UNIQUE INDEX IF NOT EXISTS merchant_staff_username_ci_key
  ON public.merchant_staff (merchant_id, lower(username));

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
