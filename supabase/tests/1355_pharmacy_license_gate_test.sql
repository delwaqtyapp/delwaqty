-- 1355: a licensed pharmacy, and only a licensed pharmacy, may use the cashier.
--
-- Founder decision 2026-12-12 11:27 EET: «صيدلية مرخصة بس وبإثبات ترخيص».
-- Cases, in flow order:
--   A. the name match agrees with the till gate (دوار الشمس is not دوا).
--   B. no proof: medicine products cannot be created (flag or name),
--      grocery can; a pharmacy-typed shop gets no cashier licence.
--   C. submit: strangers and bad paths refused; the owner submits and
--      the gate stays closed while submitted.
--   D. decide: no grant, no decision; the code is owner-only to grant;
--      an explicit grant decides; approval sets type='pharmacy' and
--      opens product creation, the mobile sale, the sync sale and
--      licence issue.
--   E. revoke: the gate closes at once (PHARMACY_LICENSE_REVOKED),
--      grocery keeps selling, the pull reports the removal, a return
--      line is not gated.
--   F. reject: reason required, state back to none, reason readable.
--   G. expiry and suspension close the gate without touching state.
--   H. customer surface: orders refuse pharmacy merchants and
--      medicine products; anon/authenticated reads hide medicine.
--   I. legacy rows: a pre-1355 medicine-named product on a grocery
--      shop (is_medicine=false, no server name gate existed) stays
--      hidden and unorderable, and the 1355 backfill flags it.
--   J. the views the customer app actually reads (products_public,
--      merchants_public) exclude medicine and pharmacies too.
--   K. the proof document is bound: it must exist, the decision
--      names the reviewed version, and an approved document cannot
--      be replaced under the approval.
--
-- On pre-1355 master this file fails at the first gate call (the
-- functions do not exist): that is the red proof. Fixtures roll back.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $t$
DECLARE
  v_owner uuid := gen_random_uuid();      -- platform owner
  v_shop uuid := gen_random_uuid();       -- shop owner
  v_stranger uuid := gen_random_uuid();   -- another shop owner
  v_admin uuid := gen_random_uuid();      -- delegate candidate
  v_admin2 uuid := gen_random_uuid();     -- grant target (never the actor)
  v_customer uuid := gen_random_uuid();
  v_mer uuid := gen_random_uuid();        -- the shop under test
  v_mer2 uuid := gen_random_uuid();       -- pharmacy-typed, no proof
  v_groc uuid := gen_random_uuid();
  v_groc2 uuid := gen_random_uuid();      -- grocery product on the grocery shop (J)
  v_order2 uuid := gen_random_uuid();     -- the J orderability order
  v_med uuid := gen_random_uuid();
  v_legacy uuid := gen_random_uuid();
  v_legacy2 uuid := gen_random_uuid();
  v_sub_at timestamptz;
  v_doc_path text;
  v_doc_etag text;
  v_shift uuid := gen_random_uuid();
  v_order uuid := gen_random_uuid();
  v_res jsonb;
  v_err text;
  v_n int;
  v_status text;
BEGIN
  -- ── fixtures ────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email) VALUES
    (v_owner, v_owner::text || '@example.invalid'),
    (v_shop, v_shop::text || '@example.invalid'),
    (v_stranger, v_stranger::text || '@example.invalid'),
    (v_admin, v_admin::text || '@example.invalid'),
    (v_admin2, v_admin2::text || '@example.invalid'),
    (v_customer, v_customer::text || '@example.invalid');
  INSERT INTO public.users(id, email, role, account_status)
    SELECT id, email, 'customer', 'active' FROM auth.users
     WHERE id IN (v_owner, v_shop, v_stranger, v_admin, v_admin2, v_customer)
    ON CONFLICT (id) DO UPDATE SET account_status = 'active';
  UPDATE public.users SET role = 'owner' WHERE id = v_owner;
  UPDATE public.users SET role = 'admin' WHERE id IN (v_admin, v_admin2);
  UPDATE public.users SET role = 'merchant' WHERE id IN (v_shop, v_stranger);
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
    VALUES (v_admin, v_owner, true, v_owner), (v_admin2, v_owner, true, v_owner);
  -- 1382 G1: the decide predicate demands region footprint (the
  -- 648/655 row rule). These merchants carry no coordinates, so
  -- their region is unresolved and the delegate needs an
  -- assignment at all (655 NULL arm) beside his unscoped grant.
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
    VALUES ('13550000-0000-0000-0000-0000000000aa', 'T1355R', 'governorate', 'اختبار ١٣٥٥', 'T1355 root')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin, '13550000-0000-0000-0000-0000000000aa', 'descendants', v_owner)
    ON CONFLICT DO NOTHING;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (v_mer, v_shop, '1355 test shop', 'grocery', 'active'),
           (v_mer2, v_stranger, '1355 pharmacy no proof', 'pharmacy', 'active');
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (v_mer, '1355-license', 'trial', 'active', now() + interval '30 days');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', v_shop::text, 3.0, true, CURRENT_DATE);
  INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float)
    VALUES (v_shift, v_mer, v_shop, now() - interval '1 hour', 0);
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (v_groc, v_mer, '1355 grocery', 50, 100, true);
  -- The proof documents the submits below name: a submission whose
  -- document does not exist is refused, so the objects land first.
  INSERT INTO storage.objects(bucket_id, name, metadata) VALUES
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_mer::text || '/proof.pdf',
     jsonb_build_object('eTag', 'etag-proof-1', 'size', 101)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_mer::text || '/proof2.pdf',
     jsonb_build_object('eTag', 'etag-proof-2', 'size', 102)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_mer::text || '/proof3.pdf',
     jsonb_build_object('eTag', 'etag-proof-3', 'size', 103));

  -- ── A. the name match is the till's match ───────────────────────────
  ASSERT public._medicine_name_match('دواء كحة'), '1355 A: دواء must match';
  ASSERT public._medicine_name_match('أدوية'), '1355 A: أدوية must match';
  ASSERT public._medicine_name_match('مضاد حيوى'), '1355 A: مضاد حيوى (ى spelling) must match';
  ASSERT public._medicine_name_match('دوا كحة'), '1355 A: whole-word دوا must match';
  ASSERT NOT public._medicine_name_match('دوار الشمس'), '1355 A: دوار الشمس must not match';
  ASSERT NOT public._medicine_name_match('عصير برتقال'), '1355 A: juice must not match';
  ASSERT NOT public._medicine_name_match(NULL), '1355 A: NULL must not match';
  ASSERT public._pharmacy_license_status(v_mer) = 'none', '1355 A: fresh shop has no license state';
  ASSERT public._pharmacy_license_approved(v_mer) IS DISTINCT FROM true,
    '1355 A: fresh shop must not be approved';

  -- ── B. no proof: the gate is closed ─────────────────────────────────
  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine)
      VALUES (v_mer, '1355 plain name', 10, 5, true);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('1355 B: is_medicine insert without proof was not refused (err: %s)', v_err);

  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, price, stock_quantity)
      VALUES (v_mer, 'دواء كحة', 10, 5);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('1355 B: medicine-named insert without proof was not refused (err: %s)', v_err);

  INSERT INTO public.products(merchant_id, name, price, stock_quantity)
    VALUES (v_mer, 'دوار الشمس', 10, 5);

  -- a pharmacy-typed shop with no proof gets no cashier licence
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_mer2, 'trial');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('1355 B: trial issue for an unproven pharmacy was not refused (err: %s)', v_err);
  PERFORM set_config('role', 'none', true);

  -- ── C. submit: owner only, own path only, gate stays closed ─────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.submit_pharmacy_license(v_mer, 'LIC-1355',
      'pharmacy_licenses/' || v_mer::text || '/proof.pdf');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%FORBIDDEN%',
    format('1355 C: a stranger submitted proof for another shop (err: %s)', v_err);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  v_res := public.submit_pharmacy_license(v_mer, 'LIC-1355', 'pharmacy_licenses/other/proof.pdf');
  ASSERT v_res->>'code' = 'INVALID_DOCUMENT_PATH',
    format('1355 C: a foreign document path was accepted: %s', v_res);
  v_res := public.submit_pharmacy_license(v_mer, 'LIC-1355',
    'pharmacy_licenses/' || v_mer::text || '/missing.pdf');
  ASSERT v_res->>'code' = 'DOCUMENT_NOT_FOUND',
    format('1355 C: a submission naming a nonexistent document was accepted: %s', v_res);
  v_res := public.submit_pharmacy_license(v_mer, 'LIC-1355',
    'pharmacy_licenses/' || v_mer::text || '/proof.pdf');
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'submitted',
    format('1355 C: owner submit failed: %s', v_res);
  PERFORM set_config('role', 'none', true);

  v_err := NULL;
  BEGIN
    INSERT INTO public.products(merchant_id, name, price, stock_quantity, is_medicine)
      VALUES (v_mer, '1355 submitted only', 10, 5, true);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('1355 C: submitted-but-undecided proof opened the gate (err: %s)', v_err);

  -- ── D. decide: explicit grant or the owner, nobody else ─────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.decide_pharmacy_license(v_mer, true);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%FORBIDDEN%',
    format('1355 D: a grantless admin decided (err: %s)', v_err);

  -- the code is owner-only to grant (603 inversion, proven live). The
  -- vocabulary helpers are revoked from authenticated, so the proof
  -- reads them as the migration role and hands the role back.
  PERFORM set_config('role', 'none', true);
  ASSERT public._valid_permission('PHARMACY_LICENSE_APPROVE'),
    '1355 D: PHARMACY_LICENSE_APPROVE is not in the vocabulary';
  ASSERT public._owner_only_permission('PHARMACY_LICENSE_APPROVE'),
    '1355 D: PHARMACY_LICENSE_APPROVE must be owner-only to grant';
  PERFORM set_config('role', 'authenticated', true);
  -- The grantee is a second admin: granting to oneself is refused for
  -- a different reason, and that refusal must not answer for this one.
  v_err := NULL;
  BEGIN
    PERFORM public.grant_admin_permission(v_admin2, 'PHARMACY_LICENSE_APPROVE', NULL);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%owner only permission%',
    format('1355 D: a non-owner granted the pharmacy code (err: %s)', v_err);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  PERFORM public.grant_admin_permission(v_admin, 'PHARMACY_LICENSE_APPROVE', NULL);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  -- The decision names the version reviewed: read it from the state
  -- door exactly as a decider's client does.
  v_res := public.merchant_pharmacy_license_state(v_mer);
  v_sub_at := (v_res->>'submitted_at')::timestamptz;
  v_doc_path := v_res->>'document_path';
  v_doc_etag := v_res->>'document_etag';
  v_res := public.decide_pharmacy_license(v_mer, true, NULL, NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'approved',
    format('1355 D: granted admin approval failed: %s', v_res);
  v_res := public.decide_pharmacy_license(v_mer, true, NULL, NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT v_res->>'code' = 'ALREADY_DECIDED',
    format('1355 D: a second decision was not refused as decided: %s', v_res);
  PERFORM set_config('role', 'none', true);

  SELECT type INTO v_status FROM public.merchants WHERE id = v_mer;
  ASSERT v_status = 'pharmacy', format('1355 D: approval did not set type=pharmacy (got %s)', v_status);
  ASSERT public._pharmacy_license_approved(v_mer), '1355 D: approved shop must pass the gate';

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_medicine)
    VALUES (v_med, v_mer, '1355 medicine', 100, 50, true);

  -- mobile till sale of the medicine works while approved
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(v_mer,
      jsonb_build_array(jsonb_build_object('product_id', v_med, 'qty', 1)),
      0, 'cash', NULL, NULL, '1355-D-sale');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL AND (v_res->>'ok')::boolean,
    format('1355 D: approved medicine sale failed (err: %s, res: %s)', v_err, v_res);

  -- sync sale of the medicine works while approved
  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object(
        'product_id', v_med, 'name', '1355 medicine', 'qty', 1, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 100))))));
  ASSERT (v_res->'results'->0->>'ok')::boolean,
    format('1355 D: approved sync medicine sale refused: %s', v_res);
  PERFORM set_config('role', 'none', true);

  -- ── E. revoke: closed at once, grocery unaffected ───────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.revoke_pharmacy_license(v_mer, '1355 test revoke');
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'revoked',
    format('1355 E: revoke failed: %s', v_res);
  PERFORM set_config('role', 'none', true);
  ASSERT public._pharmacy_license_approved(v_mer) IS DISTINCT FROM true,
    '1355 E: revoked shop still passes the gate';

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(v_mer,
      jsonb_build_array(jsonb_build_object('product_id', v_med, 'qty', 1)),
      0, 'cash', NULL, NULL, '1355-E-sale');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REVOKED%',
    format('1355 E: medicine sale after revoke was not refused as revoked (err: %s)', v_err);

  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(v_mer,
      jsonb_build_array(jsonb_build_object('product_id', v_groc, 'qty', 1)),
      0, 'cash', NULL, NULL, '1355-E-grocery');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL AND (v_res->>'ok')::boolean,
    format('1355 E: grocery sale after revoke failed (err: %s)', v_err);

  -- sync: medicine sale refused as revoked; a return line is not gated
  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(jsonb_build_object(
        'product_id', v_med, 'name', '1355 medicine', 'qty', 1, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 100))))));
  ASSERT NOT (v_res->'results'->0->>'ok')::boolean
     AND v_res->'results'->0->>'reason' = 'PHARMACY_LICENSE_REVOKED',
    format('1355 E: sync medicine sale after revoke not refused as revoked: %s', v_res);

  v_res := public.cashier_sync_push(v_mer, jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now(),
    'payload', jsonb_build_object(
      'shift_id', v_shift,
      'items', jsonb_build_array(
        jsonb_build_object('product_id', v_groc, 'name', '1355 grocery', 'qty', 1, 'unit_price', 50),
        jsonb_build_object('product_id', v_med, 'name', '1355 medicine', 'qty', -1, 'unit_price', 100)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 0))))));
  ASSERT COALESCE(v_res->'results'->0->>'reason', '') NOT LIKE 'PHARMACY_LICENSE%',
    format('1355 E: a medicine return line was gated as a sale: %s', v_res);

  -- licence issue for the now-pharmacy shop is refused while revoked
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_err := NULL;
  BEGIN
    PERFORM public.cashier_license_issue(v_mer, 'core_monthly');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('1355 E: paid licence issue after revoke was not refused (err: %s)', v_err);

  -- pull: state says revoked, medicine product is a removal, not a row
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  v_res := public.cashier_sync_pull(v_mer);
  ASSERT v_res->'pharmacy_license'->>'status' = 'revoked',
    format('1355 E: pull license state is not revoked: %s', v_res->'pharmacy_license');
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'products') e
                      WHERE e->>'id' = v_med::text),
    '1355 E: pull still carries the medicine product after revoke';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'products_deleted') e
                  WHERE e->>'id' = v_med::text),
    '1355 E: pull does not report the medicine product as removed after revoke';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'products') e
                  WHERE e->>'id' = v_groc::text),
    '1355 E: pull lost the grocery product after revoke';
  PERFORM set_config('role', 'none', true);

  -- ── F. reject: reason required, back to none, reason readable ───────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.submit_pharmacy_license(v_mer, 'LIC-1355-B',
    'pharmacy_licenses/' || v_mer::text || '/proof2.pdf');
  ASSERT (v_res->>'ok')::boolean, format('1355 F: resubmit after revoke failed: %s', v_res);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  v_res := public.merchant_pharmacy_license_state(v_mer);
  v_sub_at := (v_res->>'submitted_at')::timestamptz;
  v_doc_path := v_res->>'document_path';
  v_doc_etag := v_res->>'document_etag';
  v_res := public.decide_pharmacy_license(v_mer, false, NULL, NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT v_res->>'code' = 'INVALID_REASON',
    format('1355 F: reasonless rejection was accepted: %s', v_res);
  v_res := public.decide_pharmacy_license(v_mer, false, '1355 test rejection reason', NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'none',
    format('1355 F: rejection failed: %s', v_res);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  v_res := public.merchant_pharmacy_license_state(v_mer);
  ASSERT v_res->>'status' = 'none'
     AND v_res->>'decision_reason' = '1355 test rejection reason',
    format('1355 F: rejection reason not readable by the owner: %s', v_res);
  PERFORM set_config('role', 'none', true);

  -- ── G. expiry and suspension close the gate ─────────────────────────
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  PERFORM public.submit_pharmacy_license(v_mer, 'LIC-1355-C',
    'pharmacy_licenses/' || v_mer::text || '/proof3.pdf');
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  v_res := public.merchant_pharmacy_license_state(v_mer);
  v_sub_at := (v_res->>'submitted_at')::timestamptz;
  v_doc_path := v_res->>'document_path';
  v_doc_etag := v_res->>'document_etag';
  v_res := public.decide_pharmacy_license(v_mer, true, NULL, CURRENT_DATE - 1,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT v_res->>'code' = 'INVALID_EXPIRY',
    format('1355 G: a past expiry was accepted: %s', v_res);
  v_res := public.decide_pharmacy_license(v_mer, true, NULL, CURRENT_DATE,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT (v_res->>'ok')::boolean, format('1355 G: approval with today expiry failed: %s', v_res);
  PERFORM set_config('role', 'none', true);
  ASSERT public._pharmacy_license_approved(v_mer),
    '1355 G: expiry today must still approve';
  UPDATE public.merchant_pharmacy_licenses
     SET expires_at = CURRENT_DATE - 1 WHERE merchant_id = v_mer;
  ASSERT public._pharmacy_license_approved(v_mer) IS DISTINCT FROM true,
    '1355 G: an expired license still approves';
  UPDATE public.merchant_pharmacy_licenses
     SET expires_at = NULL WHERE merchant_id = v_mer;
  UPDATE public.merchants SET status = 'suspended' WHERE id = v_mer;
  ASSERT public._pharmacy_license_approved(v_mer) IS DISTINCT FROM true,
    '1355 G: a suspended merchant still approves';
  UPDATE public.merchants SET status = 'active' WHERE id = v_mer;
  ASSERT public._pharmacy_license_approved(v_mer),
    '1355 G: restored merchant must approve again';

  -- ── H. customer surface stays closed ────────────────────────────────
  v_err := NULL;
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                              subtotal, total_amount, delivery_fee)
      VALUES (v_order, v_customer, v_mer, 'pending', 'unpaid', 100, 100, 0);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_NOT_ORDERABLE%',
    format('1355 H: a customer order to a pharmacy merchant was accepted (err: %s)', v_err);

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES ('13550000-0000-0000-0000-000000000001', v_stranger, '1355 grocery shop', 'grocery', 'active')
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                            subtotal, total_amount, delivery_fee)
    VALUES (v_order, v_customer, '13550000-0000-0000-0000-000000000001',
            'pending', 'unpaid', 100, 100, 0);
  v_err := NULL;
  BEGIN
    INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
      VALUES (v_order, v_med, 1, 100, 100);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MEDICINE_NOT_ORDERABLE%',
    format('1355 H: a medicine order item was accepted (err: %s)', v_err);
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
    VALUES (v_order, v_groc, 1, 50, 50);

  -- reads: anon holds no products privilege at all (757 §3), so its
  -- medicine exclusion is the privilege itself; a customer holds
  -- SELECT(id) and the restrictive policy hides the medicine row from
  -- it; the owner sees his own.
  PERFORM set_config('role', 'anon', true);
  v_err := NULL;
  BEGIN
    SELECT count(*) INTO v_n FROM public.products WHERE id = v_med;
  EXCEPTION WHEN insufficient_privilege THEN v_err := 'denied';
  END;
  ASSERT v_err = 'denied', '1355 H: anon read a medicine product instead of being refused';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_med;
  ASSERT v_n = 0, '1355 H: a customer can read a medicine product';
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_groc;
  ASSERT v_n = 1, '1355 H: a customer lost the grocery product';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_shop, 'role', 'authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_med;
  ASSERT v_n = 1, '1355 H: the owner cannot read his own medicine product';
  PERFORM set_config('role', 'none', true);

  -- ── I. legacy rows: pre-1355 medicine names stay closed ─────────────
  -- Before 1355 the server had no name gate (only the till did), so a
  -- grocery shop can hold a product named «دواء كحة» with the new
  -- is_medicine column at its false default. Simulate that row exactly
  -- (guard trigger disabled, as it was before 1355 existed), then prove
  -- the customer surface refuses it anyway - flag-or-name, not flag
  -- only - and that the backfill 1355 runs flags it.
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available, is_medicine)
    VALUES (v_legacy, '13550000-0000-0000-0000-000000000001', '1355 legacy', 'دواء كحة', 30, 10, true, false);
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_legacy;
  ASSERT v_n = 0, '1355 I: a customer can read a legacy medicine-named product';
  PERFORM set_config('role', 'none', true);

  v_err := NULL;
  BEGIN
    INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
      VALUES (v_order, v_legacy, 1, 30, 30);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MEDICINE_NOT_ORDERABLE%',
    format('1355 I: a legacy medicine order item was accepted (err: %s)', v_err);

  -- The backfill statement 1355 runs, with the guard disabled around it
  -- exactly as the migration does (the guard would refuse the UPDATE
  -- for an unapproved shop): the legacy row comes out flagged.
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  UPDATE public.products SET is_medicine = true, updated_at = now()
   WHERE NOT is_medicine
     AND (public._medicine_name_match(name) OR public._medicine_name_match(name_ar));
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  ASSERT (SELECT is_medicine FROM public.products WHERE id = v_legacy),
    '1355 I: the backfill did not flag the legacy row';

  -- A second legacy row written after the backfill: its next write is
  -- refused outright by the guard (name-matched means medicine, and
  -- this shop has no proof), and the flag-or-name customer exclusion
  -- hides it even while it sits unflagged.
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available, is_medicine)
    VALUES (v_legacy2, '13550000-0000-0000-0000-000000000001', '1355 legacy 2', 'برشام صداع', 20, 5, true, false);
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  v_err := NULL;
  BEGIN
    UPDATE public.products SET name_ar = name_ar WHERE id = v_legacy2;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%PHARMACY_LICENSE_REQUIRED%',
    format('1355 I: a write to a legacy medicine row was not refused (err: %s)', v_err);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = v_legacy2;
  ASSERT v_n = 0, '1355 I: a customer can read an unflagged legacy medicine row';
  PERFORM set_config('role', 'none', true);

  -- Where writes are allowed the guard flags on write: the approved
  -- shop (v_mer, restored in G) creates a medicine-named row with the
  -- flag left false and it lands flagged.
  INSERT INTO public.products(merchant_id, name, name_ar, price, stock_quantity, is_medicine)
    VALUES (v_mer, '1355 autoflag', 'دواء كحة', 10, 5, false);
  ASSERT (SELECT is_medicine FROM public.products
           WHERE merchant_id = v_mer AND name = '1355 autoflag'),
    '1355 I: the guard did not flag a medicine-named row on write';

  -- The backfill heals the second legacy row too (the re-apply path).
  ALTER TABLE public.products DISABLE TRIGGER products_pharmacy_license_guard;
  UPDATE public.products SET is_medicine = true, updated_at = now()
   WHERE NOT is_medicine
     AND (public._medicine_name_match(name) OR public._medicine_name_match(name_ar));
  ALTER TABLE public.products ENABLE TRIGGER products_pharmacy_license_guard;
  ASSERT (SELECT is_medicine FROM public.products WHERE id = v_legacy2),
    '1355 I: the backfill did not flag the second legacy row';

  -- The postcheck invariant, on the fixtures: no unflagged
  -- medicine-named row remains anywhere.
  ASSERT NOT EXISTS (SELECT 1 FROM public.products
                      WHERE NOT is_medicine
                        AND (public._medicine_name_match(name)
                             OR public._medicine_name_match(name_ar))),
    '1355 I: an unflagged medicine-named product remains';

  -- Pull for the grocery shop carries neither legacy row as a
  -- sellable product.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.cashier_sync_pull('13550000-0000-0000-0000-000000000001'::uuid);
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_res->'products') e
                      WHERE e->>'id' IN (v_legacy::text, v_legacy2::text)),
    '1355 I: pull carries a legacy medicine product as a row';
  PERFORM set_config('role', 'none', true);

  -- ── J. the customer app's actual read path: the public views ────────
  -- The app reads products_public / merchants_public, owner-executed
  -- views that do not apply the products policies. Medicine and
  -- pharmacies must be absent there too, for anon and for a customer.
  -- The grocery witness sits on the grocery shop (...0001), not on
  -- v_mer: approval set v_mer's type to 'pharmacy' (decide, 1355 §6),
  -- and §13b excludes pharmacy merchants' products from
  -- products_public - the same merchant-level closure H proved for
  -- orders (PHARMACY_NOT_ORDERABLE). v_groc, the pharmacy's own
  -- grocery product, is therefore absent too, and that absence is
  -- asserted, not assumed.
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (v_groc2, '13550000-0000-0000-0000-000000000001', '1355 grocery 2', 40, 100, true);
  PERFORM set_config('role', 'anon', true);
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_med;
  ASSERT v_n = 0, '1355 J: anon reads a medicine product through products_public';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_legacy;
  ASSERT v_n = 0, '1355 J: anon reads a legacy medicine product through products_public';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_groc;
  ASSERT v_n = 0, '1355 J: anon reads a pharmacy merchant product through products_public';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_groc2;
  ASSERT v_n = 1, '1355 J: anon lost the grocery product in products_public';
  SELECT count(*) INTO v_n FROM public.merchants_public WHERE id = v_mer;
  ASSERT v_n = 0, '1355 J: anon reads a pharmacy through merchants_public';
  SELECT count(*) INTO v_n FROM public.merchants_public
   WHERE id = '13550000-0000-0000-0000-000000000001';
  ASSERT v_n = 1, '1355 J: anon lost the grocery shop in merchants_public';
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_customer, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_med;
  ASSERT v_n = 0, '1355 J: a customer reads a medicine product through products_public';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_groc;
  ASSERT v_n = 0, '1355 J: a customer reads a pharmacy merchant product through products_public';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = v_groc2;
  ASSERT v_n = 1, '1355 J: a customer lost the grocery product in products_public';
  SELECT count(*) INTO v_n FROM public.merchants_public WHERE id = v_mer;
  ASSERT v_n = 0, '1355 J: a customer reads a pharmacy through merchants_public';
  PERFORM set_config('role', 'none', true);

  -- The grocery product the views show is orderable end to end: an
  -- order to the grocery shop carrying it lands (the H guards refuse
  -- only pharmacy merchants and medicine products).
  v_err := NULL;
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
                              subtotal, total_amount, delivery_fee)
      VALUES (v_order2, v_customer, '13550000-0000-0000-0000-000000000001',
              'pending', 'unpaid', 40, 40, 0);
    INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
      VALUES (v_order2, v_groc2, 1, 40, 40);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL,
    format('1355 J: the grocery product shown in products_public is not orderable (err: %s)', v_err);

  -- ── K. the proof document is bound to the decision ──────────────────
  -- v_mer2 (pharmacy-typed, owner v_stranger) runs the document flow:
  -- the document must exist, the decision must name the reviewed
  -- version, a resubmission invalidates a stale decision, and the
  -- approved document cannot be replaced under the approval.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.submit_pharmacy_license(v_mer2, 'LIC-1355-K',
    'pharmacy_licenses/' || v_mer2::text || '/proofK.pdf');
  ASSERT v_res->>'code' = 'DOCUMENT_NOT_FOUND',
    format('1355 K: a submission without a document object was accepted: %s', v_res);
  PERFORM set_config('role', 'none', true);
  INSERT INTO storage.objects(bucket_id, name, metadata) VALUES
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_mer2::text || '/proofK.pdf',
     jsonb_build_object('eTag', 'etag-k1', 'size', 201)),
    ('pharmacy-licenses', 'pharmacy_licenses/' || v_mer2::text || '/proofK2.pdf',
     jsonb_build_object('eTag', 'etag-k2', 'size', 202));
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.submit_pharmacy_license(v_mer2, 'LIC-1355-K',
    'pharmacy_licenses/' || v_mer2::text || '/proofK.pdf');
  ASSERT (v_res->>'ok')::boolean, format('1355 K: submit with a real document failed: %s', v_res);
  v_res := public.merchant_pharmacy_license_state(v_mer2);
  v_sub_at := (v_res->>'submitted_at')::timestamptz;
  v_doc_path := v_res->>'document_path';
  v_doc_etag := v_res->>'document_etag';
  ASSERT v_doc_etag = 'etag-k1',
    format('1355 K: the state does not carry the document fingerprint: %s', v_res);

  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_res := public.decide_pharmacy_license(v_mer2, true);
  ASSERT v_res->>'code' = 'VERSION_REQUIRED',
    format('1355 K: a decision naming no reviewed version was accepted: %s', v_res);

  -- The owner resubmits a different document; the version the decider
  -- read is stale and must not decide the new submission.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  v_res := public.submit_pharmacy_license(v_mer2, 'LIC-1355-K2',
    'pharmacy_licenses/' || v_mer2::text || '/proofK2.pdf');
  ASSERT (v_res->>'ok')::boolean, format('1355 K: resubmit failed: %s', v_res);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_res := public.decide_pharmacy_license(v_mer2, true, NULL, NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT v_res->>'code' = 'VERSION_CHANGED',
    format('1355 K: a stale-version decision approved a replaced submission: %s', v_res);
  v_res := public.merchant_pharmacy_license_state(v_mer2);
  v_sub_at := (v_res->>'submitted_at')::timestamptz;
  v_doc_path := v_res->>'document_path';
  v_doc_etag := v_res->>'document_etag';
  v_res := public.decide_pharmacy_license(v_mer2, true, NULL, NULL,
    v_sub_at, v_doc_path, v_doc_etag);
  ASSERT (v_res->>'ok')::boolean AND v_res->>'status' = 'approved',
    format('1355 K: approval of the reviewed version failed: %s', v_res);
  PERFORM set_config('role', 'none', true);
  ASSERT EXISTS (SELECT 1 FROM public.merchant_pharmacy_license_events
                  WHERE merchant_id = v_mer2 AND to_status = 'approved'
                    AND document_etag = 'etag-k2'),
    '1355 K: the approval event does not record the document fingerprint';

  -- The owner cannot replace the approved document under the approval.
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', v_stranger, 'role', 'authenticated')::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN
    UPDATE storage.objects SET metadata = jsonb_build_object('eTag', 'etag-evil', 'size', 999)
     WHERE bucket_id = 'pharmacy-licenses'
       AND name = 'pharmacy_licenses/' || v_mer2::text || '/proofK2.pdf';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  PERFORM set_config('role', 'none', true);
  ASSERT (SELECT metadata->>'eTag' FROM storage.objects
           WHERE bucket_id = 'pharmacy-licenses'
             AND name = 'pharmacy_licenses/' || v_mer2::text || '/proofK2.pdf') = 'etag-k2',
    format('1355 K: the approved document was replaced under the approval (err: %s)', v_err);
  ASSERT public._pharmacy_license_approved(v_mer2),
    '1355 K: the intact approved document must keep the gate open';

  -- If the document is tampered with anyway (a write past the policy),
  -- the gate closes: approval is bound to the recorded fingerprint.
  UPDATE storage.objects SET metadata = jsonb_build_object('eTag', 'etag-evil', 'size', 999)
   WHERE bucket_id = 'pharmacy-licenses'
     AND name = 'pharmacy_licenses/' || v_mer2::text || '/proofK2.pdf';
  ASSERT public._pharmacy_license_approved(v_mer2) IS DISTINCT FROM true,
    '1355 K: a tampered approved document still approves';
  UPDATE storage.objects SET metadata = jsonb_build_object('eTag', 'etag-k2', 'size', 202)
   WHERE bucket_id = 'pharmacy-licenses'
     AND name = 'pharmacy_licenses/' || v_mer2::text || '/proofK2.pdf';
  ASSERT public._pharmacy_license_approved(v_mer2),
    '1355 K: restoring the approved document must reopen the gate';

  -- ── history: every transition was recorded ──────────────────────────
  SELECT count(*) INTO v_n FROM public.merchant_pharmacy_license_events
   WHERE merchant_id = v_mer;
  ASSERT v_n >= 7, format('1355: expected at least 7 license events, found %s', v_n);
  ASSERT EXISTS (SELECT 1 FROM public.merchant_pharmacy_license_events
                  WHERE merchant_id = v_mer AND from_status = 'approved' AND to_status = 'revoked'),
    '1355: the revoke transition is missing from history';
  ASSERT EXISTS (SELECT 1 FROM public.merchant_pharmacy_license_events
                  WHERE merchant_id = v_mer AND from_status = 'submitted' AND to_status = 'none'),
    '1355: the rejection transition is missing from history';

  -- ── body markers: the patched doors carry the gate ──────────────────
  ASSERT position('PHARMACY_LICENSE_REQUIRED' in
    pg_get_functiondef('public.cashier_sync_push(uuid,jsonb,uuid,text)'::regprocedure)) > 0,
    '1355: cashier_sync_push does not carry the pharmacy gate';
  ASSERT position('PHARMACY_LICENSE_REQUIRED' in
    pg_get_functiondef('public.pos_create_sale(uuid,jsonb,numeric,text,text,text,text,numeric,text,uuid)'::regprocedure)) > 0,
    '1355: pos_create_sale does not carry the pharmacy gate';
  ASSERT position('pharmacy_license' in
    pg_get_functiondef('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)'::regprocedure)) > 0,
    '1355: cashier_sync_pull does not carry the license state';
END $t$;

ROLLBACK;
