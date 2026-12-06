-- Run after 693 (which requires 690 + 691 + 692). Fixtures rolled back.
-- Verifies:
--   A. an InstaPay sale with a valid reference stores it;
--   B. a reference shorter than 6 chars is refused (BAD_TRANSFER_REFERENCE)
--      and records nothing;
--   C. REVISED (security review F1): a transfer sale with NO reference
--      is REFUSED server-side (BAD_TRANSFER_REFERENCE) and records
--      nothing - the reference is mandatory, even for old clients
--      calling without p_transfer_ref. The first draft asserted the
--      opposite (server allows, stores NULL); that was the NO-GO;
--   D. a reference longer than 64 chars is refused;
--   E. a cash sale ignores any reference sent with it;
--   F. a whitespace-only reference (6 tabs) is refused (F2: btrim with
--      an explicit charset, not spaces-only);
--   G. a reference with surrounding spaces is stored trimmed, and the
--      trimmed value is what the response carries;
--   H. an idempotent replay returns the recorded reference (F3) and
--      does NOT re-validate: replaying with a bad reference still
--      returns the original sale;
--   I. a named-args call that omits p_transfer_ref entirely is refused
--      for a transfer method (F1: the DEFAULT NULL must not be a hole).
--
-- The shop carries an active trial license (691 gate) and an account
-- override commission rule (rate 3).

BEGIN;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  prod uuid := gen_random_uuid();
  v_res jsonb;
  v_err text;
  v_sale uuid;
  v_sale_a uuid;
  v_ref text;
  v_n int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@x.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status,latitude,longitude)
    VALUES (mer, own, '693 test shop', 'restaurant', 'active',30.0444,31.2357);

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (prod, mer, '693 test product', 50, 100, true);

  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);

  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (mer, '693-trial-' || left(mer::text, 8), 'trial', 'active', now() + interval '30 days');

  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- ─── A. valid reference is stored ────────────────────────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'instapay', NULL, NULL, '693-A', NULL, 'REF123456');
    v_sale := (v_res->>'sale_id')::uuid;
    v_sale_a := v_sale;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('693 A: a transfer with a valid ref failed (%s)', v_err);
  SELECT transfer_ref INTO v_ref FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_ref = 'REF123456', format('693 A: stored ref is %s', v_ref);
  ASSERT v_res->>'transfer_ref' = 'REF123456',
    format('693 A: response ref is %s', v_res->>'transfer_ref');

  -- ─── B. too short is refused ─────────────────────────────────────────
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'instapay', NULL, NULL, '693-B', NULL, 'abc');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%BAD_TRANSFER_REFERENCE%',
    format('693 B: a 3-char reference went through (err: %s)', v_err);
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 1, format('693 B: a refused sale left a row (count %s)', v_n);

  -- ─── C. no reference: REFUSED, records nothing (F1) ────────────────
  -- The old-client shape: a 7-arg call, p_transfer_ref defaulting to
  -- NULL. "Mandatory" means this fails server-side.
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 1, format('693 C: unexpected row count before the call (%s)', v_n);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'vodafone_cash', NULL, NULL, '693-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%BAD_TRANSFER_REFERENCE%',
    format('693 C: a transfer with NO reference went through (err: %s)', v_err);
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 1, format('693 C: a refused sale left a row (count %s)', v_n);

  -- ─── D. too long is refused ──────────────────────────────────────────
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'vodafone_cash', NULL, NULL, '693-D', NULL, repeat('x', 65));
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%BAD_TRANSFER_REFERENCE%',
    format('693 D: a 65-char reference went through (err: %s)', v_err);

  -- ─── E. cash ignores the reference ───────────────────────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '693-E', NULL, 'REF999999');
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('693 E: a cash sale with a ref failed (%s)', v_err);
  SELECT transfer_ref INTO v_ref FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_ref IS NULL, format('693 E: cash stored a ref %s', v_ref);

  -- ─── F. whitespace-only reference is refused (F2) ────────────────────
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 2, format('693 F: unexpected row count before the call (%s)', v_n);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'instapay', NULL, NULL, '693-F', NULL, E'\t\t\t\t\t\t');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%BAD_TRANSFER_REFERENCE%',
    format('693 F: a 6-tab reference went through (err: %s)', v_err);
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 2, format('693 F: a refused sale left a row (count %s)', v_n);

  -- ─── G. surrounding spaces are trimmed before storing ────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'vodafone_cash', NULL, NULL, '693-G', NULL, '  REF123456  ');
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('693 G: a padded reference failed (%s)', v_err);
  SELECT transfer_ref INTO v_ref FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_ref = 'REF123456', format('693 G: stored ref is %s, not trimmed', v_ref);
  ASSERT v_res->>'transfer_ref' = 'REF123456',
    format('693 G: response ref is %s, not trimmed', v_res->>'transfer_ref');

  -- ─── H. replay returns the recorded reference, no re-validation (F3) ─
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 3, format('693 H: unexpected row count before the call (%s)', v_n);
  v_err := NULL;
  BEGIN
    -- Same idempotency key as A, but a BAD reference: a replay must not
    -- re-validate, it must return the original sale as recorded.
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'instapay', NULL, NULL, '693-A', NULL, 'x');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('693 H: the replay failed (%s)', v_err);
  ASSERT (v_res->>'idempotent')::boolean IS TRUE,
    format('693 H: replay did not flag idempotent (%s)', v_res);
  ASSERT (v_res->>'sale_id')::uuid = v_sale_a,
    format('693 H: replay returned a different sale (%s)', v_res->>'sale_id');
  ASSERT v_res->>'transfer_ref' = 'REF123456',
    format('693 H: replay omitted the recorded ref (%s)', v_res->>'transfer_ref');
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 3, format('693 H: a replay left a row (count %s)', v_n);

  -- ─── I. named-args call omitting p_transfer_ref is refused (F1) ──────
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(
      p_merchant_id := mer,
      p_items := jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      p_payment_method := 'instapay',
      p_idempotency_key := '693-I');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%BAD_TRANSFER_REFERENCE%',
    format('693 I: a named-args call without p_transfer_ref went through (err: %s)', v_err);
  SELECT count(*) INTO v_n FROM public.pos_sales WHERE merchant_id = mer;
  ASSERT v_n = 3, format('693 I: a refused sale left a row (count %s)', v_n);

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
