-- 725: promo codes POSTPONED until after launch (owner decision 2026-12-04 08:01).
-- Promo/coupon codes must not be usable at launch. Offers stay; only the
-- promo/coupon-code paths go. Nothing is deleted (AGENTS.md 12.1: the coupon
-- system is dormant infrastructure for a post-launch capability): the code,
-- the tables and the rows stay, and every path is gated behind one flag.
--
--   platform_settings.promo_codes_enabled  boolean, DEFAULT false.
--   promo_codes_enabled()  helper the app and the gates read.
--   apply_coupon / redeem_coupon / validate_promo  return PROMO_POSTPONED /
--     promo_postponed / postponed while the flag is off. redeem_coupon is the
--     server checkout path (create_order calls it), so no order can redeem a
--     code from any client while the flag is off.
--   coupons / promo_codes SELECT policies now also require the flag, so the
--     app's coupon reads (available coupons, validate-by-code, merchant list)
--     return nothing while the flag is off. Admin manage policies untouched.
-- Re-enabling after launch is one UPDATE of the flag; the checkout /
-- rewards / home coupon UI reads the same flag and reappears on its own.
-- Re-runnable. No top-level BEGIN/COMMIT.

DO $a0_725$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.apply_coupon(text,numeric)'::regprocedure)
     <> '32c7036837fb1a744c7f53d7f6950df4' THEN
    RAISE EXCEPTION '725 aborted: apply_coupon pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.redeem_coupon(text,uuid)'::regprocedure)
     <> 'a1027c5ca1c0769acf154c10591947e3' THEN
    RAISE EXCEPTION '725 aborted: redeem_coupon pre-image md5 mismatch - re-pin from prod';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.validate_promo(text,uuid,double precision)'::regprocedure)
     <> '12479e5bf4f04ca2c6f9f0fd47c4ba32' THEN
    RAISE EXCEPTION '725 aborted: validate_promo pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$a0_725$;

ALTER TABLE public.platform_settings
  ADD COLUMN IF NOT EXISTS promo_codes_enabled boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION public.promo_codes_enabled()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT coalesce((SELECT promo_codes_enabled FROM public.platform_settings WHERE id = 'default'), false);
$$;

REVOKE ALL ON FUNCTION public.promo_codes_enabled() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.promo_codes_enabled() TO authenticated;

CREATE OR REPLACE FUNCTION public.redeem_coupon(p_coupon_code text, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_coupon public.coupons%ROWTYPE;
  v_coupon_id uuid;
BEGIN
  IF NOT public.promo_codes_enabled() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'promo_postponed');
  END IF;
  -- Self-only: a redemption binds the caller's identity; no anon or
  -- cross-account redemption (prevents usage burn, targeted blocking and
  -- the redeemed-or-not oracle).
  IF auth.uid() IS NULL OR p_user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;

  SELECT * INTO v_coupon FROM public.coupons WHERE code = btrim(p_coupon_code);
  IF v_coupon.id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'coupon_not_found');
  END IF;

  -- Fast-path calm duplicate; the definitive check is the ON CONFLICT below.
  IF EXISTS (
    SELECT 1 FROM public.coupon_redemptions r
    WHERE r.coupon_id = v_coupon.id AND r.user_id = p_user_id
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'already_redeemed');
  END IF;

  -- 415 (load-test finding, review pass): atomic gate. ALL mutable
  -- conditions (is_active, expiry, usage limit) are evaluated inside this
  -- single guarded UPDATE while holding the row lock, so a concurrent
  -- deactivation or expiry change cannot slip a redemption through, and
  -- concurrent redemptions cannot overshoot usage_limit.
  v_coupon_id := v_coupon.id;

  UPDATE public.coupons
  SET used_count = COALESCE(used_count, 0) + 1
  WHERE id = v_coupon_id
    AND is_active
    AND (expires_at IS NULL OR expires_at >= now())
    AND (usage_limit IS NULL OR COALESCE(used_count, 0) < usage_limit)
  RETURNING * INTO v_coupon;
  IF NOT FOUND THEN
    -- No row matched: RETURNING leaves v_coupon all-NULL, so re-read by the
    -- saved id to report which condition failed, preserving the pre-415
    -- reason strings.
    SELECT * INTO v_coupon FROM public.coupons WHERE id = v_coupon_id;
    IF NOT v_coupon.is_active THEN
      RETURN jsonb_build_object('success', false, 'reason', 'coupon_inactive');
    END IF;
    IF v_coupon.expires_at IS NOT NULL AND v_coupon.expires_at < now() THEN
      RETURN jsonb_build_object('success', false, 'reason', 'coupon_expired');
    END IF;
    RETURN jsonb_build_object('success', false, 'reason', 'usage_limit_reached');
  END IF;

  -- 415 (review): calm same-user duplicate. A concurrent same-user call can
  -- pass the EXISTS pre-check; ON CONFLICT turns its 23505 into a calm
  -- already_redeemed, and its increment is compensated so used_count stays
  -- exact. UNIQUE(coupon_id, user_id) is unchanged. Discount metadata below
  -- comes from v_coupon as RETURNED by the locked-row UPDATE (review 7c336e7e),
  -- not from the pre-lock read.
  INSERT INTO public.coupon_redemptions (coupon_id, user_id)
  VALUES (v_coupon_id, p_user_id)
  ON CONFLICT (coupon_id, user_id) DO NOTHING;
  IF NOT FOUND THEN
    UPDATE public.coupons
    SET used_count = GREATEST(COALESCE(used_count, 0) - 1, 0)
    WHERE id = v_coupon_id;
    RETURN jsonb_build_object('success', false, 'reason', 'already_redeemed');
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'coupon_id', v_coupon.id,
    'discount_type', v_coupon.discount_type,
    'discount_value', v_coupon.discount_value,
    'minimum_order', v_coupon.minimum_order,
    'maximum_discount', v_coupon.maximum_discount,
    'merchant_id', v_coupon.merchant_id
  );
END;
$function$
;

CREATE OR REPLACE FUNCTION public.apply_coupon(p_code text, p_order_total numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  c public.coupons;
  v_discount numeric;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF NOT public.promo_codes_enabled() THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PROMO_POSTPONED');
  END IF;
  SELECT * INTO c FROM public.coupons WHERE code = p_code FOR UPDATE;
  IF c IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND'); END IF;
  IF NOT c.is_active THEN RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE'); END IF;
  IF c.expires_at IS NOT NULL AND c.expires_at < now() THEN RETURN jsonb_build_object('ok', false, 'reason', 'EXPIRED'); END IF;
  IF c.minimum_order IS NOT NULL AND p_order_total < c.minimum_order THEN RETURN jsonb_build_object('ok', false, 'reason', 'BELOW_MINIMUM'); END IF;
  IF c.usage_limit IS NOT NULL AND c.used_count >= c.usage_limit THEN RETURN jsonb_build_object('ok', false, 'reason', 'USAGE_EXHAUSTED'); END IF;
  IF c.discount_type = 'percentage' THEN v_discount := p_order_total * (c.discount_value / 100); IF c.maximum_discount IS NOT NULL AND v_discount > c.maximum_discount THEN v_discount := c.maximum_discount; END IF; ELSIF c.discount_type = 'fixed' THEN v_discount := c.discount_value; IF v_discount > p_order_total THEN v_discount := p_order_total; END IF; ELSE RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_DISCOUNT_TYPE'); END IF;
  UPDATE public.coupons SET used_count = used_count + 1 WHERE id = c.id;
  RETURN jsonb_build_object('ok', true, 'computed_discount', v_discount);
END;
$function$
;

CREATE OR REPLACE FUNCTION public.validate_promo(p_code text, p_user_id uuid, p_fare double precision)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
  pc promo_codes%ROWTYPE;
  used INTEGER;
  discount DECIMAL(10,2);
BEGIN
  IF NOT public.promo_codes_enabled() THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'postponed');
  END IF;
  SELECT * INTO pc FROM promo_codes
    WHERE code = upper(p_code) AND is_active = true
      AND (valid_until IS NULL OR valid_until > NOW())
      AND valid_from <= NOW();
  IF NOT FOUND THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'invalid');
  END IF;
  IF pc.min_fare > p_fare THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'min_fare');
  END IF;
  IF pc.usage_limit IS NOT NULL AND pc.used_count >= pc.usage_limit THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'exhausted');
  END IF;
  SELECT COUNT(*) INTO used FROM promo_redemptions
    WHERE promo_id = pc.id AND user_id = p_user_id;
  IF used >= pc.per_user_limit THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'already_used');
  END IF;
  IF pc.discount_type = 'percentage' THEN
    discount := (p_fare * pc.discount_value / 100)::DECIMAL(10,2);
  ELSE
    discount := pc.discount_value;
  END IF;
  IF pc.max_discount IS NOT NULL THEN
    discount := LEAST(discount, pc.max_discount);
  END IF;
  discount := LEAST(discount, p_fare::DECIMAL(10,2));
  RETURN jsonb_build_object('valid', true, 'discount', discount, 'promo_id', pc.id);
END;
$function$
;

DROP POLICY IF EXISTS "coupons authenticated read" ON public.coupons;
CREATE POLICY "coupons authenticated read" ON public.coupons
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (is_active = true AND public.promo_codes_enabled());

DROP POLICY IF EXISTS "promo authenticated read" ON public.promo_codes;
CREATE POLICY "promo authenticated read" ON public.promo_codes
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (is_active = true AND public.promo_codes_enabled());

DO $verify725$
DECLARE
  v_qual text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'promo_codes_enabled') THEN
    RAISE EXCEPTION '725 verify: platform_settings.promo_codes_enabled missing';
  END IF;
  IF public.promo_codes_enabled() IS NOT FALSE THEN
    RAISE EXCEPTION '725 verify: promo_codes_enabled() must default to false';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.redeem_coupon(text,uuid)'::regprocedure)
     <> '7c5b966895cf4762547cff9a017f6eac' THEN
    RAISE EXCEPTION '725 verify: redeem_coupon was not replaced by the 725 body';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.apply_coupon(text,numeric)'::regprocedure)
     <> '60411251aad08300e0e1305158c486b3' THEN
    RAISE EXCEPTION '725 verify: apply_coupon was not replaced by the 725 body';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc
       WHERE oid = 'public.validate_promo(text,uuid,double precision)'::regprocedure)
     <> '7a9dd08a9f7339134b0dfd26910d1dd3' THEN
    RAISE EXCEPTION '725 verify: validate_promo was not replaced by the 725 body';
  END IF;
  SELECT pg_get_expr(polqual, polrelid) INTO v_qual FROM pg_policy
   WHERE polrelid = 'public.coupons'::regclass AND polname = 'coupons authenticated read';
  IF v_qual IS NULL OR position('promo_codes_enabled' IN v_qual) = 0 THEN
    RAISE EXCEPTION '725 verify: coupons read policy lost the promo flag';
  END IF;
  SELECT pg_get_expr(polqual, polrelid) INTO v_qual FROM pg_policy
   WHERE polrelid = 'public.promo_codes'::regclass AND polname = 'promo authenticated read';
  IF v_qual IS NULL OR position('promo_codes_enabled' IN v_qual) = 0 THEN
    RAISE EXCEPTION '725 verify: promo_codes read policy lost the promo flag';
  END IF;
END
$verify725$;
