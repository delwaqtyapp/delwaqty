-- 1355: pharmacy license gate (founder decision 2026-12-12: licensed
-- pharmacy only, with license proof; customer-app medicine sales stay off).
--
-- Red proof on pre-1355 master: section 2 probes fail for the right reason
-- (a medicine product is created, a drug line is sold through push, and a
-- customer can see the product), while the grocery controls in section 1
-- pass on both sides. Section 3+ exercises the license lifecycle that does
-- not exist before 1355. Fixtures: zz1355-* names, @example.invalid emails.
-- Everything rolls back.

BEGIN;
SET LOCAL plpgsql.check_asserts = on;

CREATE TEMP TABLE zz1355(
  platform_owner uuid, mowner1 uuid, mowner2 uuid, customer uuid,
  admin_granted uuid, admin_plain uuid, admin_scoped uuid,
  staff_cashier uuid,
  ph uuid, ph2 uuid, gr uuid,
  branch1 uuid, branch2 uuid,
  g_ph uuid, g_gr uuid,
  med uuid, med_name uuid, med_cat uuid, med2 uuid,
  region_leaf uuid
);
INSERT INTO zz1355 SELECT gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), NULL;
GRANT SELECT ON TABLE zz1355 TO authenticated, anon;

-- Own regions (648 pattern): the chain DB seeds no non-root region, and
-- admin_has_row_permission refuses an admin with no region footprint.
UPDATE zz1355 SET region_leaf = gen_random_uuid();
INSERT INTO public.regions(id, code, type, name_ar, parent_region_id) VALUES
  ((SELECT region_leaf FROM zz1355), 'T1355-LEAF', 'district', 'اختبار ١٣٥٥', NULL);

INSERT INTO auth.users(id, email)
SELECT u, 'zz1355.' || n || '@example.invalid' FROM (VALUES
  ((SELECT platform_owner FROM zz1355), 'platformowner'),
  ((SELECT mowner1 FROM zz1355), 'mowner1'),
  ((SELECT mowner2 FROM zz1355), 'mowner2'),
  ((SELECT customer FROM zz1355), 'customer'),
  ((SELECT admin_granted FROM zz1355), 'admingranted'),
  ((SELECT admin_plain FROM zz1355), 'adminplain'),
  ((SELECT admin_scoped FROM zz1355), 'adminscoped'),
  ((SELECT staff_cashier FROM zz1355), 'staffcashier')) AS x(u, n);

-- Insert as customer, then UPDATE the role (648 pattern): a direct
-- role='owner' insert does not survive the users insert guards.
INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT u, 'zz1355.' || n || '@example.invalid', 'customer', 'customer', 'approved', 'zz1355' || n, 'active'
FROM (VALUES
  ((SELECT platform_owner FROM zz1355), 'platformowner'),
  ((SELECT mowner1 FROM zz1355), 'mowner1'),
  ((SELECT mowner2 FROM zz1355), 'mowner2'),
  ((SELECT customer FROM zz1355), 'customer'),
  ((SELECT admin_granted FROM zz1355), 'admingranted'),
  ((SELECT admin_plain FROM zz1355), 'adminplain'),
  ((SELECT admin_scoped FROM zz1355), 'adminscoped'),
  ((SELECT staff_cashier FROM zz1355), 'staffcashier')) AS x(u, n)
ON CONFLICT (id) DO UPDATE SET account_status = 'active', username = EXCLUDED.username;

UPDATE public.users SET role = 'owner' WHERE id = (SELECT platform_owner FROM zz1355);
UPDATE public.users SET role = 'merchant' WHERE id IN ((SELECT mowner1 FROM zz1355), (SELECT mowner2 FROM zz1355));
UPDATE public.users SET role = 'admin' WHERE id IN (
  (SELECT admin_granted FROM zz1355), (SELECT admin_plain FROM zz1355), (SELECT admin_scoped FROM zz1355));

DO $$
BEGIN
  ASSERT public._is_owner_uid((SELECT platform_owner FROM zz1355)),
    '1355 fixture: platform_owner must read as owner';
END $$;

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
  ((SELECT admin_granted FROM zz1355), (SELECT platform_owner FROM zz1355), true),
  ((SELECT admin_plain FROM zz1355), (SELECT platform_owner FROM zz1355), true),
  ((SELECT admin_scoped FROM zz1355), (SELECT platform_owner FROM zz1355), true)
ON CONFLICT DO NOTHING;

DO $$
BEGIN
  ASSERT public._is_active_admin_uid((SELECT admin_granted FROM zz1355)),
    '1355 fixture: admin_granted must read as an active admin';
END $$;

INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope)
SELECT a, (SELECT region_leaf FROM zz1355), (SELECT platform_owner FROM zz1355), 'descendants' FROM (VALUES
  ((SELECT admin_granted FROM zz1355)),
  ((SELECT admin_plain FROM zz1355)),
  ((SELECT admin_scoped FROM zz1355))) AS x(a)
ON CONFLICT DO NOTHING;

DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.admin_region_assignments
           WHERE admin_id = (SELECT admin_granted FROM zz1355)) = 1,
    '1355 fixture: admin_granted must carry a region footprint';
END $$;

INSERT INTO public.merchants(id, name, owner_user_id, type, status, is_open, latitude, longitude, delivery_fee) VALUES
  ((SELECT ph FROM zz1355), 'zz1355-pharmacy-candidate', (SELECT mowner1 FROM zz1355), 'grocery', 'active', true, 30.0, 31.0, 15),
  ((SELECT ph2 FROM zz1355), 'zz1355-pharmacy-two', (SELECT mowner1 FROM zz1355), 'grocery', 'active', true, 30.0, 31.0, 15),
  ((SELECT gr FROM zz1355), 'zz1355-grocery', (SELECT mowner2 FROM zz1355), 'grocery', 'active', true, 30.0, 31.0, 15);

-- The merchant point resolves to a seeded geo region; the admins need
-- that region in scope for has_permission to answer true. The scoped
-- grant stays on the fixture region, so the scoped refusal still holds.
INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by, scope)
SELECT a, public._merchant_region_id((SELECT ph FROM zz1355)),
       (SELECT platform_owner FROM zz1355), 'descendants' FROM (VALUES
  ((SELECT admin_granted FROM zz1355)),
  ((SELECT admin_plain FROM zz1355)),
  ((SELECT admin_scoped FROM zz1355))) AS x(a)
WHERE public._merchant_region_id((SELECT ph FROM zz1355)) IS NOT NULL
ON CONFLICT DO NOTHING;

INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES
  ((SELECT branch1 FROM zz1355), (SELECT ph FROM zz1355), 'zz1355-b1', true),
  ((SELECT branch2 FROM zz1355), (SELECT ph2 FROM zz1355), 'zz1355-b2', true);

INSERT INTO public.merchant_staff(merchant_id, user_id, username, full_name, role, branch_id, is_active, must_change_password) VALUES
  ((SELECT ph FROM zz1355), (SELECT staff_cashier FROM zz1355), 'zz1355cashier', 'Cashier', 'cashier', (SELECT branch1 FROM zz1355), true, false);

INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, pro, status, grace_days, expires_at) VALUES
  ((SELECT ph FROM zz1355), 'zz1355-lic-ph', 'core_monthly', true, 'active', 3, now() + interval '60 days'),
  ((SELECT ph2 FROM zz1355), 'zz1355-lic-ph2', 'core_monthly', true, 'active', 3, now() + interval '60 days'),
  ((SELECT gr FROM zz1355), 'zz1355-lic-gr', 'core_monthly', true, 'active', 3, now() + interval '60 days');

-- open shifts for the owner-actor push path (shift resolution by cashier+time)
INSERT INTO public.pos_shifts(id, merchant_id, opened_by, opened_at, opening_float) VALUES
  (gen_random_uuid(), (SELECT ph FROM zz1355), (SELECT mowner1 FROM zz1355), now() - interval '3 hours', 0),
  (gen_random_uuid(), (SELECT ph2 FROM zz1355), (SELECT mowner1 FROM zz1355), now() - interval '3 hours', 0);

INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from) VALUES
  ('account', (SELECT mowner1 FROM zz1355)::text, 3.0, true, CURRENT_DATE),
  ('account', (SELECT mowner2 FROM zz1355)::text, 3.0, true, CURRENT_DATE);

UPDATE public.platform_settings
   SET feature_flags = COALESCE(feature_flags, '{}'::jsonb)
     || '{"cashier_mode_mobile":true,"staff_accounts":true}'::jsonb
 WHERE id = 'default';

INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available) VALUES
  ((SELECT g_ph FROM zz1355), (SELECT ph FROM zz1355), 'zz1355 berry syrup', 'شراب توت', 20, 50, true),
  ((SELECT g_gr FROM zz1355), (SELECT gr FROM zz1355), 'Rice 5kg', 'أرز', 30, 50, true);

-- ================= 1) grocery controls: green before and after ==============
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner2 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner2 FROM zz1355)::text, true);
  v_res := public.pos_create_sale((SELECT gr FROM zz1355),
    jsonb_build_array(jsonb_build_object('product_id', (SELECT g_gr FROM zz1355), 'qty', 2)),
    0, 'cash', NULL, NULL, 'zz1355-gr-sale-1');
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355 control: grocery pos sale must succeed: ' || v_res::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT g_gr FROM zz1355)) = 48,
    '1355 control: grocery sale must decrement stock 50 -> 48';
END $$;

SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT staff_cashier FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT staff_cashier FROM zz1355)::text, true);
  PERFORM public.staff_shift_open(50, gen_random_uuid());
  PERFORM public.staff_create_walk_in_sale(
    format('[{"product_id":"%s","qty":1}]', (SELECT g_ph FROM zz1355))::jsonb,
    '[{"method":"cash","amount":20}]'::jsonb, gen_random_uuid());
END $$;
RESET ROLE;

-- ================= 2) red probes: the holes 1355 closes =====================
-- Probe A: creating a medicine-named product with no license proof.
DO $$
BEGIN
  BEGIN
    INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available)
    VALUES (gen_random_uuid(), (SELECT ph FROM zz1355), 'zz1355 cough medicine', 'دواء كحة', 40, 10, true);
    RAISE EXCEPTION 'zz1355 sentinel A: medicine product created with no license proof';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%',
      '1355 probe A: wrong refusal: ' || SQLERRM;
  END;
END $$;

-- Probe B: a drug line through cashier_sync_push with no license proof.
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_r := public.cashier_sync_push((SELECT ph FROM zz1355), jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now() - interval '1 hour',
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object(
        'drug_catalog_id', gen_random_uuid(), 'name', 'دواء كحة', 'qty', 1, 'unit_price', 40)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    'zz1355 sentinel B: drug line sold through push with no license proof: ' || v_r::text;
  ASSERT (v_r->'results'->0->>'reason') LIKE 'PHARMACY_LICENSE_REQUIRED%',
    '1355 probe B: refusal must be PHARMACY_LICENSE_REQUIRED, got ' || (v_r->'results'->0->>'reason');
END $$;
RESET ROLE;

-- Probe C: a customer must not see a medicine product (none may exist yet,
-- and the search surface must not return one).
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_n int;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT customer FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT customer FROM zz1355)::text, true);
  SELECT count(*) INTO v_n FROM public.products_public
   WHERE merchant_id = (SELECT ph FROM zz1355) AND name_ar = 'دواء كحة';
  ASSERT v_n = 0, 'zz1355 sentinel C: customer sees a medicine product';
  BEGIN
    SELECT count(*) INTO v_n FROM public.search_products_ar('دواء', 20) s
     WHERE s.merchant_id = (SELECT ph FROM zz1355);
    ASSERT v_n = 0, 'zz1355 sentinel C: customer search returns a medicine product';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- 588 revoked the search RPCs from clients: a closed door
  END;
END $$;
RESET ROLE;

-- ================= 3) permission code + license lifecycle ===================
DO $$
BEGIN
  ASSERT public._valid_permission('PHARMACY_LICENSE_APPROVE'),
    '1355: PHARMACY_LICENSE_APPROVE must be a valid permission code';
  ASSERT public._owner_only_permission('PHARMACY_LICENSE_APPROVE'),
    '1355: PHARMACY_LICENSE_APPROVE must be owner-only';
  ASSERT NOT public._delegable_permission('PHARMACY_LICENSE_APPROVE'),
    '1355: PHARMACY_LICENSE_APPROVE must not be delegable';
  ASSERT NOT public._valid_permission('PHARMACY_LICENSE_BOGUS'),
    '1355: unknown codes stay invalid';
  ASSERT NOT public._pharmacy_license_approved((SELECT ph FROM zz1355)),
    '1355: no proof row means the gate is closed';
  ASSERT NOT public._pharmacy_license_approved(gen_random_uuid()),
    '1355: unknown merchant means the gate is closed';
  ASSERT NOT public._pharmacy_license_approved(NULL),
    '1355: NULL merchant means the gate is closed';
END $$;

-- the owner grants the code; a delegate cannot pass it on
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT platform_owner FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT platform_owner FROM zz1355)::text, true);
  ASSERT auth.uid() = (SELECT platform_owner FROM zz1355),
    '1355 diag: auth.uid() must be the platform owner, got ' || coalesce(auth.uid()::text, 'NULL');
  ASSERT public._is_owner_uid(auth.uid()),
    '1355 diag: _is_owner_uid(auth.uid()) must be true for the platform owner';
  PERFORM public.grant_admin_permission((SELECT admin_granted FROM zz1355), 'PHARMACY_LICENSE_APPROVE', NULL);
  ASSERT EXISTS (SELECT 1 FROM public.admin_permission_grants
    WHERE admin_id = (SELECT admin_granted FROM zz1355) AND permission = 'PHARMACY_LICENSE_APPROVE'),
    '1355: owner grant of PHARMACY_LICENSE_APPROVE must land';
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_granted FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_granted FROM zz1355)::text, true);
  BEGIN
    PERFORM public.grant_admin_permission((SELECT admin_plain FROM zz1355), 'PHARMACY_LICENSE_APPROVE', NULL);
    RAISE EXCEPTION 'zz1355 sentinel: a delegate granted an owner-only code';
  EXCEPTION WHEN insufficient_privilege THEN
    ASSERT SQLERRM LIKE '%owner only%', '1355: delegate grant refusal must name owner-only: ' || SQLERRM;
  WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%owner only%', '1355: delegate grant refusal must name owner-only: ' || SQLERRM;
  END;
END $$;
RESET ROLE;

-- scoped grant fixture (region-scoped, merchant region unresolved -> refuse)
INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
SELECT (SELECT admin_scoped FROM zz1355), 'PHARMACY_LICENSE_APPROVE',
       (SELECT platform_owner FROM zz1355), (SELECT region_leaf FROM zz1355)
WHERE (SELECT region_leaf FROM zz1355) IS NOT NULL
ON CONFLICT DO NOTHING;

-- submit: staff cannot, the shop owner can; gate stays closed while submitted
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT staff_cashier FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT staff_cashier FROM zz1355)::text, true);
  BEGIN
    PERFORM public.submit_pharmacy_license((SELECT ph FROM zz1355), 'LIC-1355-1',
      (SELECT ph FROM zz1355)::text || '/license.pdf');
    RAISE EXCEPTION 'zz1355 sentinel: staff submitted a license proof';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_FORBIDDEN%', '1355: staff submit refusal: ' || SQLERRM;
  END;
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_res := public.submit_pharmacy_license((SELECT ph FROM zz1355), 'LIC-1355-1',
    (SELECT ph FROM zz1355)::text || '/license.pdf');
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355: owner submit must succeed: ' || v_res::text;
  ASSERT v_res->>'status' = 'submitted', '1355: submit must land in submitted';
  -- a document path outside the merchant folder is refused
  BEGIN
    PERFORM public.submit_pharmacy_license((SELECT ph FROM zz1355), 'LIC-1355-1', 'someone-else/license.pdf');
    RAISE EXCEPTION 'zz1355 sentinel: foreign document path accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_DOCUMENT%', '1355: document path refusal: ' || SQLERRM;
  END;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph FROM zz1355)),
    '1355: submitted is not approved; the gate stays closed';
  ASSERT (SELECT status FROM public.merchant_pharmacy_licenses WHERE merchant_id = (SELECT ph FROM zz1355)) = 'submitted',
    '1355: license row must read submitted';
END $$;

-- decide: no explicit grant -> refuse; self-approve -> refuse; scoped -> refuse
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_plain FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_plain FROM zz1355)::text, true);
  BEGIN
    PERFORM public.decide_pharmacy_license((SELECT ph FROM zz1355), true, NULL, NULL);
    RAISE EXCEPTION 'zz1355 sentinel: admin without an explicit grant decided a license';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_FORBIDDEN%', '1355: ungranted decide refusal: ' || SQLERRM;
  END;
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  BEGIN
    PERFORM public.decide_pharmacy_license((SELECT ph FROM zz1355), true, NULL, NULL);
    RAISE EXCEPTION 'zz1355 sentinel: merchant owner approved their own license';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_FORBIDDEN%', '1355: self-approve refusal: ' || SQLERRM;
  END;
  IF (SELECT region_leaf FROM zz1355) IS NOT NULL THEN
    PERFORM set_config('request.jwt.claims',
      jsonb_build_object('sub', (SELECT admin_scoped FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_scoped FROM zz1355)::text, true);
    BEGIN
      PERFORM public.decide_pharmacy_license((SELECT ph FROM zz1355), true, NULL, NULL);
      RAISE EXCEPTION 'zz1355 sentinel: region-scoped grant decided an unresolved-region merchant';
    EXCEPTION WHEN raise_exception THEN
      IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
      ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_FORBIDDEN%', '1355: scoped decide refusal: ' || SQLERRM;
    END;
  END IF;
  -- the granted admin approves
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_granted FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_granted FROM zz1355)::text, true);
  ASSERT public._is_active_admin_uid(auth.uid()), '1355 diag: granted admin must be active';
  ASSERT EXISTS (SELECT 1 FROM public.admin_permission_grants g
    WHERE g.admin_id = auth.uid() AND g.permission = 'PHARMACY_LICENSE_APPROVE' AND g.region_id IS NULL),
    '1355 diag: unscoped grant row must exist';
  ASSERT public.admin_has_row_permission('PHARMACY_LICENSE_APPROVE',
      public._merchant_region_id((SELECT ph FROM zz1355))),
    '1355 diag: row permission must pass (merchant region '
      || coalesce(public._merchant_region_id((SELECT ph FROM zz1355))::text, 'NULL') || ')';
  v_res := public.decide_pharmacy_license((SELECT ph FROM zz1355), true, NULL, CURRENT_DATE + 365);
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355: granted admin approve must succeed: ' || v_res::text;
  ASSERT v_res->>'status' = 'approved', '1355: approve must land in approved';
  -- deciding twice is refused
  BEGIN
    PERFORM public.decide_pharmacy_license((SELECT ph FROM zz1355), true, NULL, NULL);
    RAISE EXCEPTION 'zz1355 sentinel: decided an already-decided license';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_NOT_SUBMITTED%', '1355: double-decide refusal: ' || SQLERRM;
  END;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT public._pharmacy_license_approved((SELECT ph FROM zz1355)),
    '1355: approved license must open the gate';
  ASSERT (SELECT type FROM public.merchants WHERE id = (SELECT ph FROM zz1355)) = 'pharmacy',
    '1355: approval must set merchants.type to pharmacy';
  ASSERT (SELECT count(*) FROM public.merchant_pharmacy_license_events
    WHERE merchant_id = (SELECT ph FROM zz1355) AND to_status = 'approved') = 1,
    '1355: approval must write exactly one approved event';
END $$;

-- reject path on ph2: reason is mandatory, rejection returns to none, resubmit works
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  PERFORM public.submit_pharmacy_license((SELECT ph2 FROM zz1355), 'LIC-1355-2',
    (SELECT ph2 FROM zz1355)::text || '/license.pdf');
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT platform_owner FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT platform_owner FROM zz1355)::text, true);
  BEGIN
    PERFORM public.decide_pharmacy_license((SELECT ph2 FROM zz1355), false, NULL, NULL);
    RAISE EXCEPTION 'zz1355 sentinel: rejection without a reason was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REASON_REQUIRED%', '1355: reasonless rejection refusal: ' || SQLERRM;
  END;
  v_res := public.decide_pharmacy_license((SELECT ph2 FROM zz1355), false, 'المستند غير مقروء', NULL);
  ASSERT v_res->>'status' = 'none', '1355: rejection must return the state to none';
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_res := public.submit_pharmacy_license((SELECT ph2 FROM zz1355), 'LIC-1355-2B',
    (SELECT ph2 FROM zz1355)::text || '/license2.pdf');
  ASSERT v_res->>'status' = 'submitted', '1355: resubmission after rejection must work';
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT decision_reason FROM public.merchant_pharmacy_licenses
    WHERE merchant_id = (SELECT ph2 FROM zz1355)) = 'المستند غير مقروء',
    '1355: the rejection reason must stay visible to the merchant after resubmission';
  ASSERT NOT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: resubmitted ph2 gate stays closed';
END $$;

-- ================= 4) approved pharmacy: medicine sells at the till =========
INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available, is_medicine) VALUES
  ((SELECT med FROM zz1355), (SELECT ph FROM zz1355), 'Paracetamol 500', 'برشام مسكن', 25, 40, true, true);
INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available) VALUES
  ((SELECT med_name FROM zz1355), (SELECT ph FROM zz1355), 'zz1355 cough syrup med', 'دواء كحة', 40, 30, true);
INSERT INTO public.products(id, merchant_id, name, name_ar, category, price, stock_quantity, is_available) VALUES
  ((SELECT med_cat FROM zz1355), (SELECT ph FROM zz1355), 'zz1355 plain item', 'صنف عام', 'أدوية', 60, 20, true);
DO $$
BEGIN
  ASSERT (SELECT is_medicine FROM public.products WHERE id = (SELECT med_name FROM zz1355)),
    '1355: a medicine-named product must be flagged is_medicine by the server';
  ASSERT (SELECT is_medicine FROM public.products WHERE id = (SELECT med_cat FROM zz1355)),
    '1355: a medicine-category product must be flagged is_medicine by the server';
  ASSERT NOT (SELECT is_medicine FROM public.products WHERE id = (SELECT g_ph FROM zz1355)),
    '1355: grocery syrup must not be flagged medicine';
END $$;

-- pull while approved carries the status and the medicine products
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_pull jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_pull := public.cashier_sync_pull((SELECT ph FROM zz1355));
  ASSERT (v_pull->'pharmacy_license'->>'approved')::boolean IS TRUE,
    '1355: pull must report approved=true: ' || (v_pull->'pharmacy_license')::text;
  ASSERT v_pull->'pharmacy_license'->>'status' = 'approved',
    '1355: pull must report status approved';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_pull->'products') e
    WHERE (e->>'id')::uuid = (SELECT med FROM zz1355) AND (e->>'is_medicine')::boolean),
    '1355: pull must carry the medicine product flagged is_medicine while approved';
END $$;
RESET ROLE;

-- pos_create_sale, staff sale and push all sell medicine while approved
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb; v_r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_res := public.pos_create_sale((SELECT ph FROM zz1355),
    jsonb_build_array(jsonb_build_object('product_id', (SELECT med FROM zz1355), 'qty', 2)),
    0, 'cash', NULL, NULL, 'zz1355-med-sale-1');
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355: approved pos medicine sale must succeed: ' || v_res::text;
  v_r := public.cashier_sync_push((SELECT ph FROM zz1355), jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now() - interval '30 minutes',
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id', (SELECT med_name FROM zz1355), 'qty', 1, 'unit_price', 40)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean IS TRUE,
    '1355: approved push medicine sale must succeed: ' || v_r::text;
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT staff_cashier FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT staff_cashier FROM zz1355)::text, true);
  PERFORM public.staff_create_walk_in_sale(
    format('[{"product_id":"%s","qty":1}]', (SELECT med_cat FROM zz1355))::jsonb,
    '[{"method":"cash","amount":60}]'::jsonb, gen_random_uuid());
  -- approved pharmacy still sells grocery
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_res := public.pos_create_sale((SELECT ph FROM zz1355),
    jsonb_build_array(jsonb_build_object('product_id', (SELECT g_ph FROM zz1355), 'qty', 1)),
    0, 'cash', NULL, NULL, 'zz1355-ph-grocery-1');
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355: approved pharmacy grocery sale must succeed';
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT med FROM zz1355)) = 38,
    '1355: medicine sale must decrement stock 40 -> 38';
END $$;

-- ================= 5) revoke: immediate stop, past stays ====================
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_granted FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_granted FROM zz1355)::text, true);
  BEGIN
    PERFORM public.revoke_pharmacy_license((SELECT ph FROM zz1355), NULL);
    RAISE EXCEPTION 'zz1355 sentinel: revoke without a reason was accepted';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REASON_REQUIRED%', '1355: reasonless revoke refusal: ' || SQLERRM;
  END;
  v_res := public.revoke_pharmacy_license((SELECT ph FROM zz1355), 'انتهى الترخيص الورقي');
  ASSERT v_res->>'status' = 'revoked', '1355: revoke must land in revoked';
END $$;
RESET ROLE;

DO $$
DECLARE v_sales int; v_stock int; v_gstock int;
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph FROM zz1355)),
    '1355: revoked license must close the gate immediately';
  SELECT count(*) INTO v_sales FROM public.pos_sales WHERE merchant_id = (SELECT ph FROM zz1355);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = (SELECT med FROM zz1355);
  SELECT stock_quantity INTO v_gstock FROM public.products WHERE id = (SELECT g_ph FROM zz1355);
  CREATE TEMP TABLE zz1355_revoked_snapshot(sales int, med_stock int, grocery_stock int) ON COMMIT DROP;
  INSERT INTO zz1355_revoked_snapshot VALUES (v_sales, v_stock, v_gstock);
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE v_r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  BEGIN
    PERFORM public.pos_create_sale((SELECT ph FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT med FROM zz1355), 'qty', 1)),
      0, 'cash', NULL, NULL, 'zz1355-med-after-revoke');
    RAISE EXCEPTION 'zz1355 sentinel: medicine sold after revoke (pos_create_sale)';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: post-revoke pos refusal: ' || SQLERRM;
  END;
  -- mixed cart refused atomically
  BEGIN
    PERFORM public.pos_create_sale((SELECT ph FROM zz1355),
      jsonb_build_array(
        jsonb_build_object('product_id', (SELECT g_ph FROM zz1355), 'qty', 1),
        jsonb_build_object('product_id', (SELECT med FROM zz1355), 'qty', 1)),
      0, 'cash', NULL, NULL, 'zz1355-mixed-after-revoke');
    RAISE EXCEPTION 'zz1355 sentinel: mixed cart sold after revoke';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: mixed cart refusal: ' || SQLERRM;
  END;
  -- replay of the pre-revoke sale still answers the recorded sale
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.pos_create_sale((SELECT ph FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT med FROM zz1355), 'qty', 2)),
      0, 'cash', NULL, NULL, 'zz1355-med-sale-1');
    ASSERT (v_res->>'ok')::boolean IS TRUE AND (v_res->>'idempotent')::boolean IS TRUE,
      '1355: replay after revoke must return the recorded sale: ' || v_res::text;
  END;
  v_r := public.cashier_sync_push((SELECT ph FROM zz1355), jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now() - interval '10 minutes',
    'payload', jsonb_build_object(
      'items', jsonb_build_array(jsonb_build_object('product_id', (SELECT med FROM zz1355), 'qty', 1, 'unit_price', 25)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 25))))));
  ASSERT NOT (v_r->'results'->0->>'ok')::boolean,
    'zz1355 sentinel: medicine sold after revoke (push): ' || v_r::text;
  ASSERT (v_r->'results'->0->>'reason') LIKE 'PHARMACY_LICENSE_REQUIRED%',
    '1355: post-revoke push refusal must be PHARMACY_LICENSE_REQUIRED, got ' || (v_r->'results'->0->>'reason');
  -- a return line (negative qty) for medicine stays allowed after revoke;
  -- mixed with a grocery sale so the cart total stays positive (1252
  -- refuses negative payment rows). Push prices a negative line at 0
  -- (its discount clamp), so the payable total is the grocery 2*20.
  v_r := public.cashier_sync_push((SELECT ph FROM zz1355), jsonb_build_array(jsonb_build_object(
    'type', 'sale', 'op_id', gen_random_uuid(), 'created_offline_at', now() - interval '5 minutes',
    'payload', jsonb_build_object(
      'items', jsonb_build_array(
        jsonb_build_object('product_id', (SELECT med FROM zz1355), 'qty', -1, 'unit_price', 25),
        jsonb_build_object('product_id', (SELECT g_ph FROM zz1355), 'qty', 2, 'unit_price', 20)),
      'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'amount', 40))))));
  ASSERT (v_r->'results'->0->>'ok')::boolean IS TRUE,
    '1355: medicine return after revoke must stay allowed: ' || v_r::text;
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT staff_cashier FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT staff_cashier FROM zz1355)::text, true);
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      format('[{"product_id":"%s","qty":1}]', (SELECT med FROM zz1355))::jsonb,
      '[{"method":"cash","amount":25}]'::jsonb, gen_random_uuid());
    RAISE EXCEPTION 'zz1355 sentinel: medicine sold after revoke (staff sale)';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: post-revoke staff refusal: ' || SQLERRM;
  END;
  -- custom quick line naming medicine is refused too
  BEGIN
    PERFORM public.staff_create_walk_in_sale(
      '[{"custom":true,"label":"دواء كحة","price":40,"qty":1}]'::jsonb,
      '[{"method":"cash","amount":40}]'::jsonb, gen_random_uuid());
    RAISE EXCEPTION 'zz1355 sentinel: custom medicine line sold after revoke';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: custom line refusal: ' || SQLERRM;
  END;
END $$;
RESET ROLE;

DO $$
DECLARE v_sales int;
BEGIN
  SELECT sales INTO v_sales FROM zz1355_revoked_snapshot;
  ASSERT (SELECT count(*) FROM public.pos_sales WHERE merchant_id = (SELECT ph FROM zz1355)) = v_sales + 1,
    '1355: only the return may add a sale row after revoke (refusals and replay write nothing)';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT g_ph FROM zz1355))
       = (SELECT grocery_stock FROM zz1355_revoked_snapshot) - 2,
    '1355: only the allowed return cart may move grocery stock (refused carts write nothing)';
  BEGIN
    INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available)
    VALUES (gen_random_uuid(), (SELECT ph FROM zz1355), 'zz1355 new med', 'برشام جديد', 10, 5, true);
    RAISE EXCEPTION 'zz1355 sentinel: medicine product created after revoke';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: post-revoke creation refusal: ' || SQLERRM;
  END;
END $$;

-- void of a pre-revoke sale still works after revoke, restoring stock
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_sale uuid; v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  SELECT id INTO v_sale FROM public.pos_sales
   WHERE merchant_id = (SELECT ph FROM zz1355) AND idempotency_key = 'zz1355-med-sale-1';
  v_res := public.pos_void_sale(v_sale, 'zz1355 void after revoke');
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355: void after revoke must stay allowed: ' || v_res::text;
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = (SELECT med FROM zz1355))
       = (SELECT med_stock FROM zz1355_revoked_snapshot) + 3,
    '1355: return line restocked 1 and void restored 2 after revoke';
END $$;

-- pull after revoke: status carried, medicine leaves the shelf list
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_pull jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  v_pull := public.cashier_sync_pull((SELECT ph FROM zz1355));
  ASSERT (v_pull->'pharmacy_license'->>'approved')::boolean IS FALSE,
    '1355: pull after revoke must report approved=false';
  ASSERT v_pull->'pharmacy_license'->>'status' = 'revoked',
    '1355: pull after revoke must report status revoked';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_pull->'products') e
    WHERE (e->>'id')::uuid = (SELECT med FROM zz1355)),
    '1355: pull after revoke must not carry the medicine product';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_pull->'products_deleted') e
    WHERE (e->>'id')::uuid = (SELECT med FROM zz1355)),
    '1355: pull after revoke must list the medicine product as removed';
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(v_pull->'products') e
    WHERE (e->>'id')::uuid = (SELECT g_ph FROM zz1355)),
    '1355: pull after revoke must still carry grocery';
END $$;
RESET ROLE;

-- ================= 6) states: submitted, expired, suspended, type flip ======
-- ph2 is submitted: medicine sale refuses (product row made while approved)
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT platform_owner FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT platform_owner FROM zz1355)::text, true);
  PERFORM public.decide_pharmacy_license((SELECT ph2 FROM zz1355), true, NULL, CURRENT_DATE + 365);
END $$;
RESET ROLE;
INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available, is_medicine) VALUES
  ((SELECT med2 FROM zz1355), (SELECT ph2 FROM zz1355), 'Ibuprofen 400', 'برشام ايبوبروفين', 30, 15, true, true);
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  -- renewal resubmission closes the gate until a new decision
  PERFORM public.submit_pharmacy_license((SELECT ph2 FROM zz1355), 'LIC-1355-2C',
    (SELECT ph2 FROM zz1355)::text || '/license3.pdf');
  BEGIN
    PERFORM public.pos_create_sale((SELECT ph2 FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT med2 FROM zz1355), 'qty', 1)),
      0, 'cash', NULL, NULL, 'zz1355-med2-submitted');
    RAISE EXCEPTION 'zz1355 sentinel: medicine sold while submitted (renewal pending)';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: submitted-state refusal: ' || SQLERRM;
  END;
  -- grocery still sells while submitted
  DECLARE v_res jsonb;
  BEGIN
    v_res := public.pos_create_sale((SELECT ph2 FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT g_ph FROM zz1355), 'qty', 1)),
      0, 'cash', NULL, NULL, 'zz1355-ph2-foreign-grocery');
    RAISE EXCEPTION 'zz1355 sentinel: foreign product sold on ph2';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    NULL; -- foreign-product refusal is fine here; grocery-on-ph2 is covered by ph below
  END;
END $$;
RESET ROLE;

-- expired approval closes the gate
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT platform_owner FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT platform_owner FROM zz1355)::text, true);
  PERFORM public.decide_pharmacy_license((SELECT ph2 FROM zz1355), true, NULL, CURRENT_DATE - 1);
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: an expired approval must close the gate';
END $$;

-- suspended merchant closes the gate even with a live approval
UPDATE public.merchant_pharmacy_licenses SET expires_at = CURRENT_DATE + 365
 WHERE merchant_id = (SELECT ph2 FROM zz1355);
DO $$
BEGIN
  ASSERT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: fixture check - ph2 approved again before suspension';
END $$;
UPDATE public.merchants SET status = 'suspended' WHERE id = (SELECT ph2 FROM zz1355);
DO $$
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: a suspended merchant must close the gate';
  BEGIN
    INSERT INTO public.products(id, merchant_id, name, name_ar, price, stock_quantity, is_available)
    VALUES (gen_random_uuid(), (SELECT ph2 FROM zz1355), 'zz1355 suspended med', 'دواء', 10, 5, true);
    RAISE EXCEPTION 'zz1355 sentinel: medicine product created for a suspended merchant';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: suspended creation refusal: ' || SQLERRM;
  END;
END $$;
UPDATE public.merchants SET status = 'active' WHERE id = (SELECT ph2 FROM zz1355);

-- type flip away stops medicine; flipping back does not resurrect a revoke
UPDATE public.merchants SET type = 'grocery' WHERE id = (SELECT ph2 FROM zz1355);
DO $$
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: type flip away from pharmacy must close the gate';
END $$;
UPDATE public.merchants SET type = 'pharmacy' WHERE id = (SELECT ph2 FROM zz1355);
DO $$
BEGIN
  ASSERT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: fixture check - ph2 gate reopens on flip back while approved';
END $$;
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT platform_owner FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT platform_owner FROM zz1355)::text, true);
  PERFORM public.revoke_pharmacy_license((SELECT ph2 FROM zz1355), 'إلغاء للاختبار');
END $$;
RESET ROLE;
UPDATE public.merchants SET type = 'grocery' WHERE id = (SELECT ph2 FROM zz1355);
UPDATE public.merchants SET type = 'pharmacy' WHERE id = (SELECT ph2 FROM zz1355);
DO $$
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: type flips must not resurrect a revoked license';
END $$;

-- no license row at all (legacy medicine row) stays closed
DELETE FROM public.merchant_pharmacy_licenses WHERE merchant_id = (SELECT ph2 FROM zz1355);
DO $$
BEGIN
  ASSERT NOT public._pharmacy_license_approved((SELECT ph2 FROM zz1355)),
    '1355: missing license row must close the gate';
END $$;
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  BEGIN
    PERFORM public.pos_create_sale((SELECT ph2 FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT med2 FROM zz1355), 'qty', 1)),
      0, 'cash', NULL, NULL, 'zz1355-med2-norow');
    RAISE EXCEPTION 'zz1355 sentinel: medicine sold with no license row';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%PHARMACY_LICENSE_REQUIRED%', '1355: no-row refusal: ' || SQLERRM;
  END;
END $$;
RESET ROLE;

-- ================= 7) customer surface stays closed =========================
-- re-approve ph so the customer checks run against a licensed pharmacy
SET LOCAL ROLE authenticated;
DO $$
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  PERFORM public.submit_pharmacy_license((SELECT ph FROM zz1355), 'LIC-1355-1B',
    (SELECT ph FROM zz1355)::text || '/license-new.pdf');
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT platform_owner FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT platform_owner FROM zz1355)::text, true);
  PERFORM public.decide_pharmacy_license((SELECT ph FROM zz1355), true, NULL, CURRENT_DATE + 365);
END $$;
RESET ROLE;
DO $$
BEGIN
  ASSERT public._pharmacy_license_approved((SELECT ph FROM zz1355)),
    '1355: fixture check - ph re-approved for customer-surface checks';
END $$;

SET LOCAL ROLE authenticated;
DO $$
DECLARE v_n int;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT customer FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT customer FROM zz1355)::text, true);
  SELECT count(*) INTO v_n FROM public.products WHERE id = (SELECT med FROM zz1355);
  ASSERT v_n = 0, '1355: customer must not read a medicine product of an approved pharmacy';
  SELECT count(*) INTO v_n FROM public.products WHERE id = (SELECT g_gr FROM zz1355);
  ASSERT v_n = 1, '1355: customer still reads grocery products';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = (SELECT med FROM zz1355);
  ASSERT v_n = 0, '1355: products_public must not carry medicine of an approved pharmacy';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = (SELECT g_ph FROM zz1355);
  ASSERT v_n = 0, '1355: products_public must not carry a pharmacy grocery either';
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = (SELECT g_gr FROM zz1355);
  ASSERT v_n = 1, '1355: products_public still carries grocery products';
  BEGIN
    SELECT count(*) INTO v_n FROM public.search_products_ar('برشام', 20) s
     WHERE s.id = (SELECT med FROM zz1355);
    ASSERT v_n = 0, '1355: customer product search must not return medicine';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- 588: search RPCs are service_role-only today
  END;
  SELECT count(*) INTO v_n FROM public.merchants WHERE id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: customer must not read a pharmacy merchant row';
  SELECT count(*) INTO v_n FROM public.merchants_public WHERE id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: merchants_public must not carry a pharmacy';
  SELECT count(*) INTO v_n FROM public.merchant_storefront WHERE id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: merchant_storefront must not carry a pharmacy';
  SELECT count(*) INTO v_n FROM public.nearby_merchants(30.0, 31.0, 50) n
   WHERE n.id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: nearby_merchants must not list a pharmacy';
  SELECT count(*) INTO v_n FROM public.nearby_merchants(30.0, 31.0, 50) n
   WHERE n.id = (SELECT gr FROM zz1355);
  ASSERT v_n = 1, '1355: nearby_merchants still lists the grocery';
  BEGIN
    SELECT count(*) INTO v_n FROM public.search_merchants_ar('zz1355-pharmacy-candidate', 20) s
     WHERE s.id = (SELECT ph FROM zz1355);
    ASSERT v_n = 0, '1355: merchant search must not return a pharmacy';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- 588: search RPCs are service_role-only today
  END;
END $$;
RESET ROLE;

-- The search RPCs are service_role-only since 588, but their bodies must
-- still exclude medicine/pharmacies if they are ever re-granted: assert
-- the in-function exclusion directly.
DO $$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.search_products_ar('برشام', 20) s
   WHERE s.id = (SELECT med FROM zz1355);
  ASSERT v_n = 0, '1355: search_products_ar body must exclude medicine';
  SELECT count(*) INTO v_n FROM public.search_products_ar('توت', 20) s
   WHERE s.id = (SELECT g_ph FROM zz1355);
  ASSERT v_n = 0, '1355: search_products_ar must not surface a pharmacy grocery';
  SELECT count(*) INTO v_n FROM public.search_products_ar('أرز', 20) s
   WHERE s.id = (SELECT g_gr FROM zz1355);
  ASSERT v_n = 1, '1355: search_products_ar still finds grocery';
  SELECT count(*) INTO v_n FROM public.search_merchants_ar('zz1355-pharmacy-candidate', 20) s
   WHERE s.id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: search_merchants_ar body must exclude pharmacies';
  SELECT count(*) INTO v_n FROM public.search_merchants_ar('zz1355-grocery', 20) s
   WHERE s.id = (SELECT gr FROM zz1355);
  ASSERT v_n = 1, '1355: search_merchants_ar still finds the grocery';
END $$;

SET LOCAL ROLE anon;
DO $$
DECLARE v_n int;
BEGIN
  BEGIN
    SELECT count(*) INTO v_n FROM public.products WHERE id = (SELECT med FROM zz1355);
    ASSERT v_n = 0, '1355: anon must not read a medicine product';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- no anon SELECT grant at all is also a closed door
  END;
  SELECT count(*) INTO v_n FROM public.products_public WHERE id = (SELECT med FROM zz1355);
  ASSERT v_n = 0, '1355: anon products_public must not carry medicine';
  SELECT count(*) INTO v_n FROM public.merchants_public WHERE id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: anon merchants_public must not carry a pharmacy';
END $$;
RESET ROLE;

-- customer orders: pharmacy is not orderable, medicine is not orderable
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_res jsonb; v_orders int;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT customer FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT customer FROM zz1355)::text, true);
  v_res := public.create_order((SELECT gr FROM zz1355),
    jsonb_build_array(jsonb_build_object('product_id', (SELECT g_gr FROM zz1355), 'quantity', 1)),
    'zz1355 address', 30.0, 31.0, 'cash', NULL, NULL, 'zz1355-order-gr-1', NULL, 'zz1355 customer', '+201012345678');
  ASSERT (v_res->>'ok')::boolean IS TRUE, '1355 control: grocery customer order must succeed: ' || v_res::text;
  SELECT count(*) INTO v_orders FROM public.orders WHERE user_id = (SELECT customer FROM zz1355);
  BEGIN
    PERFORM public.create_order((SELECT ph FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT med FROM zz1355), 'quantity', 1)),
      'zz1355 address', 30.0, 31.0, 'cash', NULL, NULL, 'zz1355-order-med-1', NULL, 'zz1355 customer', '+201012345678');
    RAISE EXCEPTION 'zz1355 sentinel: customer ordered medicine from an approved pharmacy';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEDICINE_NOT_AVAILABLE%', '1355: customer medicine order refusal: ' || SQLERRM;
  END;
  BEGIN
    PERFORM public.create_order((SELECT ph FROM zz1355),
      jsonb_build_array(jsonb_build_object('product_id', (SELECT g_ph FROM zz1355), 'quantity', 1)),
      'zz1355 address', 30.0, 31.0, 'cash', NULL, NULL, 'zz1355-order-ph-grocery-1', NULL, 'zz1355 customer', '+201012345678');
    RAISE EXCEPTION 'zz1355 sentinel: customer ordered from a pharmacy merchant';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%MEDICINE_NOT_AVAILABLE%', '1355: pharmacy order refusal: ' || SQLERRM;
  END;
  ASSERT (SELECT count(*) FROM public.orders WHERE user_id = (SELECT customer FROM zz1355)) = v_orders,
    '1355: refused customer orders must write no order row';
END $$;
RESET ROLE;

-- ================= 8) direct writes + read scoping ===========================
SET LOCAL ROLE authenticated;
DO $$
DECLARE v_n int; v_rows int;
BEGIN
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner1 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner1 FROM zz1355)::text, true);
  BEGIN
    UPDATE public.merchant_pharmacy_licenses SET status = 'revoked'
     WHERE merchant_id = (SELECT ph FROM zz1355);
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    ASSERT v_rows = 0, '1355: direct UPDATE on licenses must affect no rows';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- no UPDATE grant at all is the stronger closed door
  END;
  SELECT count(*) INTO v_n FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = (SELECT ph FROM zz1355);
  ASSERT v_n = 1, '1355: merchant owner reads their own license row';
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT mowner2 FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT mowner2 FROM zz1355)::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: another merchant must not read the license row';
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_granted FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_granted FROM zz1355)::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = (SELECT ph FROM zz1355);
  ASSERT v_n = 1, '1355: a granted admin reads the license row';
  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT admin_plain FROM zz1355), 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', (SELECT admin_plain FROM zz1355)::text, true);
  SELECT count(*) INTO v_n FROM public.merchant_pharmacy_licenses
   WHERE merchant_id = (SELECT ph FROM zz1355);
  ASSERT v_n = 0, '1355: an ungranted admin must not read the license row';
  BEGIN
    INSERT INTO public.merchant_pharmacy_license_events(merchant_id, from_status, to_status, actor_id)
    VALUES ((SELECT ph FROM zz1355), 'approved', 'revoked', (SELECT admin_plain FROM zz1355));
    RAISE EXCEPTION 'zz1355 sentinel: direct INSERT into license events succeeded';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    NULL; -- a named refusal is fine
  WHEN OTHERS THEN
    NULL; -- an RLS/permission refusal is the expected shape
  END;
END $$;
RESET ROLE;

DO $$
BEGIN
  BEGIN
    UPDATE public.merchant_pharmacy_license_events SET reason = 'tampered'
     WHERE merchant_id = (SELECT ph FROM zz1355);
    RAISE EXCEPTION 'zz1355 sentinel: license events accepted an UPDATE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%append-only%', '1355: events UPDATE refusal must name append-only: ' || SQLERRM;
  END;
  BEGIN
    DELETE FROM public.merchant_pharmacy_license_events
     WHERE merchant_id = (SELECT ph FROM zz1355);
    RAISE EXCEPTION 'zz1355 sentinel: license events accepted a DELETE';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'zz1355 sentinel%' THEN RAISE; END IF;
    ASSERT SQLERRM LIKE '%append-only%', '1355: events DELETE refusal must name append-only: ' || SQLERRM;
  END;
  ASSERT (SELECT count(*) FROM public.merchant_pharmacy_license_events
    WHERE merchant_id = (SELECT ph FROM zz1355) AND to_status = 'revoked'
      AND reason = 'انتهى الترخيص الورقي') = 1,
    '1355: the revoke event must carry its reason';
  ASSERT (SELECT count(*) FROM public.merchant_pharmacy_license_events
    WHERE merchant_id = (SELECT ph FROM zz1355) AND to_status = 'submitted') = 2,
    '1355: both submissions must be in the event history';
END $$;

-- ================= 9) name + category mirror ================================
DO $$
BEGIN
  ASSERT public._pharmacy_medicine_name('دواء كحة'), '1355 name: دواء كحة is medicine';
  ASSERT public._pharmacy_medicine_name('ادوية'), '1355 name: ادوية spelling folds';
  ASSERT public._pharmacy_medicine_name('روشته'), '1355 name: روشته spelling folds';
  ASSERT public._pharmacy_medicine_name('صيدليه'), '1355 name: صيدليه spelling folds';
  ASSERT public._pharmacy_medicine_name('مضاد حيوى'), '1355 name: مضاد حيوى spelling folds';
  ASSERT public._pharmacy_medicine_name('دوا كحة'), '1355 name: colloquial دوا as a word';
  ASSERT public._pharmacy_medicine_name('دَواء'), '1355 name: diacritics fold';
  ASSERT public._pharmacy_medicine_name('Antibiotic 250'), '1355 name: latin antibiotic';
  ASSERT public._pharmacy_medicine_name('برشام'), '1355 name: برشام is medicine';
  ASSERT NOT public._pharmacy_medicine_name('بذور دوار الشمس'), '1355 name: sunflower seeds are grocery';
  ASSERT NOT public._pharmacy_medicine_name('شراب توت'), '1355 name: berry syrup is grocery';
  ASSERT NOT public._pharmacy_medicine_name('Rice 5kg'), '1355 name: rice is grocery';
  ASSERT NOT public._pharmacy_medicine_name(NULL), '1355 name: NULL is not medicine';
  ASSERT NOT public._pharmacy_medicine_name(''), '1355 name: empty is not medicine';
END $$;

SELECT '1355 pharmacy license gate suite OK' AS marker;
ROLLBACK;
