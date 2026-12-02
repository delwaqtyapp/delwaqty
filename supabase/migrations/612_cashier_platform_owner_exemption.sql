-- 612: the platform owner's own shops hit the cashier paywall. A shop owned by
-- a platform-owner user (users.role = 'owner') should never be asked to
-- activate a cashier license or shown a trial: the owner runs the platform.
-- Exemption is keyed on the SHOP's owner being a platform-owner user, not on
-- the caller, so it holds for the owner, scoped admins and service_role alike.
-- Owner only: admins, merchants and every other shop keep the license rules.
-- cashier_license_check returns NULL (entitled) for an owner shop;
-- _cashier_has_pro and _cashier_entitlement_ok (the staff/device path via
-- _cashier_actor) return true so pro-gated extras and staff sessions work
-- there too. The signed-in-caller guard in cashier_license_check/_cashier_has_pro
-- is unchanged. Every other license path was checked: cashier_license_gate and
-- the 378 RLS policies delegate to these functions; cashier_license_issue /
-- cashier_license_validate / cashier_device_link manage or validate presented
-- license keys, not shop eligibility; _cashier_license_fill_short_code is a
-- uniqueness helper; no edge function or client gate reads cashier_licenses
-- for entitlement (the client page only lists the shop's own licenses).
-- Owner request via WhatsApp 2026-12-02 (to be reconfirmed by owner).
-- Precondition pins both live bodies (md5 of prosrc), so drift aborts the
-- migration. Re-runnable. No top-level BEGIN/COMMIT.
DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.cashier_license_check(uuid)'::regprocedure))
       <> 'fef50a3fbe158a6ae447a0eb84123c52'
     AND position('612:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.cashier_license_check(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '612 A0: cashier_license_check changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._cashier_has_pro(uuid)'::regprocedure))
       <> '659909114d4f43855ca09d21ba438f46'
     AND position('612:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public._cashier_has_pro(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '612 A0: _cashier_has_pro changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._cashier_entitlement_ok(uuid)'::regprocedure))
       <> '2dc8e1cdf819c6e4db0ee657f824d98e'
     AND position('612:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public._cashier_entitlement_ok(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '612 A0: _cashier_entitlement_ok changed since review';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.cashier_license_check(p_merchant_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 419 v2 (review #128): entitlement is an explicit ELIGIBILITY predicate
  -- over the merchant's licenses, never a status rank. Eligible:
  --   issued/active within expiry+grace (NULL expires_at = lifetime), or
  --   expired-but-inside-grace (validate's grace_until contract).
  -- 'expired' with a future/NULL expires_at is inconsistent data: it fails
  -- closed because the expired branch requires expires_at <= now().
  -- A suspended row does NOT block a merchant holding another eligible
  -- license; a merchant with only suspended/past-grace rows is denied.
  -- Security reviewer (LOW): no status oracle for arbitrary signed-in
  -- users - owner or scoped admin only; service_role calls carry no uid
  -- and pass through.
  IF auth.uid() IS NOT NULL AND NOT public.is_merchant_owner(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 612: a shop whose owner is a platform-owner user is exempt from cashier
  -- licensing entirely (owner request via WhatsApp 2026-12-02, to be
  -- reconfirmed by owner). Keyed on the shop's owner_user_id, not the
  -- caller; owner-role users only, no widening for admins or merchants.
  IF EXISTS (
    SELECT 1 FROM public.merchants m
    WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
  ) THEN
    RETURN NULL;
  END IF;
  RETURN (
    SELECT CASE
      WHEN EXISTS (
        SELECT 1 FROM public.cashier_licenses l
        WHERE l.merchant_id = p_merchant_id AND (
          (l.status IN ('issued','active')
           AND (l.expires_at IS NULL
                OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
          OR (l.status = 'expired'
              AND l.expires_at IS NOT NULL
              AND l.expires_at <= now()
              AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
      ) THEN NULL
      WHEN NOT EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = p_merchant_id)
        THEN 'LICENSE_REQUIRED'
      WHEN EXISTS (SELECT 1 FROM public.cashier_licenses l WHERE l.merchant_id = p_merchant_id AND l.status = 'suspended')
        THEN 'LICENSE_SUSPENDED'
      ELSE 'LICENSE_EXPIRED'
    END
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public._cashier_has_pro(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- LOW (reviewer follow-up): keep authenticated EXECUTE (RLS dependency)
  -- but answer only for the merchant's owner/scoped admin; other signed-in
  -- callers get false instead of a license-eligibility oracle. service_role
  -- and definer RPC callers carry no uid and pass through.
  SELECT (auth.uid() IS NULL OR public.is_merchant_owner(p_merchant_id))
     AND (
    -- 612: a shop whose owner is a platform-owner user gets pro without a
    -- license row (owner request via WhatsApp 2026-12-02, to be reconfirmed
    -- by owner). Owner-role users only.
    EXISTS (
      SELECT 1 FROM public.merchants m
      WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
    )
    OR EXISTS (
    SELECT 1 FROM public.cashier_licenses l
    WHERE l.merchant_id = p_merchant_id
      AND l.pro
      AND ((
      l.status IN ('issued','active')
      AND (l.expires_at IS NULL
           OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now())
    ) OR (
      -- flipped to expired by a validate call but still inside grace: the
      -- client's grace_until contract keeps it working until grace ends
      l.status = 'expired'
      AND l.expires_at IS NOT NULL
      AND l.expires_at <= now()
      AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()
    )  )
  ));
$function$;

CREATE OR REPLACE FUNCTION public._cashier_entitlement_ok(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 612: a shop whose owner is a platform-owner user passes entitlement
  -- without a license row (owner request via WhatsApp 2026-12-02, to be
  -- reconfirmed by owner). This is the staff/device path (via _cashier_actor):
  -- without it an owner shop's own staff would still be paywalled.
  SELECT EXISTS (
    SELECT 1 FROM public.merchants m
    WHERE m.id = p_merchant_id AND public._is_owner_uid(m.owner_user_id)
  ) OR EXISTS (
    SELECT 1 FROM public.cashier_licenses l
     WHERE l.merchant_id = p_merchant_id AND (
       (l.status IN ('issued','active')
        AND (l.expires_at IS NULL
             OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
       OR (l.status = 'expired'
           AND l.expires_at IS NOT NULL
           AND l.expires_at <= now()
           AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now())))
$function$;
