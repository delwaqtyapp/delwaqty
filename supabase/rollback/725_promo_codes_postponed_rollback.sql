-- Rollback for 725: promo codes are usable again as before 725.
--
-- WARNING: after this rollback coupons can be redeemed at checkout again -
-- that is the pre-725 behaviour, restored deliberately. Only roll back if
-- the owner has decided to un-postpone promo codes.
--
-- Both directions are pinned: each body being replaced must be the 725 body,
-- and each restored body must hash back to the pinned pre-image. Run as the
-- migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback725$
DECLARE
  v_src text;
  v_ac_old text := $fn$CREATE OR REPLACE FUNCTION public.apply_coupon(p_code text, p_order_total numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$ DECLARE c public.coupons; v_discount numeric; BEGIN IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED'); END IF; SELECT * INTO c FROM public.coupons WHERE code = p_code FOR UPDATE; IF c IS NULL THEN RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND'); END IF; IF NOT c.is_active THEN RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE'); END IF; IF c.expires_at IS NOT NULL AND c.expires_at < now() THEN RETURN jsonb_build_object('ok', false, 'reason', 'EXPIRED'); END IF; IF c.minimum_order IS NOT NULL AND p_order_total < c.minimum_order THEN RETURN jsonb_build_object('ok', false, 'reason', 'BELOW_MINIMUM'); END IF; IF c.usage_limit IS NOT NULL AND c.used_count >= c.usage_limit THEN RETURN jsonb_build_object('ok', false, 'reason', 'USAGE_EXHAUSTED'); END IF; IF c.discount_type = 'percentage' THEN v_discount := p_order_total * (c.discount_value / 100); IF c.maximum_discount IS NOT NULL AND v_discount > c.maximum_discount THEN v_discount := c.maximum_discount; END IF; ELSIF c.discount_type = 'fixed' THEN v_discount := c.discount_value; IF v_discount > p_order_total THEN v_discount := p_order_total; END IF; ELSE RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_DISCOUNT_TYPE'); END IF; UPDATE public.coupons SET used_count = used_count + 1 WHERE id = c.id; RETURN jsonb_build_object('ok', true, 'computed_discount', v_discount); END; $function$
;$fn$;
  v_rc_old text := $fn$CREATE OR REPLACE FUNCTION public.redeem_coupon(p_coupon_code text, p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_coupon public.coupons%ROWTYPE;
  v_coupon_id uuid;
BEGIN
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
;$fn$;
  v_vp_old text := $fn$CREATE OR REPLACE FUNCTION public.validate_promo(p_code text, p_user_id uuid, p_fare double precision)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
  pc promo_codes%ROWTYPE;
  used INTEGER;
  discount DECIMAL(10,2);
BEGIN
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
;$fn$;
BEGIN
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.apply_coupon(text,numeric)'::regprocedure);
  IF md5(v_src) = '32c7036837fb1a744c7f53d7f6950df4' THEN
    RAISE NOTICE '725 rollback: apply_coupon already rolled back';
  ELSIF md5(v_src) <> '60411251aad08300e0e1305158c486b3' THEN
    RAISE EXCEPTION '725 rollback: apply_coupon body (md5 %) is not the 725 body (%); review by hand', md5(v_src), '60411251aad08300e0e1305158c486b3';
  ELSE
    EXECUTE v_ac_old;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.apply_coupon(text,numeric)'::regprocedure);
    IF md5(v_src) <> '32c7036837fb1a744c7f53d7f6950df4' OR length(v_src) <> 1416 THEN
      RAISE EXCEPTION '725 rollback: apply_coupon restore failed (md5 %, length %)', md5(v_src), length(v_src);
    END IF;
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.redeem_coupon(text,uuid)'::regprocedure);
  IF md5(v_src) = 'a1027c5ca1c0769acf154c10591947e3' THEN
    RAISE NOTICE '725 rollback: redeem_coupon already rolled back';
  ELSIF md5(v_src) <> '7c5b966895cf4762547cff9a017f6eac' THEN
    RAISE EXCEPTION '725 rollback: redeem_coupon body (md5 %) is not the 725 body (%); review by hand', md5(v_src), '7c5b966895cf4762547cff9a017f6eac';
  ELSE
    EXECUTE v_rc_old;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.redeem_coupon(text,uuid)'::regprocedure);
    IF md5(v_src) <> 'a1027c5ca1c0769acf154c10591947e3' OR length(v_src) <> 3294 THEN
      RAISE EXCEPTION '725 rollback: redeem_coupon restore failed (md5 %, length %)', md5(v_src), length(v_src);
    END IF;
  END IF;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.validate_promo(text,uuid,double precision)'::regprocedure);
  IF md5(v_src) = '12479e5bf4f04ca2c6f9f0fd47c4ba32' THEN
    RAISE NOTICE '725 rollback: validate_promo already rolled back';
  ELSIF md5(v_src) <> '7a9dd08a9f7339134b0dfd26910d1dd3' THEN
    RAISE EXCEPTION '725 rollback: validate_promo body (md5 %) is not the 725 body (%); review by hand', md5(v_src), '7a9dd08a9f7339134b0dfd26910d1dd3';
  ELSE
    EXECUTE v_vp_old;
    v_src := (SELECT prosrc FROM pg_proc WHERE oid = 'public.validate_promo(text,uuid,double precision)'::regprocedure);
    IF md5(v_src) <> '12479e5bf4f04ca2c6f9f0fd47c4ba32' OR length(v_src) <> 1243 THEN
      RAISE EXCEPTION '725 rollback: validate_promo restore failed (md5 %, length %)', md5(v_src), length(v_src);
    END IF;
  END IF;

  DROP POLICY IF EXISTS "coupons authenticated read" ON public.coupons;
  CREATE POLICY "coupons authenticated read" ON public.coupons
    AS PERMISSIVE FOR SELECT TO authenticated
    USING (is_active = true);
  DROP POLICY IF EXISTS "promo authenticated read" ON public.promo_codes;
  CREATE POLICY "promo authenticated read" ON public.promo_codes
    AS PERMISSIVE FOR SELECT TO authenticated
    USING (is_active = true);

  DROP FUNCTION IF EXISTS public.promo_codes_enabled();
  ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS promo_codes_enabled;
END
$rollback725$;
