-- 843: driver_locations_select without the dead DELIVERY_LOCATION_VIEW arm.
-- The policy text no longer names the code, and the access matrix is unchanged.
-- Driver, owner and the customer of a live order read the row. An admin reads it
-- only through the separate 362 "driver location read" policy (member region
-- inside the admin's assignment), with no permission code: so an in-region admin
-- reads whether or not he holds a DELIVERY_LOCATION_VIEW grant, and an admin
-- with that grant but no region assignment reads nothing. A stranger reads
-- nothing. Rows are counted as `authenticated`, the role the app uses.
BEGIN;

CREATE TEMP TABLE t843 (own uuid, adm uuid, ag uuid, una uuid, cust uuid, mu uuid, du uuid, stg uuid,
                        reg uuid, m uuid, d uuid, o uuid) ON COMMIT DROP;
INSERT INTO t843 SELECT gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid();

INSERT INTO auth.users(id, email)
  SELECT own, 'z843.own@example.invalid' FROM t843
  UNION ALL SELECT adm,  'z843.adm@example.invalid'  FROM t843
  UNION ALL SELECT ag,   'z843.ag@example.invalid'   FROM t843
  UNION ALL SELECT una,  'z843.una@example.invalid'  FROM t843
  UNION ALL SELECT cust, 'z843.cust@example.invalid' FROM t843
  UNION ALL SELECT mu,   'z843.mu@example.invalid'   FROM t843
  UNION ALL SELECT du,   'z843.du@example.invalid'   FROM t843
  UNION ALL SELECT stg,  'z843.stg@example.invalid'  FROM t843;

-- handle_new_user makes every row 'customer'; roles are an UPDATE
UPDATE public.users SET role = 'owner'  WHERE id = (SELECT own FROM t843);
UPDATE public.users SET role = 'admin'  WHERE id IN (SELECT adm FROM t843 UNION SELECT ag FROM t843 UNION SELECT una FROM t843);
UPDATE public.users SET role = 'driver' WHERE id = (SELECT du  FROM t843);

-- a parentless region makes its admin country-level, so the admins sit on a child
INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (gen_random_uuid(), 'T843R', 'governorate', 'اختبار ٨٤٣ جذر', 'T843 root');
INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  SELECT reg, 'T843', 'city', 'اختبار ٨٤٣', 'T843',
         (SELECT id FROM public.regions WHERE code = 'T843R') FROM t843;
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT adm, own, true, own FROM t843
  UNION ALL SELECT ag, own, true, own FROM t843
  UNION ALL SELECT una, own, true, own FROM t843;
-- adm and ag are assigned to the driver's region; una is not
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  SELECT adm, reg, 'self', own FROM t843 UNION ALL SELECT ag, reg, 'self', own FROM t843;
-- the grant that opened nothing: adm and una hold it, ag does not
INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
  SELECT adm, 'DELIVERY_LOCATION_VIEW', NULL::uuid, own FROM t843
  UNION ALL SELECT una, 'DELIVERY_LOCATION_VIEW', NULL::uuid, own FROM t843;
INSERT INTO public.user_region_preferences(user_id, region_id, source)
  SELECT du, reg, 'manual' FROM t843;

INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                           accepts_deliveries, service_types, max_delivery_distance_km, max_weight_kg)
  SELECT d, du, 'z843 captain', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20 FROM t843;
INSERT INTO public.merchants(id, name, owner_user_id, type, status, is_open)
  SELECT m, 'z843 shop', mu, 'restaurant', 'active', true FROM t843;
INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, dispatch_status,
                          payment_status, payment_method, subtotal, total_amount, delivery_fee,
                          delivery_latitude, delivery_longitude)
  SELECT o, cust, m, d, 'delivering', 'ACCEPTED', 'unpaid', 'cash', 100, 120, 20, 30.001, 31.001 FROM t843;
INSERT INTO public.driver_locations(driver_id, latitude, longitude)
  SELECT d, 30.05, 31.25 FROM t843;

SELECT set_config('z843.' || k, v::text, true)
  FROM t843, LATERAL (VALUES ('own', own), ('adm', adm), ('ag', ag), ('una', una), ('cust', cust), ('du', du),
                             ('stg', stg), ('d', d)) AS x(k, v);

-- policy text and fixture sanity, as postgres
DO $$
DECLARE v_q text;
BEGIN
  SELECT qual INTO v_q FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'driver_locations' AND policyname = 'driver_locations_select';
  ASSERT v_q IS NOT NULL, '843: policy driver_locations_select is missing';
  ASSERT position('DELIVERY_LOCATION_VIEW' in v_q) = 0,
         '843: the policy still names DELIVERY_LOCATION_VIEW: ' || v_q;
  ASSERT position('_is_owner_uid' in v_q) > 0 AND position('dispatch_status' in v_q) > 0,
         '843: the owner or live-order arm is gone: ' || v_q;
  ASSERT public._is_active_admin_uid(current_setting('z843.adm')::uuid),
         '843 fixture: the admin must be active before a refusal is asserted';
  ASSERT (SELECT count(*) FROM public.driver_locations
           WHERE driver_id = current_setting('z843.d')::uuid) = 1,
         '843 fixture: the location row was not created';
END $$;

-- who reads the row: each as authenticated
CREATE TEMP TABLE r843 (who text, n int) ON COMMIT DROP;
GRANT ALL ON r843 TO authenticated;

DO $$
DECLARE
  w text;
  n int;
BEGIN
  FOREACH w IN ARRAY ARRAY['du', 'own', 'cust', 'adm', 'ag', 'una', 'stg'] LOOP
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', current_setting('z843.' || w), 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', current_setting('z843.' || w), true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    SELECT count(*) INTO n FROM public.driver_locations
     WHERE driver_id = current_setting('z843.d')::uuid;
    INSERT INTO r843 VALUES (w, n);
    EXECUTE 'RESET ROLE';
  END LOOP;
END $$;

DO $$
BEGIN
  ASSERT (SELECT n FROM r843 WHERE who = 'du')  = 1, '843: the driver cannot read his own row';
  ASSERT (SELECT n FROM r843 WHERE who = 'own') = 1, '843: the owner cannot read';
  ASSERT (SELECT n FROM r843 WHERE who = 'cust') = 1, '843: the customer of a live order cannot read';
  ASSERT (SELECT n FROM r843 WHERE who = 'adm') = 1,
         '843: an in-region admin reads through the 362 member-scope policy';
  ASSERT (SELECT n FROM r843 WHERE who = 'ag') = 1,
         '843: an in-region admin WITHOUT the grant reads too, so the grant was never the gate';
  ASSERT (SELECT n FROM r843 WHERE who = 'una') = 0,
         '843: an admin with the grant but no region assignment must read nothing';
  ASSERT (SELECT n FROM r843 WHERE who = 'stg') = 0, '843: a stranger must read nothing';
  RAISE NOTICE '843 driver_locations_select: all assertions passed';
END $$;

ROLLBACK;
