-- 806 (v3) pgTAP-style plain SQL test (same shape as 758: BEGIN / DO / ROLLBACK,
-- RAISE EXCEPTION on failure). NEVER RUN: no Postgres where it was written.
-- Fixture inserts use the minimum columns I could verify; if a NOT NULL or
-- check on users/merchants/drivers/rides/orders is missing, fix the FIXTURE,
-- not the assertion. Part B (the report_delivery_refusal patch) is covered only
-- by the migration's own postcheck; this file calls _refusal_accrue directly.
-- Requires 792 (rides.driver_at_dropoff_at) already applied.
BEGIN;
DO $t$
DECLARE
  u_cust uuid := gen_random_uuid(); u_cust2 uuid := gen_random_uuid();
  u_drv uuid := gen_random_uuid(); u_mer uuid := gen_random_uuid();
  v_mer uuid := gen_random_uuid(); v_drv uuid := gen_random_uuid();
  v_prod uuid := gen_random_uuid();
  oa uuid[] := ARRAY[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  ob uuid := gen_random_uuid();
  r jsonb; n integer; k integer; v_status text; v_stock integer;
BEGIN
  -- ---- fixtures (adjust to the baseline) ----
  INSERT INTO public.users (id, role) VALUES (u_cust,'customer'),(u_cust2,'customer'),(u_drv,'driver'),(u_mer,'merchant');
  INSERT INTO public.merchants (id, owner_user_id, name) VALUES (v_mer, u_mer, 't');
  INSERT INTO public.drivers (id, user_id) VALUES (v_drv, u_drv);
  INSERT INTO public.products (id, merchant_id, name, price, stock_quantity) VALUES (v_prod, v_mer, 'p', 50, 10);
  INSERT INTO public.driver_locations (driver_id, latitude, longitude, updated_at) VALUES (v_drv, 30.0000, 31.0000, now());
  FOR k IN 1..4 LOOP
    INSERT INTO public.orders (id, user_id, merchant_id, driver_id, status, total_amount, subtotal, delivery_fee,
                               payment_status, payment_method, stock_decremented, delivery_latitude, delivery_longitude)
    VALUES (oa[k], u_cust, v_mer, v_drv, 'delivering', 60, 50, 10, 'pending', 'cash', true, 30.0000, 31.0000);
    INSERT INTO public.order_items (order_id, product_id, quantity, unit_price) VALUES (oa[k], v_prod, 1, 50);
    INSERT INTO public.rides (order_id, driver_id, merchant_id, status) VALUES (oa[k], v_drv, v_mer, 'inTrip');
  END LOOP;

  -- 1. the incident counter refuses to count an order with no refusal event
  BEGIN PERFORM public._refusal_strike_no(u_cust, oa[1]); RAISE EXCEPTION '806 T1: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'REFUSAL_EVENT_MISSING' THEN RAISE EXCEPTION '806 T1: got %', SQLERRM; END IF; END;

  -- 2. no 792 arrival fact -> no compensation
  BEGIN PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T2: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'ARRIVAL_NOT_RECORDED' THEN RAISE EXCEPTION '806 T2: got %', SQLERRM; END IF; END;
  UPDATE public.rides SET driver_at_dropoff_at = now() WHERE order_id = ANY(oa);

  -- 3. door photo is mandatory on the refusal path
  BEGIN PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T3: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'DOOR_PHOTO_REQUIRED' THEN RAISE EXCEPTION '806 T3: got %', SQLERRM; END IF; END;
  INSERT INTO public.refusal_evidence (order_id, driver_id, photo_path)
  SELECT x, v_drv, 'rides/' || x::text || '/door.jpg' FROM unnest(oa) AS x;

  -- 4. bucket not decided blocks a platform-funded strike
  UPDATE public.platform_settings SET refusal_comp_bucket = NULL WHERE id = 'default';
  BEGIN
    INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[1]);
    PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T4: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'BUCKET_NOT_DECIDED' THEN RAISE EXCEPTION '806 T4: got %', SQLERRM; END IF; END;
  UPDATE public.platform_settings SET refusal_comp_bucket = 'assurance' WHERE id = 'default';

  -- 5. geofence is checked at refusal time
  UPDATE public.driver_locations SET latitude = 31.5000, updated_at = now() WHERE driver_id = v_drv;
  BEGIN PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T5a: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'TOO_FAR' THEN RAISE EXCEPTION '806 T5a: got %', SQLERRM; END IF; END;
  UPDATE public.driver_locations SET latitude = 30.0000, updated_at = now() - interval '1 hour' WHERE driver_id = v_drv;
  BEGIN PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T5b: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'LOCATION_STALE' THEN RAISE EXCEPTION '806 T5b: got %', SQLERRM; END IF; END;
  UPDATE public.driver_locations SET latitude = 30.0000, updated_at = now() WHERE driver_id = v_drv;

  -- 6. every compensation is a platform expense; the customer is never charged
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[1]);
  r := public._refusal_accrue(oa[1], 'customer_refused'); IF r->>'funded_by' <> 'platform' THEN RAISE EXCEPTION '806 T6a: %', r; END IF;
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[2]);
  r := public._refusal_accrue(oa[2], 'customer_refused'); IF r->>'funded_by' <> 'platform' THEN RAISE EXCEPTION '806 T6b: %', r; END IF;
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[3]);
  r := public._refusal_accrue(oa[3], 'customer_refused');
  IF r->>'funded_by' <> 'platform' OR (r->>'strike_no')::int <> 3 THEN RAISE EXCEPTION '806 T6c: %', r; END IF;
  r := public._refusal_accrue(oa[3], 'customer_refused'); IF (r->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T6d: %', r; END IF;
  SELECT count(*) INTO n FROM public.captain_refusal_compensation WHERE order_id = ANY(oa) AND funded_by <> 'platform';
  IF n <> 0 THEN RAISE EXCEPTION '806 T6e: a compensation was charged to the customer'; END IF;
  IF to_regclass('public.customer_charges') IS NOT NULL THEN
    RAISE EXCEPTION '806 T6f: a customer_charges table exists; the customer must never be charged on refusal'; END IF;

  -- 7. absent: needs the wait AND a logged call attempt, and shares the counter
  UPDATE public.rides SET driver_at_dropoff_at = now() WHERE order_id = oa[4];
  BEGIN
    INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[4]);
    PERFORM public._refusal_accrue(oa[4], 'customer_absent'); RAISE EXCEPTION '806 T7a: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'ABSENT_TOO_EARLY' THEN RAISE EXCEPTION '806 T7a: got %', SQLERRM; END IF; END;
  UPDATE public.rides SET driver_at_dropoff_at = now() - interval '6 minutes' WHERE order_id = oa[4];
  BEGIN
    INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[4]);
    PERFORM public._refusal_accrue(oa[4], 'customer_absent'); RAISE EXCEPTION '806 T7b: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'CALL_ATTEMPT_NOT_LOGGED' THEN RAISE EXCEPTION '806 T7b: got %', SQLERRM; END IF; END;
  INSERT INTO public.refusal_wait_log (order_id, driver_id) VALUES (oa[4], v_drv);
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[4]);
  r := public._refusal_accrue(oa[4], 'customer_absent');
  IF (r->>'strike_no')::int <> 4 OR r->>'funded_by' <> 'platform' THEN
    RAISE EXCEPTION '806 T7c: absent did not land on the same counter, platform-funded: %', r; END IF;

  -- 8. return: merchant confirms twice, captain paid exactly once, order closed
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u_mer, 'role','authenticated')::text, true);
  r := public.merchant_confirm_return(oa[1]); IF (r->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T8a: %', r; END IF;
  r := public.merchant_confirm_return(oa[1]); IF (r->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T8b: %', r; END IF;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE driver_id = v_drv AND description LIKE 'refusal_compensation%';
  IF n <> 1 THEN RAISE EXCEPTION '806 T8c: expected 1 earning, got %', n; END IF;
  SELECT status INTO v_status FROM public.orders WHERE id = oa[1];
  IF v_status <> 'cancelled' THEN RAISE EXCEPTION '806 T8d: order is %', v_status; END IF;

  -- 9. redelivery of A3 to customer 2 via order B
  INSERT INTO public.orders (id, user_id, merchant_id, status, total_amount, subtotal, delivery_fee,
                             payment_status, payment_method, stock_decremented)
  VALUES (ob, u_cust2, v_mer, 'pending', 60, 50, 10, 'pending', 'cash', true);
  INSERT INTO public.order_items (order_id, product_id, quantity, unit_price) VALUES (ob, v_prod, 1, 50);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_prod;
  r := public.link_redelivery(oa[3], ob); IF (r->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T9a: %', r; END IF;
  IF (SELECT status FROM public.captain_refusal_compensation WHERE order_id = oa[3]) <> 'voided' THEN RAISE EXCEPTION '806 T9b: comp not voided'; END IF;
  IF (SELECT stock_quantity FROM public.products WHERE id = v_prod) <> v_stock + 1 THEN RAISE EXCEPTION '806 T9d: B stock not given back once'; END IF;
  r := public.link_redelivery(oa[3], ob); IF (r->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T9e: %', r; END IF;
  IF (SELECT count(*) FROM public.driver_earnings WHERE description LIKE 'refusal_compensation%' AND ride_id IN (SELECT id FROM public.rides WHERE order_id = oa[3])) <> 0 THEN
    RAISE EXCEPTION '806 T9f: a redelivered order paid a compensation'; END IF;

  -- 10. a second B for the same A is refused
  BEGIN
    INSERT INTO public.orders (id, user_id, merchant_id, status, total_amount, subtotal, delivery_fee, payment_status, payment_method, redelivery_of)
    VALUES (gen_random_uuid(), u_cust2, v_mer, 'pending', 60, 50, 10, 'pending', 'cash', oa[3]);
    RAISE EXCEPTION '806 T10: second redelivery of the same order was accepted';
  EXCEPTION WHEN unique_violation THEN NULL; END;

  -- 11. auto-close: oa[2] is still 'returning'. Fresh -> sweep leaves it; 13 h old -> closes once.
  r := public.refusal_return_autoclose_sweep();
  IF (SELECT return_status FROM public.orders WHERE id = oa[2]) <> 'returning' THEN RAISE EXCEPTION '806 T11a: closed too early'; END IF;
  UPDATE public.captain_refusal_compensation SET created_at = now() - interval '13 hours' WHERE order_id = oa[2];
  r := public.refusal_return_autoclose_sweep();
  IF (SELECT return_status FROM public.orders WHERE id = oa[2]) <> 'returned' THEN RAISE EXCEPTION '806 T11b: not auto-closed: %', r; END IF;
  r := public.refusal_return_autoclose_sweep();
  IF (r->>'closed')::int <> 0 THEN RAISE EXCEPTION '806 T11c: closed twice: %', r; END IF;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE driver_id = v_drv AND description LIKE 'refusal_compensation order ' || oa[2]::text;
  IF n <> 1 THEN RAISE EXCEPTION '806 T11d: expected 1 earning, got %', n; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = u_mer AND data->>'event' = 'return_autoclosed') THEN
    RAISE EXCEPTION '806 T11e: merchant not told'; END IF;

  -- 12. a returning order cannot complete as delivered
  INSERT INTO public.orders (id, user_id, merchant_id, driver_id, status, total_amount, subtotal, delivery_fee, payment_status, payment_method, return_status)
  VALUES (gen_random_uuid(), u_cust, v_mer, v_drv, 'delivering', 60, 50, 10, 'pending', 'cash', 'returning') RETURNING id INTO ob;
  INSERT INTO public.rides (id, order_id, driver_id, merchant_id, status) VALUES (gen_random_uuid(), ob, v_drv, v_mer, 'inTrip');
  BEGIN
    UPDATE public.rides SET status = 'completed' WHERE order_id = ob;
    RAISE EXCEPTION '806 T12: completed a returning order';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'ORDER_RETURNING' THEN RAISE EXCEPTION '806 T12: got %', SQLERRM; END IF; END;

  -- 13. the delivery fee is retained on the refusal path, and only there
  IF position('_refusal_refund_retaining_fee' in
              (SELECT pg_get_functiondef('public._refusal_close_returned(uuid,boolean)'::regprocedure))) = 0 THEN
    RAISE EXCEPTION '806 T13a: the closure path does not retain the delivery fee'; END IF;
  IF position('true, false, true, ''system''' in
              (SELECT pg_get_functiondef('public._refusal_close_returned(uuid,boolean)'::regprocedure))) = 0 THEN
    RAISE EXCEPTION '806 T13b: the finalizer is not called with p_refund := false'; END IF;
  -- a cash (unpaid) refusal has nothing to refund, and the helper must not
  -- touch the wallet or the payment status in that case
  IF public._refusal_refund_retaining_fee(oa[2]) <> 0 THEN
    RAISE EXCEPTION '806 T13c: an unpaid refusal refunded something'; END IF;
  IF (SELECT payment_status FROM public.orders WHERE id = oa[2]) = 'refunded' THEN
    RAISE EXCEPTION '806 T13d: an unpaid refusal was marked refunded'; END IF;

  -- 13b. fee equals the whole total: credit nothing, still close as refunded
  INSERT INTO public.orders (id, user_id, merchant_id, status, total_amount, subtotal, delivery_fee,
                             payment_status, payment_method)
  VALUES (ob, u_cust, v_mer, 'cancelled', 15, 0, 15, 'paid', 'wallet');
  IF public._refusal_refund_retaining_fee(ob) <> 0 THEN
    RAISE EXCEPTION '806 T13e: a zero-goods order credited something'; END IF;
  IF (SELECT payment_status FROM public.orders WHERE id = ob) <> 'refunded' THEN
    RAISE EXCEPTION '806 T13f: a zero-goods refusal was left unclosed'; END IF;

  -- 14. owner-only settings
  r := public.set_refusal_settings(p_comp_amount := 99, p_reason := 'x');
  IF r->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION '806 T14: non-owner changed settings: %', r; END IF;
  RAISE NOTICE '806 ok: 14 groups passed';
END
$t$;
ROLLBACK;
