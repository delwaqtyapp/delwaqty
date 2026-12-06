-- Run after 691 (which requires 690). Fixtures rolled back.
-- Verifies:
--   A. a shop with NO cashier license cannot sell
--      (CASHIER_LICENSE_REQUIRED);
--   B. a shop with an active trial license CAN sell;
--   C. a shop whose only license expired 10 days ago (grace is 3 days)
--      cannot sell;
--   D. a shop whose license expired yesterday is still inside its 3-day
--      grace and CAN sell (the grace rule is the Windows POS's rule too).
--   E. a shop with a lifetime license (expires_at NULL, status active)
--      CAN sell;
--   F. a suspended merchant with NO license raises MERCHANT_SUSPENDED,
--      not CASHIER_LICENSE_REQUIRED (the suspension gate fires first).
--
-- The license rows use the 340 columns only (license_key, plan, status,
-- expires_at); grace_days defaults to 3.
-- Fixture writes below run as postgres (role 'none'); sale calls always
-- run as the merchant (role restored immediately after each write).

BEGIN;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  prod uuid := gen_random_uuid();
  v_res jsonb;
  v_err text;
  v_ok boolean;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@x.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
    VALUES (mer, own, '691 test shop', 'restaurant', 'active',30.0444,31.2357);

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (prod, mer, '691 test product', 50, 100, true);

  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);

  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  -- Fixture writes below run as postgres (role 'none'): the 479/673
  -- merchants guard refuses direct status changes as 'authenticated', and
  -- direct license-table writes belong to fixtures, not to the merchant.
  -- Sale calls always run as the merchant (role restored immediately
  -- after each write).

  -- ─── A. no license at all ────────────────────────────────────────────
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '691-A');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%CASHIER_LICENSE_REQUIRED%',
    format('691 A: a shop with no license sold anyway (err: %s)', v_err);

  -- ─── B. active trial license ─────────────────────────────────────────
  PERFORM set_config('role','none',true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (mer, '691-trial-' || left(mer::text, 8), 'trial', 'active', now() + interval '30 days');
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '691-B');
    v_ok := (v_res->>'ok')::boolean;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('691 B: a licensed shop could not sell (%s)', v_err);
  ASSERT v_ok IS TRUE, '691 B: licensed sale did not return ok';

  -- ─── C. license expired 10 days ago (past the 3-day grace) ───────────
  PERFORM set_config('role','none',true);
  UPDATE public.cashier_licenses
     SET status = 'expired', expires_at = now() - interval '10 days'
   WHERE merchant_id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '691-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%CASHIER_LICENSE_REQUIRED%',
    format('691 C: a shop past its grace sold anyway (err: %s)', v_err);

  -- ─── D. expired yesterday: still inside grace ────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.cashier_licenses
     SET status = 'expired', expires_at = now() - interval '1 day'
   WHERE merchant_id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '691-D');
    v_ok := (v_res->>'ok')::boolean;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('691 D: a shop inside its grace could not sell (%s)', v_err);
  ASSERT v_ok IS TRUE, '691 D: in-grace sale did not return ok';

  -- ─── E. lifetime license (expires_at NULL) ───────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.cashier_licenses
     SET status = 'active', expires_at = NULL
   WHERE merchant_id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '691-E');
    v_ok := (v_res->>'ok')::boolean;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('691 E: a lifetime-licensed shop could not sell (%s)', v_err);
  ASSERT v_ok IS TRUE, '691 E: lifetime-license sale did not return ok';

  -- ─── F. suspension beats the license gate ────────────────────────────
  -- No license row at all, merchant suspended: the 690 suspension gate
  -- fires first, so this must raise MERCHANT_SUSPENDED, not
  -- CASHIER_LICENSE_REQUIRED.
  PERFORM set_config('role','none',true);
  DELETE FROM public.cashier_licenses WHERE merchant_id = mer;
  UPDATE public.merchants SET status = 'suspended' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '691-F');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_SUSPENDED%',
    format('691 F: a suspended merchant with no license raised the license error instead (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
