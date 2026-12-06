-- Run after 692 (which requires 690 + 691). Fixtures rolled back.
-- Verifies:
--   A. cash sale with tendered == total stores tendered and change 0;
--   B. cash sale with tendered > total stores change = tendered - total;
--   C. cash sale with tendered < total is refused (CASH_TENDERED_SHORT)
--      and nothing is recorded;
--   D. cash sale with no tendered still works (old clients) and stores
--      NULLs;
--   E. a transfer sale ignores tendered (it is a cash-only concept).
--
-- The shop carries an active trial license (691 gate) and an account
-- override commission rule (rate 3), so the only thing under test is 692.

BEGIN;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  prod uuid := gen_random_uuid();
  v_res jsonb;
  v_err text;
  v_ok boolean;
  v_sale uuid;
  v_t numeric;
  v_c numeric;
  v_n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@x.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
    VALUES (mer, own, '692 test shop', 'restaurant', 'active',30.0444,31.2357);

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (prod, mer, '692 test product', 50, 100, true);

  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);

  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (mer, '692-trial-' || left(mer::text, 8), 'trial', 'active', now() + interval '30 days');

  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- ─── A. exact cash ───────────────────────────────────────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 2)),
      0, 'cash', NULL, NULL, '692-A', 100);
    v_ok := (v_res->>'ok')::boolean;
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('692 A: exact cash failed (%s)', v_err);
  ASSERT v_ok IS TRUE, '692 A: sale did not return ok';
  SELECT cash_tendered, cash_change INTO v_t, v_c FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_t = 100, format('692 A: tendered is %s, expected 100', v_t);
  ASSERT v_c = 0, format('692 A: change is %s, expected 0', v_c);

  -- ─── B. overpay: change 50 ───────────────────────────────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 2)),
      0, 'cash', NULL, NULL, '692-B', 150);
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('692 B: overpay failed (%s)', v_err);
  SELECT cash_tendered, cash_change INTO v_t, v_c FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_t = 150 AND v_c = 50,
    format('692 B: tendered/change are %s/%s, expected 150/50', v_t, v_c);

  -- ─── C. underpay is refused and records nothing ──────────────────────
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 2)),
      0, 'cash', NULL, NULL, '692-C', 50);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%CASH_TENDERED_SHORT%',
    format('692 C: an underpaid cash sale went through (err: %s)', v_err);
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 2, format('692 C: a refused sale left a row (count %s)', v_n);

  -- ─── D. no tendered: old-client behaviour ────────────────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '692-D');
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('692 D: a sale without tendered failed (%s)', v_err);
  SELECT cash_tendered, cash_change INTO v_t, v_c FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_t IS NULL AND v_c IS NULL,
    format('692 D: tendered/change should be NULL, got %s/%s', v_t, v_c);

  -- ─── E. transfer ignores tendered ────────────────────────────────────
  -- 693: a transfer sale needs a valid reference now (mandatory, F1), so
  -- the reference is supplied here; the case still tests "tendered is
  -- ignored for transfers", not the reference rule (693's own test does).
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'instapay', NULL, NULL, '692-E', 999, '692-E-REF-01');
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('692 E: a transfer sale with tendered failed (%s)', v_err);
  SELECT cash_tendered, cash_change INTO v_t, v_c FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_t IS NULL AND v_c IS NULL,
    format('692 E: transfer stored tendered/change %s/%s, expected NULLs', v_t, v_c);

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
