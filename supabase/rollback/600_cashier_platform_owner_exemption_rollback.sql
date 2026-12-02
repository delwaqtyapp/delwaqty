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
$function$
;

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
     AND EXISTS (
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
  );
$function$
;

CREATE OR REPLACE FUNCTION public._cashier_entitlement_ok(p_merchant_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.cashier_licenses l
     WHERE l.merchant_id = p_merchant_id AND (
       (l.status IN ('issued','active')
        AND (l.expires_at IS NULL
             OR l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now()))
       OR (l.status = 'expired'
           AND l.expires_at IS NOT NULL
           AND l.expires_at <= now()
           AND l.expires_at + (COALESCE(l.grace_days,0) || ' days')::interval > now())))
$function$
;
