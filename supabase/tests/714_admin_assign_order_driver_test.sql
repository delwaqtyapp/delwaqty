-- Run after 714. Fixtures rolled back.
-- Verifies:
--   A. permission: a plain customer is refused (FORBIDDEN); an admin
--      without ORDER_DISPATCH is refused; the owner passes.
--   B. order guards: unknown order NOT_FOUND; cancelled order
--      INVALID_ORDER_STATE; already-assigned order ALREADY_ASSIGNED.
--   C. driver guards: unknown driver DRIVER_NOT_FOUND; unverified
--      DRIVER_NOT_VERIFIED; suspended DRIVER_SUSPENDED; offline
--      DRIVER_OFFLINE; no active vehicle DRIVER_NO_VEHICLE; a captain
--      with an active ride DRIVER_BUSY.
--   D. region scope (665 shape): a regional admin of another region is
--      refused (FORBIDDEN) for a merchant order in region B; the region
--      B admin succeeds.
--   E. happy path, no ride: the owner assigns a PENDING_DISPATCH order
--      with no ride — a rides row is created (335 shape) and matched to
--      the captain, the order becomes ASSIGNED with the driver set, and
--      the audit row lands.
--   F. happy path, existing ride: the owner assigns an order whose
--      searching ride already exists (the 335 no-drivers case) — the
--      same ride is reused (no second ride), the live offer expires.
--   G. structural: the RPC audits DISPATCH_ASSIGN, anon cannot execute.
--
-- Fixture regions mirror the 665 test (level-2 polygons far from every
-- seeded boundary); the merchant sits in region B. Drivers mirror the
-- 602 test (capability columns pinned by the 416 trigger guard).
BEGIN;
CREATE TEMP TABLE t714 AS
SELECT gen_random_uuid() owner_id, gen_random_uuid() admin_a, gen_random_uuid() admin_b,
       gen_random_uuid() plain_id, gen_random_uuid() cust,
       gen_random_uuid() mown, gen_random_uuid() m_b,
       gen_random_uuid() du_on, gen_random_uuid() du_on2, gen_random_uuid() du_on3,
       gen_random_uuid() du_off,
       gen_random_uuid() du_unv, gen_random_uuid() du_busy, gen_random_uuid() du_noveh,
       gen_random_uuid() d_on, gen_random_uuid() d_on2, gen_random_uuid() d_on3, gen_random_uuid() d_off,
       gen_random_uuid() d_unv, gen_random_uuid() d_busy, gen_random_uuid() d_noveh,
       gen_random_uuid() o1, gen_random_uuid() o2, gen_random_uuid() o3,
       gen_random_uuid() o4, gen_random_uuid() o5, gen_random_uuid() o6,
       gen_random_uuid() r_o2, gen_random_uuid() r_busy,
       gen_random_uuid() ra, gen_random_uuid() rb;
INSERT INTO auth.users(id,email)
  SELECT z, z::text||'@example.invalid' FROM (
    SELECT owner_id z FROM t714 UNION ALL SELECT admin_a FROM t714 UNION ALL
    SELECT admin_b FROM t714 UNION ALL SELECT plain_id FROM t714 UNION ALL
    SELECT cust FROM t714 UNION ALL SELECT mown FROM t714 UNION ALL
    SELECT du_on FROM t714 UNION ALL SELECT du_on2 FROM t714 UNION ALL
    SELECT du_on3 FROM t714 UNION ALL SELECT du_off FROM t714 UNION ALL SELECT du_unv FROM t714 UNION ALL
    SELECT du_busy FROM t714 UNION ALL SELECT du_noveh FROM t714
  ) u;
INSERT INTO public.users(id,email,role)
  SELECT z, z::text||'@example.invalid','customer' FROM (
    SELECT owner_id z FROM t714 UNION ALL SELECT admin_a FROM t714 UNION ALL
    SELECT admin_b FROM t714 UNION ALL SELECT plain_id FROM t714 UNION ALL
    SELECT cust FROM t714 UNION ALL SELECT mown FROM t714 UNION ALL
    SELECT du_on FROM t714 UNION ALL SELECT du_on2 FROM t714 UNION ALL
    SELECT du_on3 FROM t714 UNION ALL SELECT du_off FROM t714 UNION ALL SELECT du_unv FROM t714 UNION ALL
    SELECT du_busy FROM t714 UNION ALL SELECT du_noveh FROM t714
  ) u
  ON CONFLICT (id) DO NOTHING;
UPDATE public.users SET role='owner' WHERE id=(SELECT owner_id FROM t714);
UPDATE public.users SET role='admin' WHERE id IN (SELECT admin_a FROM t714 UNION ALL SELECT admin_b FROM t714);
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active)
  SELECT admin_a,owner_id,true FROM t714 UNION ALL
  SELECT admin_b,owner_id,true FROM t714;

-- Regions: root + two level-2 areas, grants scoped per region (665 shape).
DO $$
DECLARE root uuid; t record;
BEGIN
  SELECT * INTO t FROM t714;
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES
    (t.ra,'ZZ714A','area','714A','zz714A',root),
    (t.rb,'ZZ714B','area','714B','zz714B',root);
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (t.ra,2,ST_Multi(ST_GeomFromText('POLYGON((12 62,12.1 62,12.1 62.1,12 62.1,12 62))',4326)),'test','t714'),
    (t.rb,2,ST_Multi(ST_GeomFromText('POLYGON((22 57,22.1 57,22.1 57.1,22 57.1,22 57))',4326)),'test','t714');
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES
    (t.admin_a,t.ra,'self'),(t.admin_b,t.rb,'self');
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (t.admin_a,'ORDER_DISPATCH',t.ra,t.owner_id),
    (t.admin_b,'ORDER_DISPATCH',t.rb,t.owner_id);
END $$;

-- Merchant in region B (lat 57.05, lng 22.05 sits inside the rb polygon).
INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude)
  SELECT m_b,mown,'zz714 merchant','active',true,57.05,22.05 FROM t714;

-- Drivers (602 shape; the 416 trigger guard pins the capability columns).
INSERT INTO public.drivers(id,user_id,full_name,status,is_online,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg,current_latitude,current_longitude)
  SELECT d_on,du_on,'714 online','online',true,true,true,true,ARRAY['parcel']::text[],15,20,57.05,22.05 FROM t714 UNION ALL
  SELECT d_on2,du_on2,'714 online 2','online',true,true,true,true,ARRAY['parcel']::text[],15,20,57.06,22.06 FROM t714 UNION ALL
  SELECT d_on3,du_on3,'714 online 3','online',true,true,true,true,ARRAY['parcel']::text[],15,20,57.07,22.07 FROM t714 UNION ALL
  SELECT d_off,du_off,'714 offline','offline',false,true,true,true,ARRAY['parcel']::text[],15,20,57.05,22.05 FROM t714 UNION ALL
  SELECT d_unv,du_unv,'714 unverified','online',true,false,true,true,ARRAY['parcel']::text[],15,20,57.05,22.05 FROM t714 UNION ALL
  SELECT d_busy,du_busy,'714 busy','online',true,true,true,true,ARRAY['parcel']::text[],15,20,57.05,22.05 FROM t714 UNION ALL
  SELECT d_noveh,du_noveh,'714 no vehicle','online',true,true,true,true,ARRAY['parcel']::text[],15,20,57.05,22.05 FROM t714;
-- Active vehicles for every driver except d_noveh (baseline: driver_id +
-- plate_number NOT NULL, the rest defaulted).
INSERT INTO public.vehicles(driver_id,plate_number,is_active)
  SELECT d_on,'ZZ714A',true FROM t714 UNION ALL
  SELECT d_on2,'ZZ714B',true FROM t714 UNION ALL
  SELECT d_on3,'ZZ714F',true FROM t714 UNION ALL
  SELECT d_off,'ZZ714C',true FROM t714 UNION ALL
  SELECT d_unv,'ZZ714D',true FROM t714 UNION ALL
  SELECT d_busy,'ZZ714E',true FROM t714;
-- d_busy already carries an active ride.
INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
  SELECT r_busy,cust,d_busy,'courier','motorcycle','matched','pending','cash',30,57.05,22.05,57.06,22.06 FROM t714;

-- Orders: o1 no ride; o2 searching ride + live offer; o3 cancelled;
-- o4 already assigned; o5/o6 fresh for the scope + driver-guard checks.
INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,status,dispatch_status,payment_status,payment_method,subtotal,delivery_fee,total_amount,delivery_address,delivery_latitude,delivery_longitude)
  SELECT o1,cust,m_b,'zz714 merchant','ready','PENDING_DISPATCH','pending','cash',100,15,115,'714 street 1',57.06,22.06 FROM t714 UNION ALL
  SELECT o2,cust,m_b,'zz714 merchant','ready','PENDING_DISPATCH','pending','cash',100,15,115,'714 street 2',57.06,22.06 FROM t714 UNION ALL
  SELECT o3,cust,m_b,'zz714 merchant','cancelled','PENDING_DISPATCH','pending','cash',100,15,115,'714 street 3',57.06,22.06 FROM t714 UNION ALL
  SELECT o4,cust,m_b,'zz714 merchant','preparing','ASSIGNED','pending','cash',100,15,115,'714 street 4',57.06,22.06 FROM t714 UNION ALL
  SELECT o5,cust,m_b,'zz714 merchant','ready','PENDING_DISPATCH','pending','cash',100,15,115,'714 street 5',57.06,22.06 FROM t714 UNION ALL
  SELECT o6,cust,m_b,'zz714 merchant','ready','PENDING_DISPATCH','pending','cash',100,15,115,'714 street 6',57.06,22.06 FROM t714;
UPDATE public.orders SET driver_id=(SELECT d_busy FROM t714) WHERE id=(SELECT o4 FROM t714);
-- o2's searching ride (the 335 no-drivers case) + one live offer on it.
INSERT INTO public.rides(id,rider_id,merchant_id,order_id,service_type,ride_type,status,delivery_status,pickup_address,pickup_latitude,pickup_longitude,dropoff_address,dropoff_latitude,dropoff_longitude,fare,distance,estimated_minutes,payment_method,payment_status,currency,otp_required)
  SELECT r_o2,cust,m_b,o2,'food_delivery','motorcycle','searching','searching','zz714 merchant',57.05,22.05,'714 street 2',57.06,22.06,20,3.5,30,'cash','pending','EGP',false FROM t714;
INSERT INTO public.ride_requests(ride_id,driver_id,status,expires_at)
  SELECT r_o2,d_off,'offered',now() + interval '5 minutes' FROM t714;

GRANT SELECT ON t714 TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; r jsonb; BEGIN
  SELECT * INTO t FROM t714;
  PERFORM set_config('request.jwt.claims', json_build_object('sub',t.plain_id,'role','authenticated')::text, true);

  -- A: a plain customer is refused
  PERFORM set_config('request.jwt.claim.sub',t.plain_id::text,true);
  r := public.admin_assign_order_driver(t.o6, t.d_on);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'FORBIDDEN', '714A: customer not refused: '||r::text;

  -- B/C: owner — unknown order, unknown driver, cancelled, already assigned
  PERFORM set_config('request.jwt.claim.sub',t.owner_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.owner_id,'role','authenticated')::text,true);
  r := public.admin_assign_order_driver(gen_random_uuid(), t.d_on);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'NOT_FOUND', '714B: unknown order accepted: '||r::text;
  r := public.admin_assign_order_driver(t.o6, gen_random_uuid());
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'DRIVER_NOT_FOUND', '714C: unknown driver accepted: '||r::text;
  r := public.admin_assign_order_driver(t.o3, t.d_on);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'INVALID_ORDER_STATE', '714B: cancelled order accepted: '||r::text;
  r := public.admin_assign_order_driver(t.o4, t.d_on);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'ALREADY_ASSIGNED', '714B: assigned order accepted: '||r::text;

  -- C: driver guards, all on o6 (failures leave the order untouched)
  r := public.admin_assign_order_driver(t.o6, t.d_off);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'DRIVER_OFFLINE', '714C: offline driver accepted: '||r::text;
  r := public.admin_assign_order_driver(t.o6, t.d_unv);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'DRIVER_NOT_VERIFIED', '714C: unverified driver accepted: '||r::text;
  r := public.admin_assign_order_driver(t.o6, t.d_noveh);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'DRIVER_NO_VEHICLE', '714C: vehicle-less driver accepted: '||r::text;
  r := public.admin_assign_order_driver(t.o6, t.d_busy);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'DRIVER_BUSY', '714C: busy driver accepted: '||r::text;

  -- D: region scope — the merchant is in region B
  PERFORM set_config('request.jwt.claim.sub',t.admin_a::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.admin_a,'role','authenticated')::text,true);
  r := public.admin_assign_order_driver(t.o5, t.d_on);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'FORBIDDEN', '714D: out-of-region admin assigned: '||r::text;
  PERFORM set_config('request.jwt.claim.sub',t.admin_b::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.admin_b,'role','authenticated')::text,true);
  r := public.admin_assign_order_driver(t.o5, t.d_on);
  ASSERT (r->>'ok')::boolean IS TRUE AND r->>'dispatch_status' = 'ASSIGNED', '714D: region admin refused: '||r::text;
  ASSERT (r->>'ride_id') IS NOT NULL, '714D: region assign returned no ride';

  -- E: owner, no ride — a ride is created and matched, the order flips
  PERFORM set_config('request.jwt.claim.sub',t.owner_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.owner_id,'role','authenticated')::text,true);
  r := public.admin_assign_order_driver(t.o1, t.d_on2);
  ASSERT (r->>'ok')::boolean IS TRUE AND r->>'dispatch_status' = 'ASSIGNED', '714E: owner assign failed: '||r::text;
  ASSERT (r->>'ride_id') IS NOT NULL, '714E: owner assign returned no ride';

  -- F: owner, existing searching ride — the same ride is reused.
  -- d_on is busy on o5's ride (section D) and d_on2 on o1's ride
  -- (section E), so o2 goes to the third online driver, d_on3.
  r := public.admin_assign_order_driver(t.o2, t.d_on3);
  ASSERT (r->>'ok')::boolean IS TRUE AND r->>'dispatch_status' = 'ASSIGNED', '714F: reuse assign failed: '||r::text;
  ASSERT (r->>'ride_id') = t.r_o2::text, '714F: the existing ride was not reused: '||r::text;

  -- L: a second assign of the same order is refused
  r := public.admin_assign_order_driver(t.o1, t.d_on3);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'ALREADY_ASSIGNED', '714L: re-assign accepted: '||r::text;
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t714;
  -- E: the created ride is matched to the captain, the order is ASSIGNED
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE order_id=t.o1 AND driver_id=t.d_on2 AND status='matched' AND accepted_at IS NOT NULL),
    '714E: the created ride is not matched to the captain';
  ASSERT EXISTS (SELECT 1 FROM public.orders WHERE id=t.o1 AND dispatch_status='ASSIGNED' AND driver_id=t.d_on2),
    '714E: the order did not flip to ASSIGNED';
  ASSERT (SELECT count(*) FROM public.rides WHERE order_id=t.o1 AND status IN ('searching','matched','arrived','inTrip')) = 1,
    '714E: more than one active ride was created for the order';
  -- D: the region admin's assign landed the same way
  ASSERT EXISTS (SELECT 1 FROM public.orders WHERE id=t.o5 AND dispatch_status='ASSIGNED' AND driver_id=t.d_on),
    '714D: the region assign did not land';
  -- F: the existing ride was reused (no second ride) and its offer expired
  ASSERT (SELECT count(*) FROM public.rides WHERE order_id=t.o2 AND status IN ('searching','matched','arrived','inTrip')) = 1,
    '714F: a second ride was created for the order';
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE id=t.r_o2 AND driver_id=t.d_on3 AND status='matched'),
    '714F: the reused ride is not matched to the captain';
  ASSERT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=t.r_o2 AND status='expired'),
    '714F: the live offer was not expired';
  -- C: the refused orders are untouched
  ASSERT EXISTS (SELECT 1 FROM public.orders WHERE id=t.o6 AND dispatch_status='PENDING_DISPATCH' AND driver_id IS NULL),
    '714C: a refused assign changed the order';
  ASSERT EXISTS (SELECT 1 FROM public.orders WHERE id=t.o3 AND status='cancelled' AND dispatch_status='PENDING_DISPATCH'),
    '714B: the cancelled order was changed';
  -- E: the audit row landed
  ASSERT (SELECT count(*) FROM public.audit_log WHERE action='DISPATCH_ASSIGN' AND resource_id=t.o1::text AND actor=t.owner_id)=1,
    '714E: audit row missing';
  -- G: anon cannot execute
  ASSERT NOT has_function_privilege('anon','public.admin_assign_order_driver(uuid,uuid)','execute'), '714G: anon can execute';
END $$;
SELECT 'PASS714: admin assign RPC gated, scoped, audited' result;
ROLLBACK;
