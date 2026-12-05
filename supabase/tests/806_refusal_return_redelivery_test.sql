-- 806 pgTAP-style plain SQL test (same shape as 758: BEGIN / DO / ROLLBACK,
-- RAISE EXCEPTION on failure). NEVER RUN: no Postgres where it was written.
-- Fixture inserts use the minimum columns I could verify; if a NOT NULL or
-- check on users/merchants/drivers/rides/orders is missing, fix the FIXTURE,
-- not the assertion. Part B (report_delivery_refusal patch) is covered only
-- by the migration's own postcheck; this file calls _refusal_accrue directly.
BEGIN;
DO $t$
DECLARE
  u_cust uuid := gen_random_uuid(); u_cust2 uuid := gen_random_uuid();
  u_drv uuid := gen_random_uuid(); u_mer uuid := gen_random_uuid();
  v_mer uuid := gen_random_uuid(); v_drv uuid := gen_random_uuid();
  v_prod uuid := gen_random_uuid();
  oa uuid[] := ARRAY[gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  ob uuid := gen_random_uuid();
  r jsonb; n integer; k integer; v_status text; v_stock integer;
BEGIN
  -- ---- fixtures (adjust to the baseline) ----
  INSERT INTO public.users (id, role) VALUES (u_cust,'customer'),(u_cust2,'customer'),(u_drv,'driver'),(u_mer,'merchant');
  INSERT INTO public.merchants (id, owner_user_id, name) VALUES (v_mer, u_mer, 't');
  INSERT INTO public.drivers (id, user_id) VALUES (v_drv, u_drv);
  INSERT INTO public.products (id, merchant_id, name, price, stock_quantity) VALUES (v_prod, v_mer, 'p', 50, 10);
  INSERT INTO public.driver_locations (driver_id, latitude, longitude, updated_at) VALUES (v_drv, 30.0000, 31.0000, now());
  FOR k IN 1..3 LOOP
    INSERT INTO public.orders (id, user_id, merchant_id, driver_id, status, total_amount, subtotal, delivery_fee,
                               payment_status, payment_method, stock_decremented, delivery_latitude, delivery_longitude)
    VALUES (oa[k], u_cust, v_mer, v_drv, 'delivering', 60, 50, 10, 'pending', 'cash', true, 30.0000, 31.0000);
    INSERT INTO public.order_items (order_id, product_id, quantity, unit_price) VALUES (oa[k], v_prod, 1, 50);
    INSERT INTO public.rides (order_id, driver_id, merchant_id, status) VALUES (oa[k], v_drv, v_mer, 'inTrip');
    INSERT INTO public.refusal_events (user_id, order_id) VALUES (u_cust, oa[k]);
  END LOOP;

  -- 1. window not decided -> loud
  UPDATE public.platform_settings SET refusal_window = NULL, refusal_comp_bucket = NULL WHERE id = 'default';
  BEGIN PERFORM public._refusal_strike_no(u_cust, oa[1]); RAISE EXCEPTION '806 T1: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'WINDOW_NOT_DECIDED' THEN RAISE EXCEPTION '806 T1: got %', SQLERRM; END IF; END;
  UPDATE public.platform_settings SET refusal_window = 'lifetime' WHERE id = 'default';

  -- 2. no recorded arrival -> no compensation
  BEGIN PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T2: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'ARRIVAL_NOT_RECORDED' THEN RAISE EXCEPTION '806 T2: got %', SQLERRM; END IF; END;
  UPDATE public.rides SET arrived_customer_at = now() WHERE order_id = ANY(oa);

  -- 3. bucket not decided blocks a platform-funded strike
  BEGIN PERFORM public._refusal_accrue(oa[1], 'x'); RAISE EXCEPTION '806 T3: no error';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'BUCKET_NOT_DECIDED' THEN RAISE EXCEPTION '806 T3: got %', SQLERRM; END IF; END;
  UPDATE public.platform_settings SET refusal_comp_bucket = 'operating' WHERE id = 'default';

  -- 4. strikes 1,2 platform-funded; 3 customer-funded with ONE charge; replay changes nothing
  r := public._refusal_accrue(oa[1], 'x'); IF r->>'funded_by' <> 'platform' THEN RAISE EXCEPTION '806 T4a: %', r; END IF;
  r := public._refusal_accrue(oa[2], 'x'); IF r->>'funded_by' <> 'platform' THEN RAISE EXCEPTION '806 T4b: %', r; END IF;
  r := public._refusal_accrue(oa[3], 'x'); IF r->>'funded_by' <> 'customer' OR (r->>'strike_no')::int <> 3 THEN RAISE EXCEPTION '806 T4c: %', r; END IF;
  r := public._refusal_accrue(oa[3], 'x'); IF (r->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T4d: %', r; END IF;
  SELECT count(*) INTO n FROM public.customer_charges WHERE user_id = u_cust;
  IF n <> 1 THEN RAISE EXCEPTION '806 T4e: expected 1 charge, got %', n; END IF;
  SELECT count(*) INTO n FROM public.captain_refusal_compensation WHERE funded_by='customer' AND funding_bucket IS NOT NULL;
  IF n <> 0 THEN RAISE EXCEPTION '806 T4f: customer-funded row carries a platform bucket'; END IF;

  -- 5. return: merchant confirms twice, captain paid exactly once, order closed
  PERFORM set_config('request.jwt.claims', json_build_object('sub', u_mer, 'role','authenticated')::text, true);
  r := public.merchant_confirm_return(oa[1]); IF (r->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T5a: %', r; END IF;
  r := public.merchant_confirm_return(oa[1]); IF (r->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T5b: %', r; END IF;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE driver_id = v_drv AND description LIKE 'refusal_compensation%';
  IF n <> 1 THEN RAISE EXCEPTION '806 T5c: expected 1 earning, got %', n; END IF;
  SELECT status INTO v_status FROM public.orders WHERE id = oa[1];
  IF v_status <> 'cancelled' THEN RAISE EXCEPTION '806 T5d: order is %', v_status; END IF;

  -- 6. redelivery of A3 (strike 3, customer-funded) to customer 2 via order B
  INSERT INTO public.orders (id, user_id, merchant_id, status, total_amount, subtotal, delivery_fee,
                             payment_status, payment_method, stock_decremented)
  VALUES (ob, u_cust2, v_mer, 'pending', 60, 50, 10, 'pending', 'cash', true);
  INSERT INTO public.order_items (order_id, product_id, quantity, unit_price) VALUES (ob, v_prod, 1, 50);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = v_prod;
  r := public.link_redelivery(oa[3], ob); IF (r->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T6a: %', r; END IF;
  IF (SELECT status FROM public.captain_refusal_compensation WHERE order_id = oa[3]) <> 'voided' THEN RAISE EXCEPTION '806 T6b: comp not voided'; END IF;
  IF (SELECT status FROM public.customer_charges WHERE order_id = oa[3]) <> 'voided' THEN RAISE EXCEPTION '806 T6c: charge not voided'; END IF;
  IF (SELECT stock_quantity FROM public.products WHERE id = v_prod) <> v_stock + 1 THEN RAISE EXCEPTION '806 T6d: B stock not given back once'; END IF;
  r := public.link_redelivery(oa[3], ob); IF (r->>'already')::boolean IS NOT TRUE THEN RAISE EXCEPTION '806 T6e: %', r; END IF;
  IF (SELECT count(*) FROM public.driver_earnings WHERE description LIKE 'refusal_compensation%' AND ride_id IN (SELECT id FROM public.rides WHERE order_id = oa[3])) <> 0 THEN
    RAISE EXCEPTION '806 T6f: a redelivered order paid a compensation'; END IF;

  -- 7. a second B for the same A is refused
  BEGIN
    INSERT INTO public.orders (id, user_id, merchant_id, status, total_amount, subtotal, delivery_fee, payment_status, payment_method, redelivery_of)
    VALUES (gen_random_uuid(), u_cust2, v_mer, 'pending', 60, 50, 10, 'pending', 'cash', oa[3]);
    RAISE EXCEPTION '806 T7: second redelivery of the same order was accepted';
  EXCEPTION WHEN unique_violation THEN NULL; END;

  -- 8. owner-only settings
  r := public.set_refusal_settings(p_comp_amount := 99, p_reason := 'x');
  IF r->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN RAISE EXCEPTION '806 T8: non-owner changed settings: %', r; END IF;
  RAISE NOTICE '806 ok: 8 groups passed';
END
$t$;
ROLLBACK;
