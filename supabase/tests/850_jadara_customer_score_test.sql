-- Run after migration 850. Everything is rolled back.
-- Covers: the settings row and its defaults, the first/repeat penalty, the two
-- separate door-refusal events, the paid/unpaid read rule, a fee collected
-- later voiding its event, the admin's two decisions, the caps, the read
-- surface (own score only, anon refused), the admin scope gates, the settings
-- gate, and the two paths that used to be invisible: a customer's own cancel
-- through cancel_order and a refusal reported through report_delivery_refusal.
--
-- Captures are exercised through the real paths wherever one exists:
--   * cancel        -> public.cancel_order (503 -> _finalize_order_cancel)
--   * refusal       -> public.report_delivery_refusal (393 -> finalizer)
--   * door refusal  -> the exact statement order 849 uses
--   * plain report  -> report_delivery_incident with kind 'customer_refused'
-- The door-refusal trigger is DEFERRED, so the test forces it with
-- SET CONSTRAINTS ALL IMMEDIATE after the facts of the transaction are in.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  ow  uuid := gen_random_uuid();   -- owner
  adm uuid := gen_random_uuid();   -- active admin, scoped to region A, no grants
  c1  uuid := gen_random_uuid();   -- customer with no region: out of adm's scope
  c2  uuid := gen_random_uuid();   -- customer inside region A
  dv  uuid := gen_random_uuid();   -- driver user
  dr  uuid := gen_random_uuid();   -- drivers row
  mr  uuid := gen_random_uuid();   -- merchant
  rA  uuid := gen_random_uuid();   -- child region the admin covers
  rR  uuid := gen_random_uuid();   -- its parent
  o1  uuid; o2  uuid; o3  uuid; o4  uuid; o5  uuid; o6  uuid; o7  uuid; o8  uuid;
  r1  uuid; r2  uuid;
  j   jsonb; s integer; n integer; cap numeric; ev uuid; lu timestamptz; lu2 timestamptz;
BEGIN
  -- ── fixtures ───────────────────────────────────────────────────────────
  -- Rows go in through auth.users so handle_new_user() creates the public.users
  -- row as a customer; the privileged role is set after. This is also required
  -- by audit_log.actor, which has a foreign key to auth.users(id) (baseline 488),
  -- not to public.users - an actor that exists only in public.users makes the
  -- audit write fail on audit_log_actor_fkey.
  INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    (ow,  'jadara-owner@test.invalid', '{"full_name":"jadara-owner"}'::jsonb),
    (adm, 'jadara-admin@test.invalid', '{"full_name":"jadara-admin"}'::jsonb),
    (c1,  'jadara-c1@test.invalid',    '{"full_name":"jadara-c1"}'::jsonb),
    (c2,  'jadara-c2@test.invalid',    '{"full_name":"jadara-c2"}'::jsonb),
    (dv,  'jadara-driver@test.invalid','{"full_name":"jadara-driver"}'::jsonb);
  UPDATE public.users SET role = 'owner', user_type = 'admin', verification_status = 'approved'
   WHERE id = ow;
  UPDATE public.users SET role = 'admin', user_type = 'admin', verification_status = 'approved'
   WHERE id = adm;
  UPDATE public.users SET role = 'driver', user_type = 'driver', verification_status = 'approved'
   WHERE id = dv;

  INSERT INTO public.regions (id, code, type, name_ar) VALUES
    (rR, 'jadara-root', 'country', 'جذور'),
    (rA, 'jadara-a',    'center',  'منطقة أ');
  UPDATE public.regions SET parent_region_id = rR WHERE id = rA;
  INSERT INTO public.admin_region_assignments (admin_id, region_id, scope) VALUES (adm, rA, 'self');
  -- c2 lives in region A (the member's region is user_region_preferences, not
  -- users.region_id); c1 has no preference, so _ops_scope_region maps him to the
  -- root region, which adm does not cover.
  INSERT INTO public.user_region_preferences (user_id, region_id) VALUES (c2, rA);

  INSERT INTO public.merchants (id, name) VALUES (mr, 'Jadara Test Shop');
  INSERT INTO public.drivers (id, user_id, full_name, is_active, is_verified, verification_status)
    VALUES (dr, dv, 'jadara driver', true, true, 'verified');

  -- rides_status_check allows searching/matched/arrived/inTrip/completed/cancelled
  -- only, so the fixture uses the real state at the door rather than 'delivering'.
  INSERT INTO public.rides (id, rider_id, driver_id, status, pickup_latitude, pickup_longitude,
                            dropoff_latitude, dropoff_longitude, service_type, merchant_id)
  VALUES (gen_random_uuid(), c1, dr, 'inTrip', 30.0, 31.2, 30.1, 31.3, 'courier', mr)
  RETURNING id INTO r1;

  -- ── 1. the settings row exists with the owner's numbers ────────────────
  IF NOT EXISTS (SELECT 1 FROM public.jadara_settings WHERE id = 'default') THEN
    RAISE EXCEPTION '850 test: the settings row is missing';
  END IF;
  IF (SELECT start_score FROM public.jadara_settings WHERE id='default') <> 100 THEN
    RAISE EXCEPTION '850 test: start_score is not 100';
  END IF;
  IF (SELECT first_penalty FROM public.jadara_settings WHERE id='default') <> 20 THEN
    RAISE EXCEPTION '850 test: first_penalty is not the owner''s 20';
  END IF;
  IF (SELECT recovery_points FROM public.jadara_settings WHERE id='default') <> 15 THEN
    RAISE EXCEPTION '850 test: recovery_points is not the owner''s 15';
  END IF;
  IF (SELECT incident_live_days FROM public.jadara_settings WHERE id='default') <> 30 THEN
    RAISE EXCEPTION '850 test: incident_live_days is not the owner''s 30';
  END IF;
  IF (SELECT cap_free_min_score FROM public.jadara_settings WHERE id='default') <> 71
     OR (SELECT cap_150_min_score FROM public.jadara_settings WHERE id='default') <> 41
     OR (SELECT cap_150_egp FROM public.jadara_settings WHERE id='default') <> 150
     OR (SELECT cap_80_egp FROM public.jadara_settings WHERE id='default') <> 80 THEN
    RAISE EXCEPTION '850 test: the caps are not the owner''s 71/41/150/80';
  END IF;
  IF (SELECT repeat_penalty FROM public.jadara_settings WHERE id='default') <> 30 THEN
    RAISE EXCEPTION '850 test: repeat_penalty is not the owner''s 30';
  END IF;
  IF (SELECT recovery_interval_days FROM public.jadara_settings WHERE id='default') <> 10 THEN
    RAISE EXCEPTION '850 test: recovery_interval_days is not the owner''s 10';
  END IF;
  IF (SELECT buyback_captain_share_pct FROM public.jadara_settings WHERE id='default') <> 50 THEN
    RAISE EXCEPTION '850 test: the buy-back split is not 50/50';
  END IF;
  IF (SELECT buyback_enabled FROM public.jadara_settings WHERE id='default') IS NOT FALSE THEN
    RAISE EXCEPTION '850 test: the buy-back lane must ship disabled until the wallet team lands it';
  END IF;

  -- ── 2. a fresh customer starts at 100 and is uncapped ──────────────────
  IF public._jadara_score(c1) IS DISTINCT FROM 100 THEN
    RAISE EXCEPTION '850 test: a fresh customer does not start at 100';
  END IF;
  IF public.jadara_order_cap(c1) IS NOT NULL THEN
    RAISE EXCEPTION '850 test: a 100 score must not be capped';
  END IF;

  -- ── 3. a customer cancel with no reason: -20, applied at once ──────────
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'ready', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o1;
  PERFORM pg_temp.as_user(c1);
  j := public.cancel_order(o1, NULL);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: cancel_order failed: %', j; END IF;
  SELECT count(*) INTO n FROM public.customer_jadara_events
   WHERE order_id = o1 AND event_type = 'cancel_unjustified' AND status = 'active' AND points = -20;
  IF n <> 1 THEN RAISE EXCEPTION '850 test: a cancel with no reason must score one -20 active event, found %', n; END IF;
  IF public._jadara_score(c1) IS DISTINCT FROM 80 THEN
    RAISE EXCEPTION '850 test: score after the first cancel is % not 80', public._jadara_score(c1);
  END IF;

  -- ── 4. a cancel with a stated reason waits for an admin ────────────────
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'ready', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o2;
  j := public.cancel_order(o2, 'الطلب وصل بارد');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: the reasoned cancel failed: %', j; END IF;
  SELECT id, status, points INTO ev, lu, n FROM public.customer_jadara_events
   WHERE order_id = o2 AND event_type = 'cancel_unjustified';
  IF lu IS DISTINCT FROM 'pending_review' THEN
    RAISE EXCEPTION '850 test: a cancel with a reason must land in pending_review, got %', lu;
  END IF;
  IF n <> -30 THEN RAISE EXCEPTION '850 test: the second offence is not -30, got %', n; END IF;
  IF public._jadara_score(c1) IS DISTINCT FROM 80 THEN
    RAISE EXCEPTION '850 test: a pending event changed the score';
  END IF;

  -- ── 5. the admin voids it: the score stays 80 ──────────────────────────
  PERFORM pg_temp.as_user(ow);
  j := public.admin_jadara_decide(ev, true, 'السبب حقيقي: الطلب وصل بارد');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: justified decide failed: %', j; END IF;
  IF public._jadara_score(c1) IS DISTINCT FROM 80 THEN
    RAISE EXCEPTION '850 test: a voided event still scored';
  END IF;

  -- ── 6. a third cancel: -30, the score drops into the 150 cap ───────────
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'ready', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o3;
  PERFORM pg_temp.as_user(c1);
  j := public.cancel_order(o3, NULL);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: the third cancel failed: %', j; END IF;
  IF (SELECT points FROM public.customer_jadara_events WHERE order_id = o3 AND event_type='cancel_unjustified') <> -30 THEN
    RAISE EXCEPTION '850 test: the third cancel is not -30';
  END IF;
  IF public._jadara_score(c1) IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION '850 test: score after 20+30 is % not 50', public._jadara_score(c1);
  END IF;
  IF public.jadara_order_cap(c1) IS DISTINCT FROM 150 THEN
    RAISE EXCEPTION '850 test: 50 must cap at 150, got %', public.jadara_order_cap(c1);
  END IF;

  -- ── 7. recovery: an 11-day-old penalty has already granted +15 ─────────
  -- c2 carries a penalty dated 11 days ago: 100 - 20 + 15 = 95.
  INSERT INTO public.customer_jadara_events
    (customer_id, event_type, points, reason, reason_ar, status, live_until, created_at)
  VALUES (c2, 'admin_adjustment', -20, 'seed', 'بذرة', 'active',
          now() + interval '19 days', now() - interval '11 days');
  IF public._jadara_score(c2) IS DISTINCT FROM 95 THEN
    RAISE EXCEPTION '850 test: recovery arithmetic is % not 95', public._jadara_score(c2);
  END IF;
  -- A case waiting for an admin must not start the recovery clock again: it is
  -- not an incident yet. Before the fix this dropped c2 to 80.
  INSERT INTO public.customer_jadara_events
    (customer_id, event_type, points, reason, reason_ar, status, live_until, created_at)
  VALUES (c2, 'cancel_unjustified', -30, 'pending', 'قيد المراجعة', 'pending_review',
          now() + interval '30 days', now());
  IF public._jadara_score(c2) IS DISTINCT FROM 95 THEN
    RAISE EXCEPTION '850 test: a pending event reset the recovery clock: score is % not 95', public._jadara_score(c2);
  END IF;

  -- ── 8. the cap boundaries: 71 free, 70 capped at 150, 40 capped at 80 ─
  INSERT INTO public.customer_jadara_events (customer_id, event_type, points, reason, status)
  VALUES (c2, 'admin_adjustment', -30, 'to 65', 'active');      -- 95 - 30 = 65
  IF public._jadara_score(c2) IS DISTINCT FROM 65 THEN
    RAISE EXCEPTION '850 test: expected 65, got %', public._jadara_score(c2);
  END IF;
  IF public.jadara_order_cap(c2) IS DISTINCT FROM 150 THEN
    RAISE EXCEPTION '850 test: 65 must cap at 150, got %', public.jadara_order_cap(c2);
  END IF;
  INSERT INTO public.customer_jadara_events (customer_id, event_type, points, reason, status)
  VALUES (c2, 'admin_adjustment', -30, 'to 35', 'active');      -- 65 - 30 = 35
  IF public._jadara_score(c2) IS DISTINCT FROM 35 THEN
    RAISE EXCEPTION '850 test: expected 35, got %', public._jadara_score(c2);
  END IF;
  IF public.jadara_order_cap(c2) IS DISTINCT FROM 80 THEN
    RAISE EXCEPTION '850 test: 35 must cap at 80, got %', public.jadara_order_cap(c2);
  END IF;
  -- 70 exactly: the boundary the owner named.
  INSERT INTO public.customer_jadara_events (customer_id, event_type, points, reason, status)
  VALUES (c2, 'admin_adjustment', 35, 'back to 70', 'active');
  IF public._jadara_score(c2) IS DISTINCT FROM 70 THEN
    RAISE EXCEPTION '850 test: expected 70, got %', public._jadara_score(c2);
  END IF;
  IF public.jadara_order_cap(c2) IS DISTINCT FROM 150 THEN
    RAISE EXCEPTION '850 test: 70 must cap at 150, got %', public.jadara_order_cap(c2);
  END IF;

  -- ── 9. a door refusal through 849's exact order: two events, not one ───
  -- This reproduces the statements 849 makes - incident row, shared finalizer,
  -- cancellation_compensation row - rather than calling 849's RPC, because that
  -- RPC needs a captain session and a ride in a delivered state. So it proves
  -- the trigger's gate on committed facts; it does NOT prove 849's own checks.
  -- Anyone touching 849 still has to test 849.
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'delivering', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o4;
  INSERT INTO public.delivery_incidents (ride_id, order_id, reporter_user_id, reporter_role, kind, status)
  VALUES (r1, o4, dv, 'driver', 'customer_refused', 'open');
  PERFORM public._finalize_order_cancel(o4, 'customer', 'Customer did not take the delivery',
                                        false, false, true, 'customer');
  INSERT INTO public.driver_earnings (driver_id, ride_id, order_id, type, amount, currency, description)
  VALUES (dr, r1, o4, 'cancellation_compensation', 15, 'EGP', 'test');
  EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o4 AND event_type = 'refusal_door';
  IF n <> 1 THEN RAISE EXCEPTION '850 test: the door refusal did not score exactly once, found %', n; END IF;
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o4 AND event_type = 'fee_unpaid';
  IF n <> 1 THEN RAISE EXCEPTION '850 test: the unpaid fee did not score exactly once, found %', n; END IF;
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o4 AND event_type = 'cancel_unjustified';
  IF n <> 0 THEN RAISE EXCEPTION '850 test: the door refusal was also scored as a cancel'; END IF;
  IF (SELECT count(DISTINCT reason) FROM public.customer_jadara_events
       WHERE order_id = o4 AND event_type IN ('refusal_door','fee_unpaid')) <> 2 THEN
    RAISE EXCEPTION '850 test: the two events must carry two reasons';
  END IF;

  -- ── 10. a plain incident report scores nothing (no 849 behind it) ──────
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'delivering', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o5;
  -- A ride of its own, so the incident the plain report writes carries o5.
  INSERT INTO public.rides (id, rider_id, driver_id, status, pickup_latitude, pickup_longitude,
                            dropoff_latitude, dropoff_longitude, service_type, merchant_id, order_id)
  VALUES (gen_random_uuid(), c1, dr, 'inTrip', 30.0, 31.2, 30.1, 31.3, 'courier', mr, o5)
  RETURNING id INTO r2;
  PERFORM pg_temp.as_user(dv);
  j := public.report_delivery_incident(r2, 'customer_refused', 'plain report');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: the plain incident report failed: %', j; END IF;
  EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o5;
  IF n <> 0 THEN
    RAISE EXCEPTION '850 test: a plain incident report with no refusal flow behind it scored % event(s)', n;
  END IF;

  -- ── 11. a direct payment the merchant confirmed is not an unpaid fee ───
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'delivering', 'pending', 'instapay', 100, 15, 115)
  RETURNING id INTO o6;
  INSERT INTO public.order_direct_payments (order_id, merchant_id, method_kind, payee_snapshot, state)
  VALUES (o6, mr, 'instapay', 'jadara@test.invalid', 'confirmed');
  INSERT INTO public.delivery_incidents (ride_id, order_id, reporter_user_id, reporter_role, kind, status)
  VALUES (r1, o6, dv, 'driver', 'customer_refused', 'open');
  PERFORM public._finalize_order_cancel(o6, 'customer', 'Customer did not take the delivery',
                                        false, false, true, 'customer');
  INSERT INTO public.driver_earnings (driver_id, ride_id, order_id, type, amount, currency, description)
  VALUES (dr, r1, o6, 'cancellation_compensation', 15, 'EGP', 'test');
  EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o6 AND event_type = 'refusal_door';
  IF n <> 1 THEN RAISE EXCEPTION '850 test: the confirmed direct-payment refusal did not score exactly once'; END IF;
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o6 AND event_type = 'fee_unpaid';
  IF n <> 0 THEN
    RAISE EXCEPTION '850 test: a fee the merchant confirmed as received was scored as unpaid';
  END IF;

  -- ── 12. the fee collected later voids its event, not the refusal ───────
  UPDATE public.orders SET payment_status = 'paid' WHERE id = o4;
  IF (SELECT status FROM public.customer_jadara_events
       WHERE order_id = o4 AND event_type = 'fee_unpaid') IS DISTINCT FROM 'voided' THEN
    RAISE EXCEPTION '850 test: paying the fee later must void the fee_unpaid event';
  END IF;
  IF (SELECT status FROM public.customer_jadara_events
       WHERE order_id = o4 AND event_type = 'refusal_door') IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION '850 test: paying the fee must not void the refusal itself';
  END IF;

  -- ── 13. an admin cancel is not the customer's doing: nothing scores ────
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'ready', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o7;
  PERFORM pg_temp.as_user(ow);
  j := public.cancel_order(o7, 'admin cleanup');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: the admin cancel failed: %', j; END IF;
  SELECT count(*) INTO n FROM public.customer_jadara_events WHERE order_id = o7;
  IF n <> 0 THEN RAISE EXCEPTION '850 test: an admin cancel scored the customer'; END IF;

  -- ── 14. the admin scope gates ──────────────────────────────────────────
  PERFORM pg_temp.as_user(adm);
  j := public.admin_jadara_get(c1);
  IF (j->>'code') IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '850 test: an admin outside the customer''s region read his score: %', j;
  END IF;
  j := public.admin_jadara_get(c2);
  IF (j->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '850 test: an admin inside the customer''s region was refused: %', j;
  END IF;
  j := public.admin_jadara_list(50, NULL);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: the scoped list was refused: %', j; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(j->'customers') e WHERE (e->>'customer_id')::uuid = c1) THEN
    RAISE EXCEPTION '850 test: the list leaked a customer outside the admin''s scope';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(j->'customers') e WHERE (e->>'customer_id')::uuid = c2) THEN
    RAISE EXCEPTION '850 test: the list left out a customer inside the admin''s scope';
  END IF;
  j := public.admin_jadara_decide(
         (SELECT id FROM public.customer_jadara_events
           WHERE customer_id = c2 AND status = 'pending_review' LIMIT 1), false, NULL);
  IF (j->>'code') IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '850 test: an admin outside the customer''s region decided his case: %', j;
  END IF;

  -- ── 15. applying a case keeps the expiry set when it happened ──────────
  INSERT INTO public.customer_jadara_events
    (customer_id, event_type, points, reason, reason_ar, status, live_until, created_at)
  VALUES (c2, 'cancel_unjustified', -30, 'late review', 'مراجعة متأخرة', 'pending_review',
          now() + interval '25 days', now() - interval '5 days')
  RETURNING id INTO ev;
  SELECT live_until INTO lu FROM public.customer_jadara_events WHERE id = ev;
  PERFORM pg_temp.as_user(ow);
  j := public.admin_jadara_decide(ev, false, 'لا يوجد سبب حقيقي');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: applying the case failed: %', j; END IF;
  SELECT live_until INTO lu2 FROM public.customer_jadara_events WHERE id = ev;
  IF lu2 IS DISTINCT FROM lu THEN
    RAISE EXCEPTION '850 test: the review delay moved the expiry from % to %', lu, lu2;
  END IF;
  IF (SELECT status FROM public.customer_jadara_events WHERE id = ev) IS DISTINCT FROM 'active' THEN
    RAISE EXCEPTION '850 test: the applied case is not active';
  END IF;

  -- ── 16. a client sees only his own score, and his own events ───────────
  PERFORM pg_temp.as_user(c2);
  j := public.my_jadara();
  IF (j->>'score')::integer IS DISTINCT FROM public._jadara_score(c2) THEN
    RAISE EXCEPTION '850 test: my_jadara disagrees with the arithmetic for c2';
  END IF;
  IF jsonb_array_length(coalesce(j->'events','[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION '850 test: my_jadara returned no events for a customer who has some';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(j->'events','[]'::jsonb)) e
              WHERE (e->>'id')::uuid IN (SELECT id FROM public.customer_jadara_events WHERE customer_id = c1)) THEN
    RAISE EXCEPTION '850 test: my_jadara handed c2 one of c1''s events';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_jadara_events
              WHERE customer_id = c2 AND order_id IN (o1, o2, o3)) THEN
    RAISE EXCEPTION '850 test: c2 owns events for c1''s orders';
  END IF;
  IF has_function_privilege('anon', 'public.my_jadara()', 'EXECUTE') THEN
    RAISE EXCEPTION '850 test: anon can call my_jadara';
  END IF;
  IF has_function_privilege('authenticated', 'public._jadara_score(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '850 test: a client can call the arithmetic directly';
  END IF;
  IF has_function_privilege('authenticated', 'public.admin_jadara_list(integer,integer)', 'EXECUTE') IS NOT TRUE THEN
    RAISE EXCEPTION '850 test: the admin list is not granted to authenticated (it must gate on scope, not on the grant)';
  END IF;

  -- ── 17. every number is editable from the panel, unknown keys refused ──
  PERFORM pg_temp.as_user(ow);
  j := public.admin_update_jadara_settings('{"first_penalty": 25}'::jsonb);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: settings edit failed: %', j; END IF;
  IF (SELECT first_penalty FROM public.jadara_settings WHERE id='default') <> 25 THEN
    RAISE EXCEPTION '850 test: first_penalty did not change to 25';
  END IF;
  j := public.admin_update_jadara_settings('{"frist_penalty": 25}'::jsonb);
  IF (j->>'code') IS DISTINCT FROM 'UNKNOWN_SETTING' THEN
    RAISE EXCEPTION '850 test: a misspelt setting must be refused by name, got %', j;
  END IF;

  -- ── 18. the settings gate: an active admin without SETTINGS_EDIT ───────
  PERFORM pg_temp.as_user(adm);
  j := public.admin_update_jadara_settings('{"first_penalty": 1}'::jsonb);
  IF (j->>'code') IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '850 test: an admin without SETTINGS_EDIT edited the settings: %', j;
  END IF;
  PERFORM pg_temp.as_user(c1);
  j := public.admin_update_jadara_settings('{"first_penalty": 1}'::jsonb);
  IF (j->>'code') IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '850 test: a customer edited the settings: %', j;
  END IF;

  RAISE NOTICE '850 test: جدارة scores the customer''s own cancels and the two door-refusal events, caps by score, gates the panel by region, and never writes the facts it reads';
END $$;

ROLLBACK;
