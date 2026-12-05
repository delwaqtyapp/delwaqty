-- Run after 672. Fixtures rolled back.
-- Verifies:
--   A. the setting exists and is the platform default: one column on the
--      singleton row, NOT NULL, DEFAULT 15, range 1..200; the admin setter and
--      its permission backstop exist.
--   B. create_order now bounds a merchant that declares no reach: with no
--      delivery_zones row and no merchant_profiles radius, a 28 km delivery is
--      refused with DELIVERY_OUT_OF_ZONE against the 15 km platform default,
--      while a ~1 km delivery passes the gate;
--   C. the merchant's own numbers still win: a 5 km profile radius refuses the
--      same 28 km delivery, and a 50 km zone radius admits it;
--   D. the setting drives the behaviour: after the owner raises it to 50 km the
--      merchant with nothing declared admits that delivery, and the plain
--      customer, the regional admin and a direct table write are all refused,
--      and a region-scoped admin cannot slip a platform-wide change in through a
--      direct table write either.
--
-- Every create_order call passes a distinct idempotency key (the 9th argument):
-- 566 makes the key mandatory and raises INVALID_IDEMPOTENCY_KEY before any
-- other work, so a keyless call never reaches the reach gate. The admitted
-- cases assert the NEXT failure (EMPTY_CART - the reach gate sits before the
-- cart check), which is the positive proof that the gate let the order through.
--
-- Every create_order call passes a distinct idempotency key (the 9th argument):
-- 566 makes the key mandatory and raises INVALID_IDEMPOTENCY_KEY before any
-- other work, so a keyless call would never reach the reach gate. The admitted
-- cases assert the NEXT failure (EMPTY_CART, since the reach gate sits before
-- the cart check), which is the positive proof the gate let the order through.
BEGIN;

DO $$
DECLARE
  cust   uuid := gen_random_uuid();
  own_u  uuid := gen_random_uuid();
  adm_u  uuid := gen_random_uuid();
  m_none uuid := gen_random_uuid();
  m_prof uuid := gen_random_uuid();
  m_zone uuid := gen_random_uuid();
  leaf_r uuid := gen_random_uuid();
  root_r uuid;
  v_err  text;
  v_res  jsonb;
  v_km   numeric;
  v_before numeric;
  v_def  text;
  -- ~28.4 km north of the fixture merchants, ~0.96 km for the near point
  far_lat  numeric := 30.30000000;
  near_lat numeric := 30.05300000;
  lng      numeric := 31.23570000;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[cust,own_u,adm_u]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@x.invalid','customer' FROM unnest(ARRAY[cust,own_u,adm_u]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id = own_u;
  UPDATE public.users SET role='admin' WHERE id = adm_u;

  SELECT r.id INTO root_r FROM public.regions r
   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF root_r IS NULL THEN
    RAISE EXCEPTION '672 test: no root region in the chain';
  END IF;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id)
  VALUES (leaf_r,'ZZ672LEAF','area','672 leaf','zz672leaf',root_r);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  VALUES (adm_u, own_u, true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope)
  VALUES (adm_u, leaf_r, 'self');
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
  VALUES (adm_u,'SETTINGS_EDIT',leaf_r,own_u);

  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude) VALUES
    (m_none, own_u, 'zz672 no reach',   'active', true, 30.04440000, lng),
    (m_prof, own_u, 'zz672 profile 5',  'active', true, 30.04440000, lng),
    (m_zone, own_u, 'zz672 zone 50',    'active', true, 30.04440000, lng);
  INSERT INTO public.merchant_profiles(merchant_id,user_id,max_delivery_radius_km,is_active)
  VALUES (m_prof, own_u, 5.0, true);
  INSERT INTO public.delivery_zones(merchant_id,name,radius_km,is_active)
  VALUES (m_zone,'zz672 zone',50.0,true);

  -- ─── A. structure ───────────────────────────────────────────────────────
  ASSERT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid='public.platform_settings'::regclass
                    AND attname='default_max_delivery_radius_km'
                    AND attnotnull AND NOT attisdropped),
    '672: the radius column is missing or nullable';
  ASSERT (SELECT pg_get_expr(d.adbin,d.adrelid) FROM pg_attrdef d
            JOIN pg_attribute a ON a.attrelid=d.adrelid AND a.attnum=d.adnum
           WHERE d.adrelid='public.platform_settings'::regclass
             AND a.attname='default_max_delivery_radius_km') = '15',
    '672: the radius default is not 15';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid='public.platform_settings'::regclass
                    AND conname='platform_settings_default_radius_check'),
    '672: the range check is missing';
  -- 783 split create_order into a wrapper and _create_order_impl; the radius
  -- logic lives in the implementation, so read whichever one exists.
  v_def := pg_get_functiondef(COALESCE(
    to_regprocedure('public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'),
    'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure));
  ASSERT position('672: platform-wide fallback' in v_def) > 0,
    '672: create_order has no platform fallback';
  ASSERT position('default_max_delivery_radius_km' in v_def) > 0,
    '672: create_order does not read the platform default';
  ASSERT position('DELIVERY_OUT_OF_ZONE' in v_def) > 0,
    '672: create_order lost the out-of-zone rejection';
  ASSERT to_regprocedure('public.admin_set_default_delivery_radius(numeric)') IS NOT NULL,
    '672: the admin setter is missing';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid='public.platform_settings'::regclass
                    AND tgname='trg_guard_default_delivery_radius'),
    '672: the permission backstop trigger is missing';

  -- ─── B + C. the reach check as a plain customer ─────────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- B1: nothing declared, 28.4 km -> the platform default refuses it
  v_err := null;
  BEGIN
    PERFORM public.create_order(m_none, '[]'::jsonb, 'zz672 far', far_lat, lng, 'cash', null, null, 'zz672-k1');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DELIVERY_OUT_OF_ZONE',
    format('672: a merchant with no reach accepted a 28 km delivery (%s)', coalesce(v_err,'<no error>'));

  -- B2: nothing declared, ~1 km -> past the reach gate (fails later on the empty cart)
  v_err := null;
  BEGIN
    PERFORM public.create_order(m_none, '[]'::jsonb, 'zz672 near', near_lat, lng, 'cash', null, null, 'zz672-k2');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'EMPTY_CART',
    format('672: a 1 km delivery did not clear the reach gate (%s)', coalesce(v_err,'<no error>'));

  -- C1: the merchant's own 5 km radius wins over the 15 km platform default
  v_err := null;
  BEGIN
    PERFORM public.create_order(m_prof, '[]'::jsonb, 'zz672 far', far_lat, lng, 'cash', null, null, 'zz672-k3');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DELIVERY_OUT_OF_ZONE',
    format('672: the merchant 5 km radius lost to the platform default (%s)', coalesce(v_err,'<no error>'));

  -- C2: the merchant's own 50 km zone admits the same delivery
  v_err := null;
  BEGIN
    PERFORM public.create_order(m_zone, '[]'::jsonb, 'zz672 far', far_lat, lng, 'cash', null, null, 'zz672-k4');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'EMPTY_CART',
    format('672: a 50 km zone did not admit a 28 km delivery (%s)', coalesce(v_err,'<no error>'));

  PERFORM set_config('role','none',true);

  -- ─── D. the setting is what changes the answer, and who may change it ───
  -- D1: a plain authenticated caller cannot call the setter
  v_err := null;
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.admin_set_default_delivery_radius(50);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NOT NULL AND position('insufficient_privilege' in v_err) = 1,
    format('672: a customer called the setter (%s)', coalesce(v_err,'<no error>'));

  -- D2: a regional admin holding a scoped SETTINGS_EDIT grant still cannot set a
  -- platform-wide value
  v_err := null;
  PERFORM set_config('request.jwt.claim.sub', adm_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',adm_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.admin_set_default_delivery_radius(50);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NOT NULL AND position('insufficient_privilege' in v_err) = 1,
    format('672: a regional admin set a platform-wide radius (%s)', coalesce(v_err,'<no error>'));

  -- D3: a direct table write cannot skip the permission either
  v_before := (SELECT default_max_delivery_radius_km FROM public.platform_settings WHERE id='default');
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.platform_settings SET default_max_delivery_radius_km = 99 WHERE id='default';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  v_km := (SELECT default_max_delivery_radius_km FROM public.platform_settings WHERE id='default');
  ASSERT v_km = v_before,
    format('672: a direct table write changed the radius (%s -> %s)', v_before, v_km);

  -- D3b: a region-scoped admin holds SETTINGS_EDIT only inside one leaf region,
  -- and the value is platform-wide. Since 367 the platform_settings UPDATE policy
  -- is _is_country_admin_uid(), so this write matches no row and reports nothing;
  -- if the policy is ever widened the guard trigger raises insufficient_privilege
  -- instead. Either way the platform-wide value must not move - that is the real
  -- check here, and the error shape is allowed to be either one.
  v_err := null;
  PERFORM set_config('request.jwt.claim.sub', adm_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',adm_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT public.is_admin(),
    '672: the fixture admin is not an active admin - D3b would pass vacuously';
  ASSERT public.has_permission('SETTINGS_EDIT'),
    '672: the fixture admin lost its scoped SETTINGS_EDIT grant - D3b would pass vacuously';
  BEGIN
    UPDATE public.platform_settings SET default_max_delivery_radius_km = 99 WHERE id='default';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NULL OR position('insufficient_privilege' in v_err) = 1,
    format('672: a region-scoped admin direct write failed with an unexpected error (%s)', v_err);
  ASSERT (SELECT default_max_delivery_radius_km FROM public.platform_settings WHERE id='default') = v_before,
    '672: the platform-wide radius changed under a region-scoped admin';

  -- D4: the owner can set it, and the new value is what create_order uses
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_set_default_delivery_radius(50);
  ASSERT (v_res->>'default_max_delivery_radius_km')::numeric = 50,
    format('672: the setter returned %s', v_res::text);
  PERFORM set_config('role','none',true);
  ASSERT (SELECT default_max_delivery_radius_km FROM public.platform_settings WHERE id='default') = 50,
    '672: the setter did not store 50';

  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := null;
  BEGIN
    PERFORM public.create_order(m_none, '[]'::jsonb, 'zz672 far', far_lat, lng, 'cash', null, null, 'zz672-k5');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'EMPTY_CART',
    format('672: raising the default to 50 km did not admit a 28 km delivery (%s)', coalesce(v_err,'<no error>'));
  PERFORM set_config('role','none',true);

  -- D5: and the range is enforced
  PERFORM set_config('request.jwt.claim.sub', own_u::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own_u,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := null;
  BEGIN
    PERFORM public.admin_set_default_delivery_radius(0);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err IS NOT NULL AND position('invalid_radius' in v_err) = 1,
    format('672: a zero radius was accepted (%s)', coalesce(v_err,'<no error>'));

  -- D6: restore the platform default for the rest of the chain
  PERFORM public.admin_set_default_delivery_radius(15);
  PERFORM set_config('role','none',true);
  ASSERT (SELECT default_max_delivery_radius_km FROM public.platform_settings WHERE id='default') = 15,
    '672: the platform default was not restored to 15';
END $$;

ROLLBACK;
