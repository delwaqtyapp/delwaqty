-- 635: cashier_license_issue issues a trial without reading the plan catalog.
--
-- 627 made the catalog the one place a plan is described, which is right for
-- every plan a shop buys. The trial is the exception: the shop issues it
-- itself, its term is fixed at 30 days in this function, and its only catalog
-- row is the limits carrier. That row is seeded by 629, which sorts AFTER 627,
-- so a database migrated only to 627 (or one where the row is missing) cannot
-- issue a trial at all - the function answers "Invalid plan trial".
--
-- This branches the trial first: 30-day term, no catalog read, no is_active
-- check. Every other plan stays on the 627 catalog path with the same error
-- strings and the same order (Invalid plan -> PLAN_NOT_AVAILABLE ->
-- PAID_PLANS_REQUIRE_ADMIN). The merchant scope check, the advisory lock, the
-- one-trial-per-shop rule and the key generation are unchanged, and trial
-- keeps its existing exemptions (no admin gate, no is_active requirement).
--
-- Idempotent. No top-level BEGIN/COMMIT. 627 is not edited.

DO $pre$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.cashier_license_issue(uuid,text,integer,boolean)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '29ab3a9c30c602d01195645f9d976ae7' THEN
    RAISE EXCEPTION '635 precondition failed: cashier_license_issue body drifted (%)', v_md5;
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
  -- 635: the trial never touches the catalog. Its term is fixed here and the
  -- shop issues it itself, so a missing or inactive 'trial' row cannot block it.
  IF p_plan = 'trial' THEN
    v_days := 30;
  ELSE
    -- 627: the plan vocabulary lives in the catalog (624), never in this function.
    SELECT p.months, p.is_active INTO v_months, v_active
      FROM public.cashier_plans p
     WHERE p.plan = p_plan;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invalid plan %', p_plan;
    END IF;
    IF NOT COALESCE(v_active, false) THEN
      RAISE EXCEPTION 'PLAN_NOT_AVAILABLE:%', p_plan;
    END IF;
    IF NOT public._is_country_admin_uid(auth.uid()) THEN
      RAISE EXCEPTION 'PAID_PLANS_REQUIRE_ADMIN';
    END IF;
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
  IF p_plan <> 'trial' THEN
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
  IF v_md5 IS DISTINCT FROM 'b963cdf793781c20f6d7e227031656d8' THEN
    RAISE EXCEPTION '635 post-check failed: unexpected body (%s)', v_md5;
  END IF;
END
$post$;
