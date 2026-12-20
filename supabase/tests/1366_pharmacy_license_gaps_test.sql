-- 1366: the six server gaps left by 1355 (R1-R6), closed.
--
-- Founder decision 2026-12-12 11:27 EET: «أيوه — صيدلية مرخصة بس
-- وبإثبات ترخيص». 1355 merged the gate; this file proves the gaps it
-- left open, one section per gap:
--   R1 merchant_storefront still carried pharmacies to customers.
--   R2 a direct merchants read still carried pharmacies.
--   R3 the server medicine definition had no category arm (the till's
--      ProductCreator.IsMedicineCategory had no server mirror), so a
--      clean-named product in category «أدوية» was created, sold and
--      shown to customers. The 721 auto-fill (category = merchant
--      type) is not a medicine declaration and must not flag.
--   R4 staff_create_walk_in_sale had no medicine check, and pos_sales
--      inserts had no backstop behind any sale door.
--   R5 a sync-push replay of a pre-revoke sale was refused as revoked
--      instead of answering duplicate.
--   R6 PHARMACY_LICENSE_APPROVE was valid on the server but missing
--      from get_admin_permissions / get_permission_matrix, so the
--      grant was invisible to every admin surface.
--
-- Red proof on master without 1366: every R section records its
-- failures into _f1366 and the final ASSERT lists them all, so one
-- red run names every open gap. Grocery controls pass on both sides.
-- Fixtures roll back.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

CREATE TEMP TABLE _f1366(msg text);
GRANT INSERT, SELECT ON TABLE _f1366 TO anon, authenticated;
CREATE FUNCTION pg_temp.f1366(p_msg text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  INSERT INTO _f1366(msg) VALUES (p_msg);
END $f$;

DO $t1366$
DECLARE
  v_owner uuid := gen_random_uuid();       -- platform owner
  v_shop uuid := gen_random_uuid();        -- pharmacy owner (v_ph)
  v_shop2 uuid := gen_random_uuid();       -- owner of v_ph2 + v_gr
  v_customer uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();       -- granted decider
  v_admin_plain uuid := gen_random_uuid(); -- active admin, no grant
  v_staff uuid := gen_random_uuid();       -- cashier staff on v_ph
  v_staff2 uuid := gen_random_uuid();      -- staff on v_ph2
  v_ph uuid := gen_random_uuid();          -- grocery -> approved pharmacy
  v_ph2 uuid := gen_random_uuid();         -- pharmacy-typed, no proof
  v_gr uuid := gen_random_uuid();          -- grocery control shop
  v_branch uuid := gen_random_uuid();
  v_branch2 uuid := gen_random_uuid();
  v_shift uuid := gen_random_uuid();
  v_gph uuid := gen_random_uuid();         -- grocery product on v_ph
  v_ggr uuid := gen_random_uuid();         -- grocery product on v_gr
  v_medcat uuid := gen_random_uuid();      -- category medicine, clean name
  v_medflag uuid := gen_random_uuid();     -- flagged medicine
  v_gpharm uuid := gen_random_uuid();      -- category 'pharmacy' grocery
  v_legacy_cat uuid := gen_random_uuid();  -- pre-1366 category row
  v_order uuid := gen_random_uuid();
  v_op1 uuid := gen_random_uuid();         -- approved push sale (R5 replay)
  v_sub_at timestamptz;
  v_doc_path text;
  v_doc_etag text;
  v_res jsonb;
  v_j jsonb;
  v_err text;
  v_n int;
  v_sales int;
  v_region uuid := gen_random_uuid();     -- country root for the scoped-admin UPDATE case
  v_benign_sale uuid;                      -- grocery sale the UPDATE door must not rewrite
BEGIN
  -- ── fixtures ────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, v_owner::text || '@example.invalid'),
    (v_shop, v_shop::text || '@example.invalid'),
    (v_shop2, v_shop2::text || '@example.invalid'),
    (v_customer, v_customer::text || '@example.invalid'),
    (v_admin, v_admin::text || '@example.invalid'),
    (v_admin_plain, v_admin_plain::text || '@example.invalid'),
    (v_staff, v_staff::text || '@example.invalid'),
    (v_staff2, v_staff2::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    SELECT id, email, 'customer', 'active' FROM auth.users
     WHERE id IN (v_owner, v_shop, v_shop2, v_customer, v_admin,
                  v_admin_plain, v_staff, v_staff2)
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin' WHERE id IN (v_admin, v_admin_plain);
  UPDATE public.users SET role = 'merchant' WHERE id IN (v_shop, v_shop2);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (v_admin, v_owner, true, v_owner),
           (v_admin_plain, v_owner, true, v_owner);
  -- v_admin_plain is a country-scoped admin with no pharmacy grant:
  -- the insider of the security HOLD, whose pos_sales writes RLS
  -- admits through pos_sales_admin (359) on region scope alone.
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
    VALUES (v_region, 'T1366R', 'governorate', 'اختبار ١٣٦٦ جذر', 'T1366 root');
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin_plain, v_region, 'descendants', v_owner);
  -- 1382 G1: the decide predicate demands region footprint
  -- (648/655). The shops carry no coordinates (unresolved
  -- region), so the granted decider needs an assignment at all
  -- beside his unscoped grant.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin, v_region, 'descendants', v_owner);
  ASSERT public._is_country_admin_uid(v_admin_plain),
    '1366 fixture: plain admin must read as country-scoped';

  INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open)
    VALUES (v_ph, v_shop, '1366 pharmacy candidate', 'grocery', 'active', true),
           (v_ph2, v_shop2, '1366 pharmacy no proof', 'pharmacy', 'active', true),
           (v_gr, v_shop2, '1366 grocery', 'grocery', 'active', true);
  INSERT INTO public.branches(id, merchant_id, name, is_primary)
    VALUES (v_branch, v_ph, '1366-b1', true),
           (v_branch2, v_ph2, '1366-b2', true);
  INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name,
                                    role, branch_id, is_active, must_change_password)
    VALUES (v_ph, v_staff, 'zz1366cashier', 'Cashier', 'cashier', v_branch, true, false),
           (v_ph2, v_staff2, 'zz1366staff2', 'Staff Two', 'cashier', v_branch2, true, false);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (v_ph, '1366-license-ph', 'trial', 'active', now() + interval '30 days'),
           (v_gr, '1366-license-gr', 'trial', 'active', now() + interval '30 days');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', v_shop::text, 3.0, true, CURRENT_DATE),
           ('account', v_shop2::text, 3.0, true, CURRENT_DATE);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_shift, v_ph, v_shop, now() - interval '1 hour', 0);
  UPDATE public.platform_settings
     SET feature_flags = COALESCE(feature_flags, '{}'::jsonb)
       || '{"cashier_mode_mobile":true,"staff_accounts":true}'::jsonb
   WHERE id = 'default';
  INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available)
    VALUES (v_gph, v_ph, '1366 berry syrup', 'شراب توت', 20, 100, true),
           (v_ggr, v_gr, '1366 rice', 'أرز', 30, 100, true);
  INSERT INTO storage.objects(bucket_id, name, metadata) VALUES
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_ph::text || '/proof.pdf',
     jsonb_build_object('eTag', 'etag-1366-1', 'size', 101));

  ASSERT public._is_owner_uid(v_owner), '1366 fixture: platform owner must read as owner';
  ASSERT public._pharmacy_license_approved(v_ph) IS DISTINCT FROM true,
    '1366 fixture: candidate shop must start unapproved';

  -- ── R6: the grant code reaches the admin surfaces ───────────────────
  ASSERT public._valid_permission('PHARMACY_LICENSE_APPROVE'),
    '1366 R6 control: code must be valid (1355)';
  ASSERT public._owner_only_permission('PHARMACY_LICENSE_APPROVE'),
    '1366 R6 control: code must be owner-only to grant (1355)';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_j := NULL; v_err := NULL;
  BEGIN
    v_j := public.get_admin_permissions(v_owner);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NOT NULL THEN
    PERFORM pg_temp.f1366(format('R6: get_admin_permissions call failed (err: %s)', v_err));
  ELSE
    IF NOT ((v_j->'effective') ? 'PHARMACY_LICENSE_APPROVE') THEN
      PERFORM pg_temp.f1366('R6: get_admin_permissions owner effective set misses PHARMACY_LICENSE_APPROVE');
    END IF;
    IF jsonb_array_length(v_j->'effective') <> 50 THEN
      PERFORM pg_temp.f1366(format('R6: owner effective set must be 50 codes, got %s',
        jsonb_array_length(v_j->'effective')));
    END IF;
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin_plain, 'role', 'authenticated')::text, true);
  v_j := NULL; v_err := NULL;
  BEGIN
    v_j := public.get_permission_matrix();
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NOT NULL THEN
    PERFORM pg_temp.f1366(format('R6: get_permission_matrix call failed (err: %s)', v_err));
  ELSE
    IF NOT ((v_j->'all') ? 'PHARMACY_LICENSE_APPROVE') THEN
      PERFORM pg_temp.f1366('R6: get_permission_matrix all misses PHARMACY_LICENSE_APPROVE');
    END IF;
    IF jsonb_array_length(v_j->'all') <> 50 THEN
      PERFORM pg_temp.f1366(format('R6: matrix must list 50 codes, got %s',
        jsonb_array_length(v_j->'all')));
    END IF;
    IF NOT ((v_j->'owner_only') ? 'PHARMACY_LICENSE_APPROVE') THEN
      PERFORM pg_temp.f1366('R6: matrix owner_only misses PHARMACY_LICENSE_APPROVE');
    END IF;
  END IF;
  PERFORM set_config('role', 'none', true);

  -- ── R1: merchant_storefront hides pharmacies from customers ─────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('role', 'anon')::text, true);
  PERFORM set_config('role', 'anon', true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_ph2;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R1: anon sees a pharmacy in merchant_storefront');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_ph2;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R1: a customer sees a pharmacy in merchant_storefront');
  END IF;
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_gr;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R1 control: a customer lost the grocery storefront');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop2, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_ph2;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R1: the pharmacy owner cannot read his own storefront');
  END IF;

  -- ── R2: direct merchants reads hide pharmacies from customers ───────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = v_ph2;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R2: a customer reads a pharmacy row in merchants');
  END IF;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = v_gr;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R2 control: a customer lost the grocery merchants row');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('role', 'anon')::text, true);
  PERFORM set_config('role', 'anon', true);
  v_err := NULL; v_n := 0;
  BEGIN
    SELECT count(*) INTO v_n FROM public.merchants WHERE id = v_ph2;
  EXCEPTION WHEN insufficient_privilege THEN v_err := 'denied';
  END;
  IF v_err IS NULL AND v_n <> 0 THEN
    PERFORM pg_temp.f1366('R2: anon reads a pharmacy row in merchants');
  END IF;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop2, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = v_ph2;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R2: the pharmacy owner cannot read his own merchants row');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_staff2, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = v_ph2;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R2: pharmacy staff cannot read their merchants row');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin_plain, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = v_ph2;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R2: an admin cannot read a pharmacy merchants row');
  END IF;
  PERFORM set_config('role', 'none', true);

  -- ── R3 pre-approval: a medicine category declares medicine ──────────
  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, name_ar, category, price, stock_quantity)
      VALUES (v_ph, '1366 plain item', 'صنف عام', 'أدوية', 60, 20);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE_REQUIRED%' THEN
    PERFORM pg_temp.f1366(format('R3: category أدوية insert without proof was not refused (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, name_ar, category, price, stock_quantity)
      VALUES (v_gr, '1366 plain item', 'صنف عام', 'drug', 60, 20);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE_REQUIRED%' THEN
    PERFORM pg_temp.f1366(format('R3: category drug insert on a grocery shop was not refused (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, name_ar, category, price, stock_quantity)
      VALUES (v_ph, '1366 plain item', 'صنف عام', 'pharmacy', 60, 20);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE_REQUIRED%' THEN
    PERFORM pg_temp.f1366(format('R3: explicit pharmacy category on a grocery-typed shop was not refused (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    UPDATE public.products SET category = 'أدوية' WHERE id = v_gph;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE_REQUIRED%' THEN
    PERFORM pg_temp.f1366(format('R3: UPDATE to a medicine category without proof was not refused (err: %s)', v_err));
  END IF;
  UPDATE public.products SET category = 'grocery' WHERE id = v_gph;
  -- control: a plain grocery insert still works
  INSERT INTO public.products(merchant_id, name, name_ar, category, price, stock_quantity)
    VALUES (v_gr, '1366 control rice', 'أرز', 'grocery', 10, 5);
  -- function-level truth table (1366 objects)
  IF to_regprocedure('public._medicine_category_match(text)') IS NULL THEN
    PERFORM pg_temp.f1366('R3: _medicine_category_match(text) is missing');
  ELSE
    IF NOT public._medicine_category_match('أدوية')
       OR NOT public._medicine_category_match('صيدلية')
       OR NOT public._medicine_category_match('Drug')
       OR public._medicine_category_match('grocery')
       OR public._medicine_category_match(NULL) THEN
      PERFORM pg_temp.f1366('R3: _medicine_category_match truth table is wrong');
    END IF;
  END IF;
  IF to_regprocedure('public._product_is_medicine(uuid,boolean,text,text,text)') IS NULL THEN
    PERFORM pg_temp.f1366('R3: _product_is_medicine(uuid,boolean,text,text,text) is missing');
  ELSE
    IF NOT public._product_is_medicine(v_ph, false, 'plain', 'صنف عام', 'أدوية')
       OR public._product_is_medicine(v_ph2, false, 'plain', 'صنف عام', 'pharmacy')
       OR public._product_is_medicine(v_gr, false, 'plain', 'صنف عام', 'grocery')
       OR NOT public._product_is_medicine(v_gr, true, 'plain', 'صنف عام', 'grocery') THEN
      PERFORM pg_temp.f1366('R3: _product_is_medicine truth table is wrong (721 auto-fill must not flag)');
    END IF;
  END IF;

  -- ── approval (1355 doors) ────────────────────────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.submit_pharmacy_license(v_ph, 'LIC-1366',
    'pharmacy_licenses/' || v_ph::text || '/proof.pdf');
  ASSERT (v_res->>'ok')::boolean, format('1366 fixture: submit failed: %s', v_res);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  PERFORM public.grant_admin_permission(v_admin, 'PHARMACY_LICENSE_APPROVE', NULL);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  v_res := public.merchant_pharmacy_license_state(v_ph);
  v_sub_at := (v_res->>'submitted_at')::timestamptz;
  v_doc_path := v_res->>'document_path';
  v_doc_etag := v_res->>'document_etag';
  v_res := public.decide_pharmacy_license(v_ph, true, NULL, NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'approved',
    format('1366 fixture: approval failed: %s', v_res);
  PERFORM set_config('role', 'none', true);
  ASSERT public._pharmacy_license_approved(v_ph), '1366 fixture: approved shop must pass the gate';

  -- R1 on the approved shop: customers out, owner in
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_ph;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R1: a customer sees the approved pharmacy in merchant_storefront');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_ph;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R1: the approved pharmacy owner lost his storefront');
  END IF;
  PERFORM set_config('role', 'none', true);

  -- ── R3 post-approval: category medicine flags and hides ─────────────
  INSERT INTO public.products(id, merchant_id, name, name_ar, category, price, stock_quantity, is_available, is_medicine)
    VALUES (v_medcat, v_ph, '1366 plain item', 'صنف عام', 'أدوية', 60, 40, true, false);
  IF NOT (SELECT is_medicine FROM public.products WHERE id = v_medcat) THEN
    PERFORM pg_temp.f1366('R3: a medicine-category product was not flagged is_medicine');
  END IF;
  INSERT INTO public.products(id, merchant_id, name, name_ar, category, price, stock_quantity, is_available, is_medicine)
    VALUES (v_medflag, v_ph, '1366 flagged item', 'صنف معلم', 'grocery', 100, 50, true, true);
  -- 721 auto-fill value on a pharmacy: grocery, not medicine
  INSERT INTO public.products(id, merchant_id, name, name_ar, category, price, stock_quantity, is_available, is_medicine)
    VALUES (v_gpharm, v_ph, '1366 shampoo', 'شامبو', 'pharmacy', 35, 40, true, false);
  IF (SELECT is_medicine FROM public.products WHERE id = v_gpharm) THEN
    PERFORM pg_temp.f1366('R3: 721 auto-fill category (merchant type) was flagged as medicine');
  END IF;
  -- moving the grocery to an explicit medicine category flags it
  UPDATE public.products SET category = 'أدوية' WHERE id = v_gpharm;
  IF NOT (SELECT is_medicine FROM public.products WHERE id = v_gpharm) THEN
    PERFORM pg_temp.f1366('R3: UPDATE to a medicine category did not flag the product');
  END IF;
  UPDATE public.products SET category = 'pharmacy', is_medicine = false WHERE id = v_gpharm;
  -- customer surface: category medicine invisible everywhere
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_medcat;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R3: a customer reads a category-medicine product');
  END IF;
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_medcat;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R3: products_public carries a category-medicine product');
  END IF;
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_gpharm;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R3 control: a customer lost the pharmacy grocery product (721 exception)');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('role', 'anon')::text, true);
  PERFORM set_config('role', 'anon', true);
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_medcat;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R3: anon reads a category-medicine product in products_public');
  END IF;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_medcat;
  IF v_n <> 1 THEN
    PERFORM pg_temp.f1366('R3 control: the owner cannot read his category-medicine product');
  END IF;
  PERFORM set_config('role', 'none', true);
  -- orders refuse category medicine
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            subtotal, total_amount, delivery_fee)
    VALUES (v_order, v_customer, v_gr, 'pending', 'unpaid', 60, 60, 0);
  v_err := NULL;
  BEGIN
    INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
      VALUES (v_order, v_medcat, 1, 60, 60);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%MEDICINE_NOT_ORDERABLE%' THEN
    PERFORM pg_temp.f1366(format('R3: a category-medicine order item was accepted (err: %s)', v_err));
  END IF;
  -- legacy category row (written before the category arm existed):
  -- hidden and unorderable even while unflagged, flagged by backfill
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  INSERT INTO public.products(id, merchant_id, name, name_ar, category, price, stock_quantity, is_available, is_medicine)
    VALUES (v_legacy_cat, v_gr, '1366 legacy plain', 'صنف قديم', 'أدوية', 45, 10, true, false);
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_legacy_cat;
  IF v_n <> 0 THEN
    PERFORM pg_temp.f1366('R3: a customer reads an unflagged legacy category-medicine product');
  END IF;
  PERFORM set_config('role', 'none', true);
  v_err := NULL;
  BEGIN
    INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
      VALUES (v_order, v_legacy_cat, 1, 45, 45);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%MEDICINE_NOT_ORDERABLE%' THEN
    PERFORM pg_temp.f1366(format('R3: a legacy category-medicine order item was accepted (err: %s)', v_err));
  END IF;
  IF to_regprocedure('public._product_is_medicine(uuid,boolean,text,text,text)') IS NOT NULL THEN
    ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
    UPDATE public.products SET is_medicine = true, updated_at = now()
     WHERE NOT is_medicine
       AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category);
    ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
    IF NOT (SELECT is_medicine FROM public.products WHERE id = v_legacy_cat) THEN
      PERFORM pg_temp.f1366('R3: the backfill did not flag the legacy category row');
    END IF;
    IF EXISTS (SELECT 1 FROM public.products
                WHERE NOT is_medicine
                  AND public._product_is_medicine(merchant_id, is_medicine, name, name_ar, category)) THEN
      PERFORM pg_temp.f1366('R3: an unflagged medicine product remains after backfill');
    END IF;
  END IF;

  -- ── approved sales: every door sells medicine ────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.staff_shift_open(50, gen_random_uuid());
  PERFORM public.staff_create_walk_in_sale(
    format('[{"product_id":"%s","qty":1}]', v_medcat)::jsonb,
    '[{"method":"cash","amount":60}]'::jsonb, gen_random_uuid());
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  v_res := public.cashier_sync_push(v_ph, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', v_op1, 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object(
        'product_id', v_medflag, 'name', '1366 flagged item', 'qty', 1, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 100))))));
  ASSERT (v_res->'results'->0->>'ok')::boolean,
    format('1366 fixture: approved push medicine sale failed: %s', v_res);
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_sales FROM public.pos_sales
   WHERE merchant_id = v_ph AND idempotency_key = v_op1::text;
  ASSERT v_sales = 1, '1366 fixture: approved push sale must record exactly one pos_sales row';

  -- ── revoke ───────────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.revoke_pharmacy_license(v_ph, '1366 test revoke');
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'revoked',
    format('1366 fixture: revoke failed: %s', v_res);
  PERFORM set_config('role', 'none', true);
  ASSERT public._pharmacy_license_approved(v_ph) IS DISTINCT FROM true,
    '1366 fixture: revoked shop must not pass the gate';

  -- ── R4: staff walk-in and the pos_sales backstop ─────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_staff, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      format('[{"product_id":"%s","qty":1}]', v_medflag)::jsonb,
      '[{"method":"cash","amount":100}]'::jsonb, gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R4: staff walk-in medicine sale after revoke was not refused (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      format('[{"product_id":"%s","qty":1}]', v_medcat)::jsonb,
      '[{"method":"cash","amount":60}]'::jsonb, gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R4/R3: staff walk-in category-medicine sale after revoke was not refused (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      '[{"custom":true,"label":"دواء كحة","price":40,"qty":1}]'::jsonb,
      '[{"method":"cash","amount":40}]'::jsonb, gen_random_uuid());
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R4: staff custom medicine line after revoke was not refused (err: %s)', v_err));
  END IF;
  -- control: staff grocery sale still works after revoke
  PERFORM public.staff_create_walk_in_sale(
    format('[{"product_id":"%s","qty":1}]', v_gph)::jsonb,
    '[{"method":"cash","amount":20}]'::jsonb, gen_random_uuid());
  PERFORM set_config('role', 'none', true);
  -- the backstop: a direct pos_sales insert cannot bypass the doors
  v_err := NULL;
  BEGIN
    INSERT INTO public.pos_sales(merchant_id, cashier_user_id, items, subtotal,
                                 discount, total_amount, payment_method,
                                 idempotency_key, shift_id)
      VALUES (v_ph, v_shop,
              jsonb_build_array(jsonb_build_object(
                'product_id', v_medflag, 'qty', 1, 'unit_price', 100, 'name', '1366 flagged item')),
              100, 0, 100, 'cash', '1366-direct-1', v_shift);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R4: direct pos_sales medicine insert after revoke was not refused (err: %s)', v_err));
  END IF;
  -- control: a return line insert stays allowed (qty <= 0 corrects a past sale)
  INSERT INTO public.pos_sales(merchant_id, cashier_user_id, items, subtotal,
                               discount, total_amount, payment_method,
                               idempotency_key, shift_id)
    VALUES (v_ph, v_shop,
            jsonb_build_array(
              jsonb_build_object('product_id', v_medflag, 'qty', -1, 'unit_price', 100, 'name', '1366 flagged item'),
              jsonb_build_object('product_id', v_gph, 'qty', 1, 'unit_price', 20, 'name', '1366 berry syrup')),
            20, 0, 20, 'cash', '1366-direct-return', v_shift);
  -- R3 on the other doors: pos + push refuse category medicine
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(v_ph,
      jsonb_build_array(jsonb_build_object('product_id', v_medcat, 'qty', 1)),
      0, 'cash', NULL, NULL, '1366-pos-medcat');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R3: pos_create_sale sold category medicine after revoke (err: %s)', v_err));
  END IF;
  v_res := public.cashier_sync_push(v_ph, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object(
        'product_id', v_medcat, 'name', '1366 plain item', 'qty', 1, 'unit_price', 60)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 60))))));
  IF (v_res->'results'->0->>'ok')::boolean
     OR COALESCE(v_res->'results'->0->>'reason', '') NOT LIKE 'PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R3: push sold category medicine after revoke: %s', v_res));
  END IF;
  -- pull after revoke drops category medicine too
  v_res := public.cashier_sync_pull(v_ph);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'products') e
              WHERE e->>'id' = v_medcat::text) THEN
    PERFORM pg_temp.f1366('R3: pull still carries category medicine after revoke');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'products_deleted') e
                  WHERE e->>'id' = v_medcat::text) THEN
    PERFORM pg_temp.f1366('R3: pull does not report category medicine as removed after revoke');
  END IF;

  -- ── R5: replay after revoke answers duplicate, not refusal ───────────
  v_res := public.cashier_sync_push(v_ph, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', v_op1, 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object(
        'product_id', v_medflag, 'name', '1366 flagged item', 'qty', 1, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 100))))));
  IF NOT (v_res->'results'->0->>'ok')::boolean
     OR NOT (v_res->'results'->0->>'duplicate')::boolean THEN
    PERFORM pg_temp.f1366(format('R5: replay after revoke must answer duplicate, got: %s', v_res));
  END IF;
  PERFORM set_config('role', 'none', true);
  SELECT count(*) INTO v_sales FROM public.pos_sales
   WHERE merchant_id = v_ph AND idempotency_key = v_op1::text;
  IF v_sales <> 1 THEN
    PERFORM pg_temp.f1366(format('R5: replay wrote a second sale row (count %s)', v_sales));
  END IF;
  -- trigger-level replay: the recorded sale re-inserted is absorbed
  v_err := NULL;
  BEGIN
    INSERT INTO public.pos_sales(merchant_id, cashier_user_id, items, subtotal,
                                 discount, total_amount, payment_method,
                                 idempotency_key, shift_id)
      VALUES (v_ph, v_shop,
              jsonb_build_array(jsonb_build_object(
                'product_id', v_medflag, 'qty', 1, 'unit_price', 100, 'name', '1366 flagged item')),
              100, 0, 100, 'cash', v_op1::text, v_shift)
      ON CONFLICT (merchant_id, idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NOT NULL THEN
    PERFORM pg_temp.f1366(format('R5: trigger refused a replay insert (err: %s)', v_err));
  END IF;

  -- ── R4 update door: the backstop fires on UPDATE too ─────────────────
  -- Security HOLD on 7e48b5ae: the guard was BEFORE INSERT only, so a
  -- region-scoped admin could UPDATE a recorded benign sale's items
  -- into medicine lines after a revoke (pos_sales_admin, 359) and no
  -- trigger ever saw it.
  INSERT INTO public.pos_sales(merchant_id, cashier_user_id, items, subtotal,
                               discount, total_amount, payment_method,
                               idempotency_key, shift_id)
    VALUES (v_ph, v_shop,
            jsonb_build_array(jsonb_build_object(
              'product_id', v_gph, 'qty', 1, 'unit_price', 20, 'name', '1366 berry syrup')),
            20, 0, 20, 'cash', '1366-upd-benign', v_shift)
    RETURNING id INTO v_benign_sale;
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin_plain, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    UPDATE public.pos_sales
       SET items = jsonb_build_array(jsonb_build_object(
             'product_id', v_medflag, 'qty', 1, 'unit_price', 100, 'name', '1366 flagged item'))
     WHERE id = v_benign_sale;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE_REVOKED%' THEN
    PERFORM pg_temp.f1366(format('R4-update: scoped-admin UPDATE of items to medicine after revoke was not refused (err: %s)', v_err));
  END IF;
  -- the replay exemption is insert-only: rewriting the recorded
  -- pre-revoke medicine sale must not hide behind its own key
  v_err := NULL;
  BEGIN
    UPDATE public.pos_sales
       SET items = jsonb_build_array(jsonb_build_object(
             'drug_catalog_id', '1366-drug-x', 'qty', 2, 'unit_price', 100, 'name', '1366 drug line'))
     WHERE merchant_id = v_ph AND idempotency_key = v_op1::text;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE_REVOKED%' THEN
    PERFORM pg_temp.f1366(format('R4-update: UPDATE of the recorded sale hid behind the replay exemption (err: %s)', v_err));
  END IF;
  -- moving a sale to an unapproved pharmacy with medicine lines is refused
  v_err := NULL;
  BEGIN
    UPDATE public.pos_sales
       SET merchant_id = v_ph2,
           items = jsonb_build_array(jsonb_build_object(
             'drug_catalog_id', '1366-drug-x', 'qty', 1, 'unit_price', 100, 'name', '1366 drug line'))
     WHERE id = v_benign_sale;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NULL OR v_err NOT LIKE '%PHARMACY_LICENSE%' THEN
    PERFORM pg_temp.f1366(format('R4-update: UPDATE moving a medicine sale to an unapproved pharmacy was not refused (err: %s)', v_err));
  END IF;
  -- controls: a status-only UPDATE (the returns flow) and a grocery
  -- items UPDATE still pass after the revoke
  v_err := NULL;
  BEGIN
    UPDATE public.pos_sales SET status = 'voided' WHERE id = v_benign_sale;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NOT NULL THEN
    PERFORM pg_temp.f1366(format('R4-update control: status-only UPDATE was refused (err: %s)', v_err));
  END IF;
  v_err := NULL;
  BEGIN
    UPDATE public.pos_sales
       SET items = jsonb_build_array(jsonb_build_object(
             'product_id', v_gph, 'qty', 2, 'unit_price', 20, 'name', '1366 berry syrup'))
     WHERE id = v_benign_sale;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  IF v_err IS NOT NULL THEN
    PERFORM pg_temp.f1366(format('R4-update control: grocery items UPDATE was refused (err: %s)', v_err));
  END IF;
  PERFORM set_config('role', 'none', true);
  -- the trigger shape itself: INSERT OR UPDATE OF items, merchant_id,
  -- replay scoped to INSERT, license row locked FOR SHARE (TOCTOU)
  IF pg_get_triggerdef((SELECT oid FROM pg_trigger
                         WHERE tgrelid = 'public.pos_sales'::regclass
                           AND tgname = 'pos_sales_medicine_guard')) NOT LIKE '%UPDATE OF items%' THEN
    PERFORM pg_temp.f1366('R4-update: pos_sales_medicine_guard does not fire on UPDATE OF items');
  END IF;
  IF position('FOR SHARE' in pg_get_functiondef(
       to_regprocedure('public._pos_sales_medicine_guard()'))) = 0 THEN
    PERFORM pg_temp.f1366('R4-update: the guard takes no FOR SHARE on the license row (revoke TOCTOU open)');
  END IF;

  -- ── R1 pin: the storefront pre-image assert refuses drift ────────────
  -- Code HOLD on 7e48b5ae: the pin checked 17 columns and %status%
  -- only, so a changed 1365 text (extra predicate, security_barrier)
  -- passed the pin and the replace dropped the change silently.
  IF to_regprocedure('public._1366_storefront_preimage_assert()') IS NULL THEN
    PERFORM pg_temp.f1366('R1-pin: _1366_storefront_preimage_assert is missing - the pre-image pin cannot refuse drift');
  ELSE
    CREATE OR REPLACE VIEW public.merchant_storefront AS
    SELECT id, name, type, status, description, logo_url, cover_url, address,
           latitude, longitude, rating, total_reviews, delivery_fee, min_order,
           delivery_time_min, is_featured, is_open
      FROM public.merchants
     WHERE status = 'active';
    v_err := NULL;
    BEGIN PERFORM public._1366_storefront_preimage_assert();
    EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
    IF v_err IS NOT NULL THEN
      PERFORM pg_temp.f1366(format('R1-pin: the pre-1365 shape was refused (err: %s)', v_err));
    END IF;
    CREATE OR REPLACE VIEW public.merchant_storefront AS
    SELECT id, name, type, status, description, logo_url, cover_url, address,
           latitude, longitude, rating, total_reviews, delivery_fee, min_order,
           delivery_time_min, is_featured, is_open
      FROM public.merchants
     WHERE status = 'active'
       AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));
    v_err := NULL;
    BEGIN PERFORM public._1366_storefront_preimage_assert();
    EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
    IF v_err IS NOT NULL THEN
      PERFORM pg_temp.f1366(format('R1-pin: the post-1365 shape was refused (err: %s)', v_err));
    END IF;
    CREATE OR REPLACE VIEW public.merchant_storefront AS
    SELECT id, name, type, status, description, logo_url, cover_url, address,
           latitude, longitude, rating, total_reviews, delivery_fee, min_order,
           delivery_time_min, is_featured, is_open
      FROM public.merchants
     WHERE status = 'active'
       AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false))
       AND is_open;
    v_err := NULL;
    BEGIN PERFORM public._1366_storefront_preimage_assert();
    EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
    IF v_err IS NULL OR v_err NOT LIKE '%1366 aborted%' THEN
      PERFORM pg_temp.f1366(format('R1-pin: an extra predicate passed the pin (err: %s)', v_err));
    END IF;
    CREATE OR REPLACE VIEW public.merchant_storefront
      WITH (security_barrier = true) AS
    SELECT id, name, type, status, description, logo_url, cover_url, address,
           latitude, longitude, rating, total_reviews, delivery_fee, min_order,
           delivery_time_min, is_featured, is_open
      FROM public.merchants
     WHERE status = 'active'
       AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));
    v_err := NULL;
    BEGIN PERFORM public._1366_storefront_preimage_assert();
    EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
    IF v_err IS NULL OR v_err NOT LIKE '%1366 aborted%' THEN
      PERFORM pg_temp.f1366(format('R1-pin: security_barrier reloptions passed the pin (err: %s)', v_err));
    END IF;
    -- restore the 1366 shape: the pin accepts its own output (a
    -- re-run is a no-op, not an abort) and R1 behaviour is back
    CREATE OR REPLACE VIEW public.merchant_storefront AS
    SELECT id, name, type, status, description, logo_url, cover_url, address,
           latitude, longitude, rating, total_reviews, delivery_fee, min_order,
           delivery_time_min, is_featured, is_open
      FROM public.merchants
     WHERE status = 'active'
       AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false))
       AND (type <> 'pharmacy' OR public.is_merchant_owner(id));
    v_err := NULL;
    BEGIN PERFORM public._1366_storefront_preimage_assert();
    EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
    IF v_err IS NOT NULL THEN
      PERFORM pg_temp.f1366(format('R1-pin: the 1366 shape was refused on re-run (err: %s)', v_err));
    END IF;
    SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = v_ph2;
    IF v_n <> 0 THEN
      PERFORM pg_temp.f1366('R1-pin: after the pin cases the storefront shows a pharmacy again');
    END IF;
  END IF;

  -- ── verdict ──────────────────────────────────────────────────────────
  IF EXISTS (SELECT 1 FROM _f1366) THEN
    RAISE EXCEPTION '1366 FAILURES (%): %',
      (SELECT count(*) FROM _f1366),
      (SELECT string_agg(msg, ' | ' ORDER BY msg) FROM _f1366);
  END IF;
  RAISE NOTICE '1366: R1-R6 all closed';
END $t1366$;

-- ── POST-IMAGE PIN: the six objects whose silent change has no behavioural signature ──
-- Digests measured on the chain build, job run 50555776640 (workflow "Digest
-- 1366"), head d33f69650d2bcdbbb7c52e7e221777e8fc80ab04 - cf5918a plus three
-- scratch commits carrying the workflow and the query file, so the migrations
-- that built the stack are cf5918a's. Recorded as given rather than tidied: the
-- run that produced these numbers was not at a master commit.
--
-- WHAT IS PINNED, AND WHY ONLY THIS. Six objects: the four policies 1366
-- redefines - hashed as a (table, policy) pair, with their command, their role
-- set and their permissive flag, because a policy name alone is not unique across
-- tables and a re-pointed role or a flipped permissive mode leaves a qual-only
-- digest unchanged - and the RLS flags on products and merchants, because
-- ALTER TABLE ... DISABLE ROW LEVEL SECURITY leaves every policy byte-identical
-- and the protection gone.
--
-- WHAT IS NOT PINNED, AND WHY THAT IS NOT A GAP. The thirteen function bodies and
-- the two views 1366 produces are deliberately absent. A function has a
-- behavioural signature: you call it and assert what it did, which is what R13
-- asks for and the reason R13 refuses source-text assertions in the first place.
-- The R1-R6 sections in this file already do that, including the three bodies
-- 1366 patches by string surgery - pos_create_sale (:567), cashier_sync_push
-- (:473, :575, :598) and cashier_sync_pull (:587) are called and their results
-- asserted. Hashing them as well would be a digest standing in for a test that
-- exists, and it would move whenever a comment inside a body changed.
--
-- What a mismatch means: the security posture of 1366's post-image changed and no
-- decision was recorded - not "the test broke". The message names the object, so
-- the reader knows which one to open. An object that hashes as absent is the chain
-- not reaching 1366, which is a finding rather than a digest.
--
-- This block runs after the R1-R6 verdict and raises its own exception, so it
-- cannot be masked by a green verdict above it.
DO $pin$
DECLARE
  r      record;
  v_got  text;
  v_bad  int := 0;
BEGIN
  FOR r IN
    SELECT * FROM (VALUES
      (1, 'policy', 'products_no_medicine_to_anon',            'products',    '63872e1fbc97e33254e94fb2735e8ccb'),
      (2, 'policy', 'products_no_medicine_to_customers',       'products',    'dbf6055f82becf9cb8dc2c8bd0410715'),
      (3, 'policy', 'merchants_no_pharmacy_to_anon',           'merchants',   'cbdb79195b8fb12d10e7439918bda8e3'),
      (4, 'policy', 'merchants_no_pharmacy_to_customers',      'merchants',   '692c9d4987e5834b0aa640489da99978'),
      (5, 'table', 'products',                                NULL::text,    'b1187e2532f56e5d1a34052d3901f9eb'),
      (6, 'table', 'merchants',                               NULL::text,    '74b5fd0b46eebc2a42dc6fe780cb9676')
    ) AS t(ord, kind, name, rel, want)
    ORDER BY ord
  LOOP
    IF r.kind = 'table' THEN
      SELECT md5(format('%s|rls=%s|force=%s', c.relname, c.relrowsecurity, c.relforcerowsecurity))
        INTO v_got
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = r.name AND c.relkind IN ('r', 'p');
    ELSE
      SELECT md5(string_agg(
               format('%s|%s|%s|permissive=%s|roles=%s|%s|%s',
                      c.relname, pol.polname, pol.polcmd, pol.polpermissive,
                      coalesce((SELECT string_agg(rn, ',' ORDER BY rn)
                                  FROM (SELECT CASE WHEN ro = 0 THEN 'PUBLIC'
                                                    ELSE (SELECT g.rolname FROM pg_roles g WHERE g.oid = ro)
                                               END AS rn
                                          FROM unnest(pol.polroles) AS ro) s), '-'),
                      coalesce(pg_get_expr(pol.polqual, pol.polrelid), '-'),
                      coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '-')),
               E'\n' ORDER BY c.relname, pol.polname))
        INTO v_got
        FROM pg_policy pol
        JOIN pg_class c ON c.oid = pol.polrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public' AND c.relname = r.rel AND pol.polname = r.name;
    END IF;

    IF v_got IS DISTINCT FROM r.want THEN
      v_bad := v_bad + 1;
      PERFORM pg_temp.f1366(format(
        'post-image pin: %s %s hashes %s, the pin records %s (job 50555776640)',
        r.kind, r.name, coalesce(v_got, '<absent>'), r.want));
    END IF;
  END LOOP;

  IF v_bad > 0 THEN
    RAISE EXCEPTION '1366 post-image pin FAILED (% of 6 objects drifted): %', v_bad,
      (SELECT string_agg(msg, ' | ' ORDER BY msg) FROM _f1366 WHERE msg LIKE 'post-image pin:%');
  END IF;
  RAISE NOTICE '1366 post-image pin: 6 of 6 objects match job 50555776640';
END
$pin$;

ROLLBACK;
