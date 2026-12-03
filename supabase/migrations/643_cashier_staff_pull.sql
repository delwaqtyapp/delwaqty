-- 643: cashier staff pull (backlog step 8, server half).
--
-- The Windows till lists its own shop's staff for the sign-in screen, for
-- offline sale attribution and for "who is on shift". One read-only RPC:
--   cashier_staff_pull(p_merchant_id, p_device_id, p_device_secret)
--
-- Gate: 471's _cashier_actor with a REQUIRED verified device (same shape as
-- 631 cashier_sync_push). No flag is asked of the caller: every live actor of
-- an entitled shop on a verified till may read the roster. Every failure is
-- one generic NOT_ALLOWED (no oracle; unknown or foreign shop, bad device,
-- suspended shop, missing plan row all look the same).
--
-- Scope:
--   * only p_merchant_id's rows, so no other shop is ever returned;
--   * a branch-bound actor or device sees only that branch's staff plus
--     all-branch managers (branch_id NULL); an unbound owner sees all;
--   * the master flag staff_accounts is DARK by default. While it is off the
--     RPC returns an empty list (not an error) so a till built against it
--     keeps working.
-- Returned per person: id, username, full_name, role, branch_id, is_active,
-- must_change_password and flags (effective, role ceiling applied; the raw
-- permissions jsonb is not returned). NEVER returned: user_id, phone, auth email, any secret.
--
-- Read-only: no audit row. Idempotent. No top-level BEGIN/COMMIT.

-- A0: the pieces this builds on must exist.
DO $a0$
BEGIN
  IF to_regprocedure('public._cashier_actor(uuid, text, uuid, text, boolean)') IS NULL
     OR to_regprocedure('public._cashier_effective_flags(text, jsonb, jsonb)') IS NULL
     OR to_regprocedure('public.feature_enabled(text)') IS NULL
     OR to_regclass('public.merchant_staff') IS NULL THEN
    RAISE EXCEPTION '643 A0: 442/471 staff and actor foundation missing';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.cashier_staff_pull(
  p_merchant_id uuid,
  p_device_id uuid,
  p_device_secret text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  a public.cashier_actor_t;
  v_rows jsonb;
BEGIN
  -- 643: raises NOT_ALLOWED for anything but a live actor + entitled shop +
  -- verified device. Required device, no flag.
  a := public._cashier_actor(p_merchant_id, NULL, p_device_id, p_device_secret, true);

  IF NOT public.feature_enabled('staff_accounts') THEN
    RETURN jsonb_build_object('staff', '[]'::jsonb, 'enabled', false);
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', s.id,
           'username', s.username,
           'full_name', s.full_name,
           'role', s.role,
           'branch_id', s.branch_id,
           'is_active', s.is_active,
           'must_change_password', s.must_change_password,
           'flags', public._cashier_effective_flags(s.role, s.permissions, '{}'::jsonb)
         ) ORDER BY s.full_name, s.id), '[]'::jsonb)
    INTO v_rows
    FROM public.merchant_staff s
   WHERE s.merchant_id = p_merchant_id
     AND (a.branch_id IS NULL OR s.branch_id = a.branch_id
          OR (s.branch_id IS NULL AND s.role = 'branch_manager'));

  RETURN jsonb_build_object('staff', v_rows, 'enabled', true);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_staff_pull(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_staff_pull(uuid, uuid, text) TO authenticated;
