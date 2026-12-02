-- 602: admin_update_delivery_status: permission, legal transitions only,
-- terminal states, audit, anon cannot execute. Synthetic fixtures, rolled back.
BEGIN;
CREATE TEMP TABLE t602 AS SELECT gen_random_uuid() owner_id, gen_random_uuid() admin_id, gen_random_uuid() plain_id, gen_random_uuid() r1, gen_random_uuid() r2, gen_random_uuid() r3, gen_random_uuid() r4, gen_random_uuid() r5, gen_random_uuid() r6, gen_random_uuid() drv, gen_random_uuid() drv2, gen_random_uuid() dusr, gen_random_uuid() dusr2;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz602-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t602 UNION ALL
SELECT admin_id,'zz602-admin@example.invalid','{"user_type":"admin"}'::jsonb FROM t602 UNION ALL
SELECT plain_id,'zz602-plain@example.invalid','{"user_type":"customer"}'::jsonb FROM t602 UNION ALL
SELECT dusr,'zz602-drv1@example.invalid','{"user_type":"driver"}'::jsonb FROM t602 UNION ALL
SELECT dusr2,'zz602-drv2@example.invalid','{"user_type":"driver"}'::jsonb FROM t602;
-- two real drivers so earnings / ride_requests / driver_locations rows can
-- reference them (rides.driver_id stays a real FK).
INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
SELECT drv,dusr,'602 D1','approved',true,true,true,ARRAY['parcel']::text[],15,20 FROM t602 UNION ALL
SELECT drv2,dusr2,'602 D2','approved',true,true,true,ARRAY['parcel']::text[],15,20 FROM t602;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM t602);
UPDATE public.users SET role='admin',user_type='admin',verification_status='approved' WHERE id=(SELECT admin_id FROM t602);
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) SELECT admin_id,owner_id,true FROM t602;
INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) SELECT admin_id,'ORDER_MANAGE',owner_id FROM t602;
INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) SELECT admin_id,'ORDER_CANCEL',owner_id FROM t602;
-- r3 is a 'ride' row to exercise the RPC's NOT_A_DELIVERY branch, but the
-- baseline CHECK rides_delivery_services_only forbids 'ride' rows in
-- public.rides, so the INSERT would fail. Drop it only inside this
-- transaction (the file ends ROLLBACK, restoring it) — same pattern as
-- the 435/560 tests.
ALTER TABLE public.rides DROP CONSTRAINT rides_delivery_services_only;
-- Same transaction-only pattern for the order foreign key, so the fixture
-- can use a bare uuid for rides.order_id.
ALTER TABLE public.rides DROP CONSTRAINT rides_order_id_fkey;
-- Migration 602 widens rides_cancelled_by_check to include 'admin', so
-- the cancel path below runs with the constraint intact and asserts
-- cancelled_by='admin' is recorded (it used to raise in production).
-- Deliveries are `rides` rows with service_type != 'ride'. Minimal columns:
-- pickup/dropoff lat/lng are NOT NULL, status defaults to 'searching'.
INSERT INTO public.rides(id,service_type,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude,driver_id,order_id,payment_status)
SELECT r1,'courier','searching',30.0,31.0,30.1,31.1,NULL::uuid,NULL::uuid,'pending' FROM t602 UNION ALL
SELECT r2,'courier','searching',30.0,31.0,30.1,31.1,NULL,NULL,'pending' FROM t602 UNION ALL
SELECT r3,'ride','searching',30.0,31.0,30.1,31.1,NULL,NULL,'pending' FROM t602 UNION ALL
SELECT r4,'courier','inTrip',30.0,31.0,30.1,31.1,drv,gen_random_uuid(),'pending' FROM t602 UNION ALL
SELECT r5,'courier','inTrip',30.0,31.0,30.1,31.1,drv,NULL,'pending' FROM t602 UNION ALL
SELECT r6,'courier','searching',30.0,31.0,30.1,31.1,NULL,NULL,'paid' FROM t602;
-- open dispatch rows on r2, to prove the cancel cleans them up
INSERT INTO public.ride_requests(ride_id,driver_id,status) SELECT r2,drv,'accepted' FROM t602 UNION ALL SELECT r2,drv2,'offered' FROM t602;
INSERT INTO public.driver_locations(driver_id,latitude,longitude,ride_id) SELECT drv,30.0,31.0,r2 FROM t602 UNION ALL SELECT drv2,30.0,31.0,r5 FROM t602;
GRANT SELECT ON t602 TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; r jsonb; BEGIN
  SELECT * INTO t FROM t602;
  -- a customer is refused
  PERFORM set_config('request.jwt.claim.sub',t.plain_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.plain_id,'role','authenticated')::text,true);
  r := public.admin_update_delivery_status(t.r1, 'matched');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'FORBIDDEN', '602: customer not refused';
  -- a ride (not a delivery) is refused, even for the owner
  PERFORM set_config('request.jwt.claim.sub',t.owner_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.owner_id,'role','authenticated')::text,true);
  r := public.admin_update_delivery_status(t.r3, 'matched');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'NOT_A_DELIVERY', '602: ride accepted as delivery';
  -- invalid status value is refused
  r := public.admin_update_delivery_status(t.r1, 'delivered');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'INVALID_STATUS', '602: delivered accepted as rides.status';
  -- illegal transition searching -> completed is refused
  r := public.admin_update_delivery_status(t.r1, 'completed');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'INVALID_TRANSITION', '602: searching->completed accepted';
  -- a region admin whose ride has no merchant (unresolvable region) is refused
  PERFORM set_config('request.jwt.claim.sub',t.admin_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.admin_id,'role','authenticated')::text,true);
  r := public.admin_update_delivery_status(t.r1, 'matched');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'FORBIDDEN', '602: unscoped admin accepted';
  -- owner: a legal step lands, then the terminal state refuses further moves
  PERFORM set_config('request.jwt.claim.sub',t.owner_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.owner_id,'role','authenticated')::text,true);
  -- matched needs a driver
  r := public.admin_update_delivery_status(t.r1, 'matched', 'zz602 test');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'DRIVER_REQUIRED', '602: matched without driver accepted';
  UPDATE public.rides SET driver_id = t.drv WHERE id = t.r1;
  r := public.admin_update_delivery_status(t.r1, 'matched', 'zz602 test');
  ASSERT (r->>'ok')::boolean IS TRUE AND r->>'status' = 'matched', '602: owner legal step failed';
  -- cancel needs a reason
  r := public.admin_update_delivery_status(t.r2, 'cancelled', '   ');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'MISSING_REASON', '602: cancel without reason accepted';
  -- order-linked rides are refused for completed / cancelled
  -- inTrip hits IN_CUSTODY first, so reach the linked check from 'arrived'
  UPDATE public.rides SET status = 'arrived' WHERE id = t.r4;
  r := public.admin_update_delivery_status(t.r4, 'cancelled', 'zz602 linked');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'LINKED_TO_ORDER', '602: linked cancel accepted';
  UPDATE public.rides SET status = 'inTrip' WHERE id = t.r4;
  r := public.admin_update_delivery_status(t.r4, 'completed', 'zz602 linked');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'LINKED_TO_ORDER', '602: linked complete accepted';
  -- a paid ride cannot be cancelled here (no refund path): refused, unchanged
  r := public.admin_update_delivery_status(t.r6, 'cancelled', 'zz602 paid');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'PAYMENT_SETTLED', '602: paid ride cancel accepted';
  -- an inTrip delivery cannot be cancelled here (goods are with the driver)
  r := public.admin_update_delivery_status(t.r5, 'cancelled', 'zz602 custody');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'IN_CUSTODY', '602: inTrip cancel accepted';
  -- completing needs a reason, then proof or cash
  r := public.admin_update_delivery_status(t.r5, 'completed', NULL);
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'MISSING_REASON', '602: complete without reason accepted';
  r := public.admin_update_delivery_status(t.r5, 'completed', 'zz602 done');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'PROOF_REQUIRED', '602: complete without proof/cash accepted';
  UPDATE public.rides SET cash_collected_at = now() WHERE id = t.r5;
  r := public.admin_update_delivery_status(t.r5, 'completed', 'zz602 done');
  ASSERT (r->>'ok')::boolean IS TRUE AND r->>'status' = 'completed', '602: complete with cash failed';
  r := public.admin_update_delivery_status(t.r2, 'cancelled', 'zz602 cancel');
  ASSERT (r->>'ok')::boolean IS TRUE AND r->>'status' = 'cancelled', '602: owner cancel failed';
  r := public.admin_update_delivery_status(t.r2, 'matched');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'TERMINAL_STATE', '602: cancelled ride moved';
  -- unknown id
  r := public.admin_update_delivery_status(gen_random_uuid(), 'matched');
  ASSERT (r->>'ok')::boolean IS FALSE AND r->>'code' = 'NOT_FOUND', '602: unknown id accepted';
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t602;
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE id=t.r1 AND status='matched'), '602: legal change not applied';
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE id=t.r2 AND status='cancelled' AND cancelled_by='admin'), '602: cancel not applied';
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE id=t.r4 AND status='inTrip'), '602: linked ride was moved';
  -- completing r5 recorded the driver earning exactly once
  ASSERT (SELECT count(*) FROM public.driver_earnings WHERE ride_id=t.r5)=1, '602: delivery earnings not recorded';
  -- cancelling r2 closed its dispatch rows and detached the driver location
  ASSERT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=t.r2 AND driver_id=t.drv AND status='cancelled'), '602: accepted request not cancelled';
  ASSERT EXISTS (SELECT 1 FROM public.ride_requests WHERE ride_id=t.r2 AND driver_id=t.drv2 AND status='expired'), '602: offered request not expired';
  ASSERT (SELECT ride_id FROM public.driver_locations WHERE driver_id=t.drv) IS NULL, '602: driver location still points at the ride';
  ASSERT (SELECT ride_id FROM public.driver_locations WHERE driver_id=t.drv2) IS NULL, '602: driver location still points at the completed ride';
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE id=t.r5 AND status='completed'), '602: r5 not completed';
  ASSERT EXISTS (SELECT 1 FROM public.rides WHERE id=t.r6 AND status='searching' AND cancelled_by IS NULL AND cancelled_at IS NULL), '602: paid ride was changed';
  -- the widened CHECK from migration 602 must be present (the cancel
  -- above would have raised without it)
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='rides_cancelled_by_check' AND conrelid='public.rides'::regclass), '602: rides_cancelled_by_check missing';
  ASSERT (SELECT count(*) FROM public.audit_log WHERE action='DELIVERY_STATUS_UPDATE' AND resource_id=t.r1::text AND actor=t.owner_id AND (before->>'status')='searching' AND (after->>'status')='matched')=1, '602: audit row missing';
  ASSERT NOT has_function_privilege('anon','public.admin_update_delivery_status(uuid,text,text)','execute'), '602: anon can execute';
END $$;
SELECT 'PASS602: delivery status RPC gated, transition-validated, audited' result;
ROLLBACK;
