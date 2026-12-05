-- Run after 653 + 677. Fixtures rolled back.
-- Verifies (R4-01):
--   A. a courier delivery with NO order behind it now appears in the
--      deliveries view (the old order-linked predicate dropped it);
--   B. no passenger trip can enter the counted set at all: the baseline
--      CHECK rides_delivery_services_only forbids service_type = 'ride'
--      (and NULL) in the rides table, so a 'ride' insert fails - the
--      dashboard's 9 against the trips table's 8 in the finding was timing
--      drift between two live reads, not a second definitional gap;
--   C. order-linked courier deliveries still appear (no regression on the
--      old set), including a completed one;
--   D. the view count and the admin_dashboard_metrics predicate agree on
--      the same fixture set - one source for the delivery count;
--   E. the view definition carries the new predicate and lost both halves
--      of the old one; the 653 identity mask, the ACL and the trigger are
--      intact.
BEGIN;

-- A caller who can read any rides row, as in the 653 test.
CREATE POLICY rides_677_test_permissive_read ON public.rides
  AS PERMISSIVE FOR SELECT TO authenticated USING (true);

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT 'P0001') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  rider   uuid := gen_random_uuid();
  r_courier_no_order uuid := gen_random_uuid();
  r_courier_order    uuid := gen_random_uuid();
  r_completed        uuid := gen_random_uuid();
  r_passenger        uuid := gen_random_uuid();
  o_id    uuid;
  o_id2   uuid;
  v_def   text;
  n_view  int;
  n_rides int;
BEGIN
  INSERT INTO auth.users(id,email)
    VALUES (rider, rider::text||'@x.invalid');
  INSERT INTO public.users(id,email,role)
    VALUES (rider, rider::text||'@x.invalid','customer')
    ON CONFLICT (id) DO NOTHING;

  -- One order per delivery ride: rides_one_active_delivery_per_order is unique.
  INSERT INTO public.orders(user_id,status,subtotal,total_amount,payment_status)
    VALUES (rider,'confirmed',25,25,'pending')
    RETURNING id INTO o_id;
  INSERT INTO public.orders(user_id,status,subtotal,total_amount,payment_status)
    VALUES (rider,'pending',20,20,'pending')
    RETURNING id INTO o_id2;

  INSERT INTO public.rides(id,rider_id,driver_id,ride_type,service_type,status,fare,
                           recipient_name,recipient_phone,order_id,
                           pickup_latitude,pickup_longitude,pickup_address,
                           dropoff_latitude,dropoff_longitude,dropoff_address,dropoff_notes)
  VALUES
    -- A: courier, no order - invisible to the old view, must appear now.
    (r_courier_no_order, rider, NULL, 'motorcycle', 'courier', 'searching', 15, 'RecipA', '01000000677', NULL,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'note A'),
    -- C: order-linked courier, still in the set.
    (r_courier_order, rider, NULL, 'motorcycle', 'courier', 'matched', 25, 'RecipC', '01000000679', o_id,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'note C'),
    -- C: completed order-linked courier.
    (r_completed, rider, NULL, 'motorcycle', 'courier', 'completed', 25, 'RecipD', '01000000680', o_id2,
     30.55555555, 31.66666666, '3 Pick St, Nasr City, Cairo',
     30.12345678, 31.23456789, '12 Some St, Maadi, Cairo', 'note D');

  -- B: a passenger trip cannot be inserted at all (23514 check violation),
  -- so no 'ride' row can ever sit in the counted set.
  PERFORM pg_temp.must_fail(
    format('INSERT INTO public.rides(id,rider_id,ride_type,service_type,status,fare,pickup_latitude,pickup_longitude,pickup_address,dropoff_latitude,dropoff_longitude,dropoff_address) VALUES (%L,%L,''car'',''ride'',''searching'',40,30.5,31.6,''p'',30.1,31.2,''d'')',
           r_passenger, rider),
    'B: passenger ride inserted despite rides_delivery_services_only', '23514');

  PERFORM set_config('request.jwt.claim.sub', rider::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',rider,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  -- A + C: exactly the three courier rides are in the view.
  SELECT count(*) INTO n_view FROM public.deliveries
    WHERE id IN (r_courier_no_order, r_courier_order, r_completed);
  ASSERT n_view = 3, format('677: deliveries view holds %s of the 3 fixture rides (expected 3)', n_view);
  ASSERT EXISTS (SELECT 1 FROM public.deliveries WHERE id = r_courier_no_order),
    '677: courier delivery without an order is still missing from the view';

  -- D: the same fixture set counted straight from rides with the metrics
  -- predicate agrees with the view - one source, one number.
  SELECT count(*) INTO n_rides FROM public.rides
    WHERE id IN (r_courier_no_order, r_courier_order, r_completed)
      AND service_type IS DISTINCT FROM 'ride';
  ASSERT n_rides = n_view,
    format('677: rides predicate counts %s but the view counts %s', n_rides, n_view);

  PERFORM set_config('role','none',true);

  -- E: definition, ACL and trigger.
  v_def := pg_get_viewdef('public.deliveries'::regclass);
  ASSERT position('service_type IS DISTINCT FROM' in v_def) > 0,
    '677: viewdef lost the single-source predicate';
  ASSERT position('order_id IS NOT NULL' in v_def) = 0,
    '677: old order-linked predicate still in the viewdef';
  ASSERT position('ride_type' in v_def) = 0,
    '677: old ride_type predicate still in the viewdef';
  ASSERT position('_admin_write_scope' in v_def) > 0,
    '677: viewdef lost the 653 row-scoped admin branch';
  ASSERT position('_offer_area_only' in v_def) > 0,
    '677: viewdef lost the 577 address mask';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'SELECT'),
    '677: authenticated lost SELECT on deliveries';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'UPDATE'),
    '677: authenticated lost UPDATE on deliveries';
  ASSERT NOT has_table_privilege('anon', 'public.deliveries', 'SELECT'),
    '677: anon can read deliveries';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    '677: deliveries_view_update trigger missing';
END $$;

ROLLBACK;
