-- 614: delivery-lifecycle driver operational gates (audit C1). Synthetic
-- fixtures, transaction-wrapped: every fixture and effect rolls back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  ds uuid := gen_random_uuid(); di uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); drs uuid := gen_random_uuid(); dri uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
  r5 uuid := gen_random_uuid(); r6 uuid := gen_random_uuid();
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[c,du,ds,di]) z;
  INSERT INTO public.users(id,email,full_name,role) SELECT z, z::text||'@example.invalid','614 fixture','customer' FROM unnest(ARRAY[c,du,ds,di]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET account_status='suspended' WHERE id=ds;
  INSERT INTO public.drivers(id,user_id,full_name,is_active,is_verified,verification_status) VALUES
    (dr,du,'614 active',true,true,'verified'),
    (drs,ds,'614 suspended',true,true,'verified'),
    (dri,di,'614 inactive',false,true,'verified');
  INSERT INTO public.rides(id,rider_id,driver_id,service_type,ride_type,status,payment_status,payment_method,fare,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude) VALUES
    (r1,c,drs,'courier','motorcycle','matched','pending','cash',30,0,0,0.001,0.001),
    (r2,c,drs,'courier','motorcycle','arrived','pending','cash',30,0,0,0.001,0.001),
    (r3,c,drs,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001),
    (r4,c,du,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001),
    (r5,c,dri,'courier','motorcycle','matched','pending','cash',30,0,0,0.001,0.001),
    (r6,c,drs,'courier','motorcycle','inTrip','pending','cash',30,0,0,0.001,0.001);

  -- 614A: a suspended captain cannot arrive, start, or finish (code,
  -- no-code and the delegating surface), regardless of ride state.
  PERFORM set_config('request.jwt.claim.sub', ds::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.driver_arrive(r1, drs);
  ASSERT v->>'reason' = 'driver_not_operational', '614A arrive: ' || v::text;
  v := public.start_trip(r2, drs, '000000');
  ASSERT v->>'reason' = 'driver_not_operational', '614A start: ' || v::text;
  v := public.complete_delivery(r3, drs, NULL, NULL, '000000');
  ASSERT v->>'reason' = 'driver_not_operational', '614A complete: ' || v::text;
  v := public.complete_delivery_no_code(r6, drs, r6::text||'/'||ds::text||'/x.jpg', 'Customer absent', NULL);
  ASSERT v->>'reason' = 'driver_not_operational', '614A no_code: ' || v::text;
  v := public.complete_delivery_for_driver(r3, drs, NULL, NULL, '000000');
  ASSERT v->>'reason' = 'driver_not_operational', '614A delegated: ' || v::text;

  -- 614B: a deactivated driver row (is_active false) is blocked too.
  PERFORM set_config('request.jwt.claim.sub', di::text, true);
  v := public.driver_arrive(r5, dri);
  ASSERT v->>'reason' = 'driver_not_operational', '614B: ' || v::text;

  -- 614C: an active captain passes the gate and fails later on the OTP,
  -- proving the gate sits before the handoff check.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  v := public.complete_delivery(r4, dr, NULL, NULL, '000000');
  ASSERT v->>'reason' = 'INVALID_OR_LOCKED_RECIPIENT_CODE', '614C: ' || v::text;

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;
ROLLBACK;
