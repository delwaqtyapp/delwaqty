-- 1175: one gate on the captain's accept path.
-- Run after 1175 (which requires 749). Fixtures roll back.
-- Verifies:
--   A. structure: all four accept paths ask _driver_accept_state, and the 749 lock
--      triggers are still there, so the gate was added without removing its backstop;
--   B. the predicate answers with a reason: a clean captain is ok with the next
--      remittance due, an offline captain is DRIVER_INELIGIBLE, a captain past the
--      two-hour window is REMITTANCE_OVERDUE carrying the obligation, the shop, the
--      amount and how long he is late, and an unknown id is NOT_A_DRIVER;
--   C. all four paths refuse that captain with that reason and change no state:
--      accept_order leaves the order PENDING_DISPATCH with no driver, and the batch,
--      ride and reservation paths refuse before they touch anything;
--   D. the ordinary case still passes: a clean captain accepts the order and the
--      ride, and a remittance that is not yet due does not block him.
BEGIN;
-- The 33 ASSERTs below are live only when plpgsql.check_asserts is on. Set it here rather
-- than inheriting it from PGOPTIONS, so the file is not one of the 177 that depend on the
-- step exporting it.
SET LOCAL plpgsql.check_asserts = on;
DO $$
DECLARE
  cu uuid := gen_random_uuid();
  mu uuid := gen_random_uuid();
  du1 uuid := gen_random_uuid();
  du2 uuid := gen_random_uuid();
  du3 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  d1 uuid := gen_random_uuid();
  d2 uuid := gen_random_uuid();
  d3 uuid := gen_random_uuid();
  v1 uuid := gen_random_uuid();
  v3 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  o3b uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid();
  b3 uuid := gen_random_uuid();
  ob3 uuid := gen_random_uuid();
  ob1 uuid := gen_random_uuid();
  v jsonb;
  st text;
  n int;
  disp text;
  drv uuid;
BEGIN
  -- ── A. structure ─────────────────────────────────────────────────────────
  ASSERT position('_driver_accept_state' in pg_get_functiondef('public.accept_order(uuid,uuid)'::regprocedure)) > 0,
    '1175 A: accept_order does not ask the gate';
  ASSERT position('_driver_accept_state' in pg_get_functiondef('public.accept_ride_request(uuid,uuid)'::regprocedure)) > 0,
    '1175 A: accept_ride_request does not ask the gate';
  ASSERT position('_driver_accept_state' in pg_get_functiondef('public.driver_accept_batch(uuid)'::regprocedure)) > 0,
    '1175 A: driver_accept_batch does not ask the gate';
  ASSERT position('_driver_accept_state' in pg_get_functiondef('public.driver_reserve_for_order(uuid)'::regprocedure)) > 0,
    '1175 A: driver_reserve_for_order does not ask the gate';
  SELECT count(*) INTO n FROM pg_trigger WHERE tgname IN ('aa_driver_lock_rides','aa_driver_lock_orders');
  ASSERT n = 2, '1175 A: the 749 lock triggers must both still exist, found '||n;

  -- ── fixtures ─────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id,email)
    SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[cu,mu,du1,du2,du3]) x;
  -- The public.users rows come from on_auth_user_created (000_baseline:19451 ->
  -- handle_new_user), which runs on the auth.users insert above. Inserting them here as
  -- well collides with public.users.email UNIQUE (users_email_key, 000_baseline:441).
  -- ON CONFLICT DO NOTHING would hide whether the trigger fired, and that trigger is the
  -- mechanism this fixture stands on, so the duplicate insert is gone instead.
  UPDATE public.users SET role='merchant' WHERE id=mu;
  UPDATE public.users SET role='driver' WHERE id IN (du1,du2,du3);
  INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,latitude,longitude,delivery_fee)
    VALUES (m1,mu,'1175 store','active',true,30.0,31.0,15);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_active,is_verified,accepts_deliveries,
                             current_latitude,current_longitude,location_updated_at)
    VALUES (d1,du1,'1175 captain clean','online',true,true,true,30.0,31.0,now()),
           (d2,du2,'1175 captain offline','offline',true,true,true,30.0,31.0,now()),
           (d3,du3,'1175 captain late','online',true,true,true,30.0,31.0,now());
  INSERT INTO public.vehicles(id,driver_id,category,plate_number,is_active)
    VALUES (v1,d1,'motorcycle','1175-1',true), (v3,d3,'motorcycle','1175-3',true);
  UPDATE public.drivers SET active_vehicle_id=v1 WHERE id=d1;
  UPDATE public.drivers SET active_vehicle_id=v3 WHERE id=d3;

  -- the shop's money captain three has not remitted, one hour past the window
  INSERT INTO public.driver_obligations(id,driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
    VALUES (ob3,d3,NULL,m1,'goods',150,'merchant',now()-interval '1 hour');

  -- orders: two for the late captain (one to accept, one to reserve), one for the clean one
  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount,delivery_latitude,delivery_longitude)
    VALUES (o1,cu,m1,'preparing','pending','cash',100,15,115,30.1,31.1),
           (o3,cu,m1,'preparing','pending','cash',100,15,115,30.1,31.1),
           (o3b,cu,m1,'preparing','pending','cash',100,15,115,30.1,31.1);
  UPDATE public.orders SET driver_id=d3 WHERE id=o3b;
  INSERT INTO public.order_dispatch(order_id,candidate_driver_id,status)
    VALUES (o1,d1,'pending'), (o3,d3,'pending');

  -- rides: one offered to each captain, all searching
  INSERT INTO public.rides(id,rider_id,merchant_id,order_id,service_type,ride_type,status,
                           payment_method,fare,pickup_latitude,pickup_longitude,
                           dropoff_latitude,dropoff_longitude)
    VALUES (r1,cu,m1,NULL,'food_delivery','motorcycle','searching','card',20,30.0,31.0,30.1,31.1),
           (r2,cu,m1,NULL,'food_delivery','motorcycle','searching','card',20,30.0,31.0,30.1,31.1),
           (r3,cu,m1,NULL,'food_delivery','motorcycle','searching','card',20,30.0,31.0,30.1,31.1);
  INSERT INTO public.ride_requests(ride_id,driver_id,status,expires_at)
    VALUES (r1,d1,'offered',now()+interval '20 seconds'),
           (r2,d2,'offered',now()+interval '20 seconds'),
           (r3,d3,'offered',now()+interval '20 seconds');

  INSERT INTO public.delivery_batches(id,merchant_id,driver_id,status)
    VALUES (b3,m1,d3,'assigned');

  -- ── B. the predicate answers with a reason ───────────────────────────────
  -- 749's lock vocabulary is open / grace / warning / locked (_driver_lock_state,
  -- 749 §4f); it has no 'clear' state, so this asserts the one a clean wallet gets.
  ASSERT public._driver_lock_state(d3)->>'state' = 'open',
    '1175 B: the late-captain fixture is wallet-locked ('||COALESCE(public._driver_lock_state(d3)->>'state','null')||'), so B cannot test the remittance code';
  ASSERT public._driver_insurance_withdrawal_suspended(d3) IS FALSE,
    '1175 B: the late-captain fixture is withdrawal-suspended, so B cannot test the remittance code';

  v := public._driver_accept_state(d1);
  ASSERT (v->>'ok')::boolean IS TRUE, '1175 B: a clean captain must pass, got '||v::text;
  ASSERT v->>'lock_state' = 'open', '1175 B: clean captain lock_state must be open, got '||COALESCE(v->>'lock_state','null');
  ASSERT (v->>'next_remittance_due_at') IS NULL, '1175 B: clean captain has nothing outstanding, got '||COALESCE(v->>'next_remittance_due_at','null');

  v := public._driver_accept_state(d2);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'DRIVER_INELIGIBLE' AND v->>'reason' = 'not_online',
    '1175 B: an offline captain must be DRIVER_INELIGIBLE/not_online, got '||v::text;

  v := public._driver_accept_state(d3);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'REMITTANCE_OVERDUE',
    '1175 B: a captain past the two hours must be REMITTANCE_OVERDUE, got '||v::text;
  ASSERT (v->>'obligation_id')::uuid = ob3, '1175 B: the refusal must name the obligation';
  ASSERT (v->>'merchant_id')::uuid = m1, '1175 B: the refusal must name the shop';
  ASSERT (v->>'amount')::numeric = 150, '1175 B: the refusal must carry the amount, got '||COALESCE(v->>'amount','null');
  ASSERT (v->>'hours_overdue')::numeric BETWEEN 0.9 AND 1.1,
    '1175 B: hours_overdue must be about one hour, got '||COALESCE(v->>'hours_overdue','null');

  v := public._driver_accept_state(gen_random_uuid());
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'NOT_A_DRIVER',
    '1175 B: an unknown id must be NOT_A_DRIVER, got '||v::text;

  -- ── C. every path refuses, and nothing is written ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du3::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du3,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v := public.accept_order(o3, d3);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'REMITTANCE_OVERDUE',
    '1175 C: accept_order let a captain past the window accept, got '||v::text;
  ASSERT (v->'detail'->>'obligation_id')::uuid = ob3,
    '1175 C: accept_order must return the obligation in detail, got '||v::text;

  v := public.accept_ride_request(r3, d3);
  ASSERT (v->>'success')::boolean IS FALSE AND v->>'reason' = 'REMITTANCE_OVERDUE',
    '1175 C: accept_ride_request let a captain past the window accept, got '||v::text;

  v := public.driver_accept_batch(b3);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'REMITTANCE_OVERDUE',
    '1175 C: driver_accept_batch let a captain past the window take the batch, got '||v::text;

  v := public.driver_reserve_for_order(o3b);
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'code' = 'REMITTANCE_OVERDUE',
    '1175 C: driver_reserve_for_order reserved for a captain past the window, got '||v::text;
  PERFORM set_config('role','none',true);

  -- the refusal is a refusal, not a partial write
  SELECT dispatch_status, driver_id INTO disp, drv FROM public.orders WHERE id=o3;
  ASSERT disp = 'PENDING_DISPATCH' AND drv IS NULL,
    '1175 C: the refused order moved (dispatch_status='||COALESCE(disp,'null')||', driver='||COALESCE(drv::text,'null')||')';
  SELECT status INTO st FROM public.rides WHERE id=r3;
  ASSERT st = 'searching', '1175 C: the refused ride moved to '||COALESCE(st,'null');
  SELECT status INTO st FROM public.ride_requests WHERE ride_id=r3 AND driver_id=d3;
  ASSERT st = 'offered', '1175 C: the refused ride offer moved to '||COALESCE(st,'null');
  SELECT status INTO st FROM public.delivery_batches WHERE id=b3;
  ASSERT st = 'assigned', '1175 C: the refused batch moved to '||COALESCE(st,'null');
  SELECT count(*) INTO n FROM public.orders WHERE id=o3b AND delivery_code IS NOT NULL;
  ASSERT n = 0, '1175 C: the refused reservation still generated a delivery code';

  -- ── D. the ordinary case still passes ────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du1,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  v := public.accept_order(o1, d1);
  ASSERT (v->>'ok')::boolean IS TRUE, '1175 D: a clean captain could not accept an order, got '||v::text;
  PERFORM set_config('role','none',true);
  SELECT dispatch_status, driver_id INTO disp, drv FROM public.orders WHERE id=o1;
  ASSERT disp = 'ASSIGNED' AND drv = d1,
    '1175 D: the accepted order is not assigned to the captain (dispatch_status='||COALESCE(disp,'null')||')';

  -- a remittance that is not due yet must not block, and it must be reported
  INSERT INTO public.driver_obligations(driver_id,order_id,merchant_id,kind,amount,owed_to,due_at)
    VALUES (d1,NULL,m1,'goods',200,'merchant',now()+interval '1 hour');
  v := public._driver_accept_state(d1);
  ASSERT (v->>'ok')::boolean IS TRUE, '1175 D: a remittance still inside the window blocked the captain, got '||v::text;
  ASSERT (v->>'next_remittance_due_at') IS NOT NULL,
    '1175 D: the gate must report the next remittance due, got '||v::text;
  ASSERT (v->>'hours_left')::numeric BETWEEN 0.9 AND 1.1,
    '1175 D: hours_left must be about one hour, got '||COALESCE(v->>'hours_left','null');

  PERFORM set_config('request.jwt.claim.sub', du1::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du1,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.accept_ride_request(r1, d1);
  ASSERT (v->>'success')::boolean IS TRUE,
    '1175 D: a clean captain with a remittance still inside the window could not accept a ride, got '||v::text;
  PERFORM set_config('role','none',true);

  -- ── E. the gate itself is not callable by another captain ────────────────
  -- D above already proves the four callers keep working under the revoke: every
  -- assertion there runs as the captain through accept_order and
  -- accept_ride_request after the migration removed the grant. This block proves
  -- the other direction, that the gate cannot be called directly: du2 asks about
  -- d3, who is past his window, so a leaked gate would hand him d3's debt and the
  -- shop it is owed to.
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',du2,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    v := public._driver_accept_state(d3);
    RAISE EXCEPTION '1175 E: another captain called the gate directly and got %', v::text;
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  PERFORM set_config('role','none',true);

  RAISE NOTICE '1175: gate answers on all four paths, refuses a late captain, and passes the clean one';
END $$;
ROLLBACK;
