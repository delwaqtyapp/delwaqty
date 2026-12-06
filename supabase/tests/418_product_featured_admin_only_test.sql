-- 418 regression: products.is_featured admin-only gate (trigger + scoped RPC)
-- plus the 413 red team round 1 function/field guard assertions.
-- Synthetic fixtures, created below in the DECLARE block and rolled back.
-- This file used to run against the staging QA accounts by hard-coded UUID; those
-- rows exist nowhere in the repository - no migration, seed or CI step creates
-- them - so the suite could not run on a database built by the chain. The roles
-- exercised are the same shapes, now built from gen_random_uuid():
--   owner              role 'owner'
--   admin (plain)      role 'admin' + active admin_management, no region assignment
--   admin (village)    role 'admin' + active admin_management, region assignment
--                      scope 'self' on the region the fixture merchant resolves to,
--                      plus a MERCHANT_EDIT grant
--   admin (suspended)  role 'admin' + admin_management row with is_active false
--   admin (Cairo)      role 'admin' + active admin_management, region assignment on
--                      the seeded Cairo governorate (00000000-...-107) scope
--                      'descendants', plus a MERCHANT_EDIT grant: out of region
--   customer, driver, merchant owner (promoted to admin inside the transaction)
-- The merchant's region is not hard-coded: the fixture places the merchant at a
-- real point and resolves the region with the same function the RPC uses
-- (_point_region_id -> _ops_scope_region), then assigns the scoped admins there.
BEGIN;
DO $$
DECLARE
  v_owner    uuid := gen_random_uuid();
  v_admin    uuid := gen_random_uuid();
  v_customer uuid := gen_random_uuid();
  v_driver_u uuid := gen_random_uuid();
  v_driver   uuid := gen_random_uuid();
  v_merch_u  uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_product  uuid := gen_random_uuid();
  v_admin_village uuid := gen_random_uuid();
  v_admin_plain   uuid;   -- the same admin as v_admin: active, no region assignment
  v_admin_susp    uuid := gen_random_uuid();
  v_admin_cairo   uuid := gen_random_uuid();
  v_cairo    uuid := '00000000-0000-0000-0000-000000000107'; -- seeded Cairo governorate (301_geo_seed_01)
  v_lat double precision := 31.2000;  -- Alexandria: outside the Cairo governorate subtree
  v_lon double precision := 29.9187;
  v_region   uuid;        -- resolved from (v_lat, v_lon) below, never hard-coded
  v_err  text;
  v_j    jsonb;
  v_new  uuid;
BEGIN
  v_admin_plain := v_admin;
  -- The merchant's region, resolved exactly as admin_set_product_featured resolves
  -- it: _point_region_id over the merchant's coordinates, then _ops_scope_region.
  -- The scoped admins are assigned on the result, so the fixture does not depend on
  -- a hard-coded region id and does not drift if the geo seed changes.
  v_region := public._ops_scope_region(public._point_region_id(v_lat, v_lon));
  IF v_region IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.regions r
        WHERE r.id = v_region AND r.parent_region_id IS NOT NULL) THEN
    RAISE EXCEPTION '418 fixture: merchant point (%, %) resolved to % , which is not a sub-national region; the scoped-admin assertions would pass or fail for the wrong reason', v_lat, v_lon, v_region;
  END IF;
  IF v_region = v_cairo THEN
    RAISE EXCEPTION '418 fixture: merchant point resolved to the Cairo governorate itself';
  END IF;

  INSERT INTO auth.users(id, email)
    SELECT g, g::text||'@m418.invalid'
    FROM unnest(ARRAY[v_owner,v_admin,v_customer,v_driver_u,v_merch_u,
                      v_admin_village,v_admin_susp,v_admin_cairo]) g;
  INSERT INTO public.users(id, email, role)
    SELECT g, g::text||'@m418.invalid', r
    FROM (VALUES (v_owner,'owner'), (v_admin,'admin'), (v_customer,'customer'),
                 (v_driver_u,'driver'), (v_merch_u,'merchant'),
                 (v_admin_village,'admin'), (v_admin_susp,'admin'),
                 (v_admin_cairo,'admin')) AS x(g,r)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  -- v_admin and v_admin_plain: active, no region assignment.
  -- v_admin_village: active. v_admin_susp: the admin_management row exists but is
  -- inactive, which is what _is_active_admin_uid tests. v_admin_cairo: active.
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (v_admin, v_owner, true),
           (v_admin_village, v_owner, true),
           (v_admin_susp, v_owner, false),
           (v_admin_cairo, v_owner, true);
  INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open,
                               latitude, longitude)
    VALUES (v_merchant, v_merch_u, 'm418 store', 'grocery', 'active', true,
            v_lat, v_lon);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (v_driver, v_driver_u, 'm418 driver', 'approved', true, true, true,
            ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, is_featured)
    VALUES (v_product, v_merchant, 'm418 product', 10, true, false);
  INSERT INTO public.service_providers(id, user_id, name, category_type,
                                       is_verified, is_available)
    VALUES (gen_random_uuid(), v_driver_u, 'm418 provider', 'plumbing', true, true);
  -- The village-scoped admin: assignment and grant, as the staging row carried them.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    VALUES (v_admin_village, v_region, 'self', v_owner);
  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by)
    VALUES (v_admin_village, 'MERCHANT_EDIT', v_owner);
  -- ── (1) admin_effective_permissions authorization ─────────────────────────
  -- customer reading another admin's permissions: blocked
  PERFORM set_config('request.jwt.claim.sub', v_customer::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_err := NULL;
  BEGIN PERFORM public.admin_effective_permissions(v_admin);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'm413 t1: customer read admin effective permissions'; END IF;
  IF v_err NOT LIKE '%restricted to the subject%' THEN RAISE EXCEPTION 'm413 t1: wrong error: %', v_err; END IF;

  -- admin reading own permissions: allowed
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  v_j := public.admin_effective_permissions(v_admin);
  IF v_j IS NULL OR NOT (v_j ? 'role') THEN RAISE EXCEPTION 'm413 t1: admin self-read broken: %', v_j; END IF;

  -- owner reading an admin's permissions: allowed (is_admin path)
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_j := public.admin_effective_permissions(v_admin);
  IF v_j IS NULL OR NOT (v_j ? 'granted') THEN RAISE EXCEPTION 'm413 t1: owner read broken: %', v_j; END IF;

  -- anon: blocked
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'anon', true);
  v_err := NULL;
  BEGIN PERFORM public.admin_effective_permissions(v_admin);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'm413 t1: anon read admin effective permissions'; END IF;

  -- (2) anon caller predicate retained for RLS, supplied-id predicate revoked.
  ASSERT has_function_privilege('anon','public.is_admin()','EXECUTE'),'anon RLS caller predicate required';
  ASSERT NOT has_function_privilege('anon','public.is_admin(uuid)','EXECUTE'),'anon supplied-id predicate exposed';
  PERFORM set_config('role','anon',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  ASSERT NOT coalesce(public.is_admin(),false),'anon admin predicate must be false';
  PERFORM 1 FROM public.categories LIMIT 1;
  -- 556 closed anon's direct SELECT on products and service_providers and names
  -- products_public and service_providers_with_effective_pricing as the guest path
  -- (556:4-6). Repointed here, and the check now requires a visible row rather than
  -- the absence of an error: a bare PERFORM 1 ... LIMIT 1 would have passed on a
  -- view that returned nothing. categories is untouched by 556 and stays direct.
  ASSERT (SELECT count(*) FROM public.products_public) >= 1,
    'm413 t2: anon must see at least one product through products_public';
  ASSERT (SELECT count(*) FROM public.service_providers_with_effective_pricing) >= 1,
    'm413 t2: anon must see at least one provider through the effective-pricing view';
  PERFORM set_config('role','authenticated',true);
  -- ── 418 part 1: direct client feature writes denied (featured=false state) ─
  PERFORM set_config('role','none',true);
  INSERT INTO public.products(id,merchant_id,name,price,is_featured) VALUES(v_product,v_merchant,'zz418-fixture',1,false) ON CONFLICT(id) DO NOTHING;
  UPDATE public.products SET is_featured=false WHERE id=v_product;
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', v_merch_u::text,true);
  v_err:=NULL;
  BEGIN UPDATE public.products SET is_featured=true WHERE id=v_product;
  EXCEPTION WHEN insufficient_privilege THEN v_err:=SQLERRM; END;
  ASSERT v_err IS NOT NULL,'418: merchant self-feature update accepted';
  v_err:=NULL;
  BEGIN INSERT INTO public.products(merchant_id,name,price,is_featured) VALUES(v_merchant,'zz418-forged',1,true);
  EXCEPTION WHEN insufficient_privilege THEN v_err:=SQLERRM; END;
  ASSERT v_err IS NOT NULL,'418: merchant self-feature insert accepted';
  -- default-false insert and a normal price edit stay allowed
  INSERT INTO public.products(merchant_id,name,price,is_featured) VALUES(v_merchant,'zz418-plain',1,false);
  UPDATE public.products SET price=2 WHERE id=v_product;
  -- customer direct write: RLS hides the row (0 rows) or the trigger rejects;
  -- either way the column must stay false
  PERFORM set_config('request.jwt.claim.sub', v_customer::text,true);
  UPDATE public.products SET is_featured=true WHERE id=v_product;
  PERFORM set_config('role','none',true);
  ASSERT NOT (SELECT is_featured FROM public.products WHERE id=v_product),'418: customer feature update landed';
  -- anon direct write: same guarantee
  PERFORM set_config('role','anon',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  UPDATE public.products SET is_featured=true WHERE id=v_product;
  PERFORM set_config('role','none',true);
  ASSERT NOT (SELECT is_featured FROM public.products WHERE id=v_product),'418: anon feature update landed';
  PERFORM set_config('role','anon',true);
  -- anon cannot execute the admin RPC at all (EXECUTE revoked)
  v_err:=NULL;
  BEGIN PERFORM public.admin_set_product_featured(v_product,true);
  EXCEPTION WHEN OTHERS THEN v_err:=SQLERRM; END;
  ASSERT v_err IS NOT NULL,'418: anon executed admin RPC';
  PERFORM set_config('role','authenticated',true);
  -- ── (3) merchants.settlement_model guard ──────────────────────────────────
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', v_merch_u::text, true);
  -- benign merchant self-edit still works
  UPDATE public.merchants SET description = 'm413 probe' WHERE id = v_merchant;
  -- direct settlement_model write: blocked
  v_err := NULL;
  BEGIN UPDATE public.merchants SET settlement_model = 'direct' WHERE id = v_merchant;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'm413 t3: merchant set own settlement_model directly'; END IF;
  IF v_err NOT LIKE '%settlement_model%' THEN RAISE EXCEPTION 'm413 t3: wrong error: %', v_err; END IF;
  -- merchant self-service RPC (SECURITY DEFINER) still works
  v_j := public.merchant_set_settlement_model('platform');
  IF (v_j->>'ok') <> 'true' THEN RAISE EXCEPTION 'm413 t3: merchant_set_settlement_model RPC broke: %', v_j; END IF;
  -- admin direct write: allowed via is_admin() exemption (admin app flow)
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  UPDATE public.merchants SET settlement_model = 'direct' WHERE id = v_merchant;

  -- ── (4) users account-field guards ────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_customer::text, true);
  -- benign profile edit still works
  UPDATE public.users SET full_name = 'm413 probe' WHERE id = v_customer;
  -- each newly guarded column: blocked for direct client writes
  v_err := NULL;
  BEGIN UPDATE public.users SET status = 'suspended' WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%Status flag%' THEN RAISE EXCEPTION 'm413 t4: status not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.users SET role_key = 'regional_admin' WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%Role key%' THEN RAISE EXCEPTION 'm413 t4: role_key not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.users SET region_id = v_region WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%Region assignment%' THEN RAISE EXCEPTION 'm413 t4: region_id not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.users SET email = 'm413@probe.invalid' WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%Email%' THEN RAISE EXCEPTION 'm413 t4: email not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.users SET refusal_count = 99 WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%Refusal count%' THEN RAISE EXCEPTION 'm413 t4: refusal_count not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.users SET rejection_reason = 'x' WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%Rejection reason%' THEN RAISE EXCEPTION 'm413 t4: rejection_reason not guarded (%)', v_err; END IF;
  -- customer region preference flow (user_region_preferences) unaffected
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
  VALUES (v_customer, v_region, 'manual')
  ON CONFLICT (user_id) DO UPDATE SET region_id = EXCLUDED.region_id, source = EXCLUDED.source;
  -- direct region_id write stays blocked even for owner (RPC-only field)
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  v_err := NULL;
  BEGIN UPDATE public.users SET region_id = v_region WHERE id = v_customer;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL THEN RAISE EXCEPTION 'm413 t4: owner direct users.region_id write allowed'; END IF;
  -- SECURITY DEFINER admin RPC path still writes guarded users columns
  PERFORM public.admin_apply_role_template(v_admin, 'regional_admin', 'm413 probe');

  -- ── (5) drivers onboarding/activation guards ──────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', v_driver_u::text, true);
  -- benign driver self-edit still works
  UPDATE public.drivers SET vehicle_color = 'm413-probe' WHERE id = v_driver;
  v_err := NULL;
  BEGIN UPDATE public.drivers SET onboarding_step = 3 WHERE id = v_driver;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%onboarding_step%' THEN RAISE EXCEPTION 'm413 t5: onboarding_step not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.drivers SET onboarding_completed = true WHERE id = v_driver;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%onboarding_completed%' THEN RAISE EXCEPTION 'm413 t5: onboarding_completed not guarded (%)', v_err; END IF;
  v_err := NULL;
  BEGIN UPDATE public.drivers SET is_active = false WHERE id = v_driver;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS NULL OR v_err NOT LIKE '%is_active%' THEN RAISE EXCEPTION 'm413 t5: drivers.is_active not guarded (%)', v_err; END IF;
  -- captain onboarding RPC (SECURITY DEFINER) still writes onboarding_step
  v_j := public.submit_driver_onboarding(v_driver, p_onboarding_step => 2);
  IF (v_j->>'success') <> 'true' THEN RAISE EXCEPTION 'm413 t5: submit_driver_onboarding broke: %', v_j; END IF;
  -- captain online toggle (SECURITY INVOKER, unguarded columns) still works
  v_j := public.driver_set_online(v_driver, true);
  IF (v_j->>'success') <> 'true' THEN RAISE EXCEPTION 'm413 t5: driver_set_online broke: %', v_j; END IF;
  -- admin app direct is_active toggle: allowed via is_admin() exemption
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  UPDATE public.drivers SET is_active = false, is_online = false, status = 'offline' WHERE id = v_driver;

  -- ── 418 part 2: scoped RPC matrix + dual-role direct write ────────────────
  -- dual-role admin+merchant fixture (in-transaction, rolls back)
  PERFORM set_config('role','none',true);
  UPDATE public.users SET role='admin' WHERE id=v_merch_u;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES(v_merch_u,v_owner,true,v_owner);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES(v_merch_u,v_region,'self',v_owner);
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(v_merch_u,'MERCHANT_EDIT',v_owner);
  -- out-of-region admin fixture (Cairo governorate scope + grant)
  UPDATE public.users SET role='admin' WHERE id=v_admin_cairo;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES(v_admin_cairo,v_owner,true,v_owner);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES(v_admin_cairo,v_cairo,'descendants',v_owner);
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES(v_admin_cairo,'MERCHANT_EDIT',v_owner);
  PERFORM set_config('role','authenticated',true);
  -- dual-role direct client PATCH still denied: admins must use the RPC
  PERFORM set_config('request.jwt.claim.sub', v_merch_u::text,true);
  v_err:=NULL;
  BEGIN UPDATE public.products SET is_featured=true WHERE id=v_product;
  EXCEPTION WHEN insufficient_privilege THEN v_err:=SQLERRM; END;
  ASSERT v_err IS NOT NULL,'418: dual-role admin+merchant direct feature update accepted';
  -- owner RPC: success, featured true
  PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
  v_j:=public.admin_set_product_featured(v_product,true);
  ASSERT v_j->>'ok'='true','418: owner RPC denied';
  PERFORM set_config('role','none',true);
  ASSERT (SELECT is_featured FROM public.products WHERE id=v_product),'418: owner RPC did not set featured';
  PERFORM set_config('role','authenticated',true);
  -- with featured now true: merchant direct changes still denied, false insert ok
  PERFORM set_config('request.jwt.claim.sub', v_merch_u::text,true);
  v_err:=NULL;
  BEGIN UPDATE public.products SET is_featured=false WHERE id=v_product;
  EXCEPTION WHEN insufficient_privilege THEN v_err:=SQLERRM; END;
  ASSERT v_err IS NOT NULL,'418: merchant unfeature update accepted';
  INSERT INTO public.products(merchant_id,name,price,is_featured) VALUES(v_merchant,'zz418-plain2',1,false);
  -- scoped non-owner admin (village self scope + MERCHANT_EDIT): success
  PERFORM set_config('request.jwt.claim.sub', v_admin_village::text,true);
  v_j:=public.admin_set_product_featured(v_product,false);
  ASSERT v_j->>'ok'='true','418: scoped admin RPC denied: %',v_j;
  PERFORM set_config('role','none',true);
  ASSERT NOT (SELECT is_featured FROM public.products WHERE id=v_product),'418: scoped admin RPC did not unset featured';
  -- same admin with the MERCHANT_EDIT grant removed: denied
  DELETE FROM public.admin_permission_grants WHERE admin_id=v_admin_village AND permission='MERCHANT_EDIT';
  PERFORM set_config('role','authenticated',true);
  v_j:=public.admin_set_product_featured(v_product,true);
  ASSERT v_j->>'ok'='false' AND v_j->>'code'='FORBIDDEN','418: permissionless admin RPC allowed: %',v_j;
  -- unassigned admin: denied
  PERFORM set_config('request.jwt.claim.sub', v_admin_plain::text,true);
  v_j:=public.admin_set_product_featured(v_product,true);
  ASSERT v_j->>'ok'='false' AND v_j->>'code'='FORBIDDEN','418: unassigned admin RPC allowed: %',v_j;
  -- suspended admin: denied
  PERFORM set_config('request.jwt.claim.sub', v_admin_susp::text,true);
  v_j:=public.admin_set_product_featured(v_product,true);
  ASSERT v_j->>'ok'='false' AND v_j->>'code'='FORBIDDEN','418: suspended admin RPC allowed: %',v_j;
  -- out-of-region admin (Cairo scope + grant): denied
  PERFORM set_config('request.jwt.claim.sub', v_admin_cairo::text,true);
  v_j:=public.admin_set_product_featured(v_product,true);
  ASSERT v_j->>'ok'='false' AND v_j->>'code'='FORBIDDEN','418: out-of-region admin RPC allowed: %',v_j;
  -- null value and unknown product: rejected
  PERFORM set_config('request.jwt.claim.sub',v_owner::text,true);
  v_j:=public.admin_set_product_featured(v_product,NULL);
  ASSERT v_j->>'ok'='false' AND v_j->>'code'='INVALID_VALUE','418: NULL featured accepted: %',v_j;
  v_j:=public.admin_set_product_featured(gen_random_uuid(),true);
  ASSERT v_j->>'ok'='false' AND v_j->>'code'='NOT_FOUND','418: unknown product accepted: %',v_j;

  -- ── (7) signup-style insert unaffected (guards are UPDATE-only) ───────────
  v_new := gen_random_uuid();
  PERFORM set_config('request.jwt.claim.sub', v_new::text, true);
  INSERT INTO public.users(id, email, full_name, language, is_onboarded, role, user_type,
                           verification_status, is_biometric_enabled, account_status, status,
                           chat_calls_enabled, refusal_count)
  VALUES (v_new, 'm413-probe@example.invalid', 'm413 probe', 'ar', false,
          'customer', 'customer', 'approved', false, 'active', 'active', true, 0);
END $$;
SELECT '418+413 assertions passed; fixtures rolled back' AS result;
ROLLBACK;
