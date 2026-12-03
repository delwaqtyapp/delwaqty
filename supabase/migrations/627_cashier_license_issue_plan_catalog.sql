-- 627: cashier_license_issue validates p_plan against the plan catalog (624).
--
-- The function carried a hardcoded whitelist of six plans. 624 added
-- core_bimonthly to public.cashier_plans and made the catalog the one place a
-- plan is described, but the whitelist was never widened: issuing a
-- core_bimonthly license - a plan the catalog sells at 180 EGP - failed with
-- "Invalid plan core_bimonthly". Any future plan would drift the same way, and
-- nothing would notice until a shop tried to buy it.
--
-- The vocabulary now comes from the catalog, so a plan the catalog lists is a
-- plan this function can issue, and a plan it does not list is refused:
--   - no row            -> 'Invalid plan <name>'        (deny)
--   - row, not on sale  -> 'PLAN_NOT_AVAILABLE:<name>'  (deny, except trial,
--                          which the shop issues itself and is deliberately
--                          is_active = false)
-- The paid-plans-need-a-country-admin gate, the merchant scope check, the
-- one-trial-per-shop rule and the key generation are unchanged.
--
-- The term comes from the catalog's months: 12 months stays 365 days, the
-- value every annual license issued so far used; NULL months is the lifetime
-- plan. An explicit p_days still wins, bounded to 1..400 as before.
--
-- Idempotent. No top-level BEGIN/COMMIT.

DO $pre$
DECLARE
  v_md5 text;
BEGIN
  IF to_regclass('public.cashier_plans') IS NULL THEN
    RAISE EXCEPTION '627 precondition failed: 624 cashier_plans missing';
  END IF;
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.cashier_license_issue(uuid,text,integer,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '94f9c980ae1f371da66db8b67a7ad58a' THEN
    RAISE EXCEPTION '627 precondition failed: cashier_license_issue body drifted (%)', v_md5;
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.cashier_license_issue(p_merchant_id uuid, p_plan text, p_days integer DEFAULT NULL::integer, p_pro boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_days integer;
  v_months integer;
  v_active boolean;
  v_code text;
  v_id uuid;
  v_expires timestamptz;
  v_pro boolean;
  v_try integer := 0;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authenticated'; END IF;
  -- 627: the plan vocabulary lives in the catalog (624), never in this function.
  SELECT p.months, p.is_active INTO v_months, v_active
    FROM public.cashier_plans p
   WHERE p.plan = p_plan;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invalid plan %', p_plan;
  END IF;
  -- trial is issued by the shop itself and is deliberately not for sale; every
  -- other plan must be on sale to be issued.
  IF p_plan <> 'trial' AND NOT COALESCE(v_active, false) THEN
    RAISE EXCEPTION 'PLAN_NOT_AVAILABLE:%', p_plan;
  END IF;
  IF p_plan <> 'trial' AND NOT public._is_country_admin_uid(auth.uid()) THEN
    RAISE EXCEPTION 'PAID_PLANS_REQUIRE_ADMIN';
  END IF;
  IF NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  v_pro := COALESCE(p_pro, p_plan = 'trial');
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext(p_merchant_id::text)::bigint);
  IF p_plan = 'trial' AND EXISTS (
    SELECT 1 FROM public.cashier_licenses l
    WHERE l.merchant_id = p_merchant_id AND l.plan = 'trial') THEN
    RAISE EXCEPTION 'TRIAL_ALREADY_USED';
  END IF;
  IF p_plan = 'trial' THEN
    v_days := 30;
  ELSE
    IF p_days IS NOT NULL AND (p_days < 1 OR p_days > 400) THEN
      RAISE EXCEPTION 'INVALID_DAYS';
    END IF;
    v_days := COALESCE(p_days, CASE
      WHEN v_months IS NULL THEN NULL
      WHEN v_months = 12 THEN 365
      ELSE v_months * 30 END);
  END IF;
  v_expires := CASE WHEN v_days IS NULL THEN NULL ELSE now() + (v_days || ' days')::interval END;
  v_id := gen_random_uuid();
  -- 12 random digits from a CSPRNG-backed uuid (60 bits mod 10^12), bounded retry.
  LOOP
    v_try := v_try + 1;
    v_code := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 14, 15))::bit(60)::bigint
                    % 1000000000000)::text, 12, '0');
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.cashier_licenses WHERE short_code = v_code OR license_key = v_code);
    IF v_try >= 5 THEN RAISE EXCEPTION 'KEY_GENERATION_FAILED'; END IF;
  END LOOP;
  INSERT INTO public.cashier_licenses (id, merchant_id, license_key, short_code, plan, pro, status, expires_at, created_by)
  VALUES (v_id, p_merchant_id, v_code, v_code, p_plan, v_pro,
          CASE WHEN p_plan = 'trial' THEN 'active' ELSE 'issued' END,
          v_expires, v_uid);
  INSERT INTO public.cashier_license_events (license_id, kind, detail)
  VALUES (v_id, 'issued', jsonb_build_object('plan', p_plan, 'pro', v_pro, 'expires_at', v_expires));
  RETURN jsonb_build_object('ok', true, 'license_id', v_id,
                            'license_key', public._cashier_format_code(v_code),
                            'short_code', v_code,
                            'plan', p_plan, 'pro', v_pro, 'expires_at', v_expires);
END;
$function$;

DO $post$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.cashier_license_issue(uuid,text,integer,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '29ab3a9c30c602d01195645f9d976ae7' THEN
    RAISE EXCEPTION '627 post-check failed: unexpected body (%)', v_md5;
  END IF;
  -- The catalog is the vocabulary: every plan row must be accepted by the
  -- pre-check above, so the function must no longer mention a plan list.
  IF EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid = 'public.cashier_license_issue(uuid,text,integer,boolean)'::regprocedure
              AND p.prosrc LIKE '%core_semiannual%') THEN
    RAISE EXCEPTION '627 post-check failed: hardcoded plan list still present';
  END IF;
END
$post$;
