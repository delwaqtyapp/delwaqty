-- 413 regression: red team round 1 function authorization + sensitive-field guards.
-- Synthetic fixtures, created below in the DECLARE block and rolled back.
-- This file used to run against the staging QA accounts by hard-coded UUID; those
-- rows exist nowhere in the repository - no migration, seed or CI step creates
-- them - so the suite could not run on a database built by the chain, and its first
-- call made the failure read like a permissions change. The roles exercised are the
-- same shapes, now built from gen_random_uuid(): owner, admin (active
-- admin_management row), customer, driver, merchant with one product and one
-- service provider.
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
  v_provider uuid := gen_random_uuid();
  v_region   uuid := gen_random_uuid();
  v_err  text;
  v_j    jsonb;
  v_new  uuid;
BEGIN
  -- Fixture shapes: an owner (role 'owner' makes _is_active_admin_uid true), an
  -- admin (role 'admin' plus an active admin_management row, exactly what that
  -- predicate tests), a customer, a driver, and a merchant with one product and one
  -- available service provider behind it for the anon catalogue check.
  INSERT INTO auth.users(id, email)
    SELECT g, g::text||'@m413.invalid'
    FROM unnest(ARRAY[v_owner,v_admin,v_customer,v_driver_u,v_merch_u]) g;
  INSERT INTO public.users(id, email, role)
    SELECT g, g::text||'@m413.invalid', r
    FROM (VALUES (v_owner,'owner'), (v_admin,'admin'), (v_customer,'customer'),
                 (v_driver_u,'driver'), (v_merch_u,'merchant')) AS x(g,r)
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (v_admin, v_owner, true);
  INSERT INTO public.regions(id, code, type, name_ar)
    VALUES (v_region, 'M413-R', 'village', 'm413 region');
  INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open)
    VALUES (v_merchant, v_merch_u, 'm413 store', 'grocery', 'active', true);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
    VALUES (v_driver, v_driver_u, 'm413 driver', 'approved', true, true, true,
            ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.products(id, merchant_id, name, price, is_available)
    VALUES (v_product, v_merchant, 'm413 product', 10, true);
  INSERT INTO public.service_providers(id, user_id, name, category_type,
                                       is_verified, is_available)
    VALUES (v_provider, v_driver_u, 'm413 provider', 'plumbing', true, true);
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

  -- ── (6) products.is_featured: merchant flow intentionally preserved ───────
  PERFORM set_config('request.jwt.claim.sub', v_merch_u::text, true);
  UPDATE public.products SET is_featured = true WHERE id = v_product;

  -- ── (7) signup-style insert unaffected (guards are UPDATE-only) ───────────
  v_new := gen_random_uuid();
  PERFORM set_config('request.jwt.claim.sub', v_new::text, true);
  INSERT INTO public.users(id, email, full_name, language, is_onboarded, role, user_type,
                           verification_status, is_biometric_enabled, account_status, status,
                           chat_calls_enabled, refusal_count)
  VALUES (v_new, 'm413-probe@example.invalid', 'm413 probe', 'ar', false,
          'customer', 'customer', 'approved', false, 'active', 'active', true, 0);
END $$;
SELECT 'm413 assertions passed; fixtures rolled back' AS result;
ROLLBACK;
