-- Run after migration 850. Everything is rolled back.
-- Covers: the settings row and its defaults, the first/repeat penalty,
-- the two separate door-refusal events (refusal and unpaid fee), the
-- paid/unpaid read rule, a fee collected later voiding its event, a cancel
-- with a reason waiting for an admin, the admin's two decisions, the caps,
-- the read surface (own score only, anon refused) and the settings edit.
--
-- NOT YET RUN: there is no Postgres server in the agent's box. Treat this file
-- as the specification to run on the first branch that has CI, not as evidence.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  ow  uuid := gen_random_uuid();   -- owner
  c1  uuid := gen_random_uuid();   -- customer under test
  c2  uuid := gen_random_uuid();   -- second customer (isolation)
  mr  uuid := gen_random_uuid();   -- merchant
  o1  uuid; o2  uuid; o3  uuid; o4  uuid;
  r1  uuid; r2  uuid;
  j   jsonb;
  n   integer; s integer; cap numeric;
BEGIN
  -- ── fixtures ───────────────────────────────────────────────────────────
  -- Fixture rule (main, 5 Dec 23:19): a privileged role is set AFTER the insert.
  -- In the real schema auth.users -> handle_new_user() has already created the
  -- public.users row as a customer, so an insert that asks for 'owner' hits
  -- ON CONFLICT DO NOTHING and silently stays a customer - and the test then
  -- looks like a permissions bug. Roles and region go on in a second statement.
  -- Rows go in through auth.users so handle_new_user() creates the public.users
  -- row as a customer; the privileged role is set after. This is also required
  -- by audit_log.actor, which has a foreign key to auth.users(id) (baseline 488),
  -- not to public.users - an actor that exists only in public.users makes the
  -- audit write fail on audit_log_actor_fkey.
  INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    (ow, 'jadara-owner@test.invalid', '{"full_name":"jadara-owner"}'::jsonb),
    (c1, 'jadara-c1@test.invalid',    '{"full_name":"jadara-c1"}'::jsonb),
    (c2, 'jadara-c2@test.invalid',    '{"full_name":"jadara-c2"}'::jsonb);
  UPDATE public.users SET role = 'owner', user_type = 'admin', verification_status = 'approved'
   WHERE id = ow;
  INSERT INTO public.merchants (id, name) VALUES (mr, 'Jadara Test Shop');

  -- rides_status_check allows searching/matched/arrived/inTrip/completed/cancelled
  -- only, so the fixture uses the real state at the door rather than 'delivering'.
  INSERT INTO public.rides (id, rider_id, status, pickup_latitude, pickup_longitude,
                            dropoff_latitude, dropoff_longitude, service_type, merchant_id)
  VALUES (gen_random_uuid(), c1, 'inTrip', 30.0, 31.2, 30.1, 31.3, 'courier', mr)
  RETURNING id INTO r1;

  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'delivering', 'paid', 'wallet', 100, 15, 115)
  RETURNING id INTO o1;                                   -- prepaid: fee collected
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'delivering', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o2;                                   -- cash: fee not collected
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount, cancelled_reason)
  VALUES (gen_random_uuid(), c1, mr, 'cancelled', 'pending', 'cash', 100, 15, 115, NULL)
  RETURNING id INTO o3;                                   -- cancel with NO reason
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount, cancelled_reason)
  VALUES (gen_random_uuid(), c1, mr, 'cancelled', 'pending', 'cash', 100, 15, 115, 'الطلب وصل بارد')
  RETURNING id INTO o4;                                   -- cancel WITH a reason

  -- ── 1. the settings row exists with the owner's numbers ────────────────
  SELECT start_score, first_penalty, repeat_penalty, cap_free_min_score,
         cap_150_min_score, cap_150_egp, cap_80_egp
    INTO s, n, n, n, n, cap, cap
    FROM public.jadara_settings WHERE id = 'default';
  IF s <> 100 THEN RAISE EXCEPTION '850 test: start_score is %, expected 100', s; END IF;
  IF (SELECT first_penalty FROM public.jadara_settings WHERE id='default') <> 20 THEN
    RAISE EXCEPTION '850 test: first_penalty is not 20';
  END IF;
  IF (SELECT repeat_penalty FROM public.jadara_settings WHERE id='default') <> 30 THEN
    RAISE EXCEPTION '850 test: repeat_penalty is not 30';
  END IF;
  IF (SELECT cap_150_egp FROM public.jadara_settings WHERE id='default') <> 150
     OR (SELECT cap_80_egp FROM public.jadara_settings WHERE id='default') <> 80 THEN
    RAISE EXCEPTION '850 test: the caps are not 150/80';
  END IF;
  IF (SELECT buyback_enabled FROM public.jadara_settings WHERE id='default') IS NOT FALSE THEN
    RAISE EXCEPTION '850 test: buyback must ship disabled until its lane lands';
  END IF;

  -- ── 2. a new customer starts at 100 with no cap ────────────────────────
  s := public._jadara_score(c2);
  cap := public.jadara_order_cap(c2);
  IF s <> 100 THEN RAISE EXCEPTION '850 test: a new customer scores %, expected 100', s; END IF;
  IF cap IS NOT NULL THEN RAISE EXCEPTION '850 test: a new customer has a cap of %', cap; END IF;

  -- ── 3. a cancel with NO reason is applied at once: first offence -20 ───
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (c1, o3);
  SELECT points INTO n FROM public.customer_jadara_events
   WHERE order_id = o3 AND event_type = 'cancel_unjustified';
  IF n <> -20 THEN RAISE EXCEPTION '850 test: first cancel scored %, expected -20', n; END IF;
  IF (SELECT status FROM public.customer_jadara_events WHERE order_id = o3) <> 'active' THEN
    RAISE EXCEPTION '850 test: a cancel without a reason must be active immediately';
  END IF;
  s := public._jadara_score(c1);
  IF s <> 80 THEN RAISE EXCEPTION '850 test: score after one cancel is %, expected 80', s; END IF;
  IF public.jadara_order_cap(c1) IS NOT NULL THEN
    RAISE EXCEPTION '850 test: 80 must still be uncapped (71 and above is free)';
  END IF;

  -- ── 4. a cancel WITH a reason waits for an admin and does not score ────
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (c1, o4);
  IF (SELECT status FROM public.customer_jadara_events WHERE order_id = o4) <> 'pending_review' THEN
    RAISE EXCEPTION '850 test: a cancel with a reason must land in pending_review';
  END IF;
  IF public._jadara_score(c1) <> 80 THEN
    RAISE EXCEPTION '850 test: a pending event changed the score';
  END IF;

  -- ── 5. the admin voids it: the score stays 80 ──────────────────────────
  PERFORM pg_temp.as_user(ow);
  j := public.admin_jadara_decide((SELECT id FROM public.customer_jadara_events WHERE order_id = o4),
                                  true, 'السبب حقيقي: الطلب وصل بارد');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: justified decide failed: %', j; END IF;
  IF public._jadara_score(c1) <> 80 THEN RAISE EXCEPTION '850 test: a voided event still scored'; END IF;

  -- ── 6. a second offence inside the window costs 30 ─────────────────────
  INSERT INTO public.orders (id, user_id, merchant_id, status, payment_status, payment_method,
                             subtotal, delivery_fee, total_amount)
  VALUES (gen_random_uuid(), c1, mr, 'cancelled', 'pending', 'cash', 100, 15, 115)
  RETURNING id INTO o3;
  INSERT INTO public.refusal_events (user_id, order_id) VALUES (c1, o3);
  IF (SELECT points FROM public.customer_jadara_events WHERE order_id = o3) <> -30 THEN
    RAISE EXCEPTION '850 test: the second offence is not -30';
  END IF;
  s := public._jadara_score(c1);
  IF s <> 50 THEN RAISE EXCEPTION '850 test: score after 20+30 is %, expected 50', s; END IF;
  cap := public.jadara_order_cap(c1);
  IF cap <> 150 THEN RAISE EXCEPTION '850 test: 50 must cap at 150, got %', cap; END IF;

  -- ── 7. a prepaid door refusal: one event, the fee was collected ────────
  INSERT INTO public.delivery_incidents (ride_id, order_id, reporter_user_id, reporter_role, kind)
  VALUES (r1, o1, gen_random_uuid(), 'driver', 'customer_refused');
  IF (SELECT count(*) FROM public.customer_jadara_events
       WHERE order_id = o1 AND event_type = 'refusal_door') <> 1 THEN
    RAISE EXCEPTION '850 test: the prepaid refusal did not score exactly once';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_jadara_events WHERE order_id = o1 AND event_type = 'fee_unpaid') THEN
    RAISE EXCEPTION '850 test: a prepaid order must not raise a fee_unpaid event';
  END IF;

  -- ── 8. a cash door refusal: TWO events, refusal and unpaid fee ─────────
  INSERT INTO public.delivery_incidents (ride_id, order_id, reporter_user_id, reporter_role, kind)
  VALUES (r1, o2, gen_random_uuid(), 'driver', 'customer_refused');
  IF (SELECT count(*) FROM public.customer_jadara_events
       WHERE order_id = o2 AND event_type IN ('refusal_door','fee_unpaid')) <> 2 THEN
    RAISE EXCEPTION '850 test: a cash refusal must be two events, not one';
  END IF;
  IF (SELECT count(DISTINCT reason) FROM public.customer_jadara_events
       WHERE order_id = o2 AND event_type IN ('refusal_door','fee_unpaid')) <> 2 THEN
    RAISE EXCEPTION '850 test: the two events must carry two reasons';
  END IF;

  -- ── 9. the fee collected later voids its event, not the refusal ────────
  UPDATE public.orders SET payment_status = 'paid' WHERE id = o2;
  IF (SELECT status FROM public.customer_jadara_events WHERE order_id = o2 AND event_type = 'fee_unpaid') <> 'voided' THEN
    RAISE EXCEPTION '850 test: paying the fee later must void the fee_unpaid event';
  END IF;
  IF (SELECT status FROM public.customer_jadara_events WHERE order_id = o2 AND event_type = 'refusal_door') <> 'active' THEN
    RAISE EXCEPTION '850 test: paying the fee must not void the refusal itself';
  END IF;

  -- ── 10. the cap boundaries: 71 free, 70 capped at 150, 40 capped at 80 ─
  INSERT INTO public.customer_jadara_events (customer_id, event_type, points, reason)
  VALUES (c2, 'admin_adjustment', -29, 'test: land exactly on 71');
  IF public._jadara_score(c2) <> 71 THEN
    RAISE EXCEPTION '850 test: fixture landed on % instead of 71', public._jadara_score(c2);
  END IF;
  IF public.jadara_order_cap(c2) IS NOT NULL THEN
    RAISE EXCEPTION '850 test: 71 must be uncapped';
  END IF;
  INSERT INTO public.customer_jadara_events (customer_id, event_type, points, reason)
  VALUES (c2, 'admin_adjustment', -1, 'test: land exactly on 70');
  IF public.jadara_order_cap(c2) <> 150 THEN
    RAISE EXCEPTION '850 test: 70 must cap at 150, got %', public.jadara_order_cap(c2);
  END IF;
  INSERT INTO public.customer_jadara_events (customer_id, event_type, points, reason)
  VALUES (c2, 'admin_adjustment', -30, 'test: land exactly on 40');
  IF public._jadara_score(c2) <> 40 THEN
    RAISE EXCEPTION '850 test: fixture landed on % instead of 40', public._jadara_score(c2);
  END IF;
  IF public.jadara_order_cap(c2) <> 80 THEN
    RAISE EXCEPTION '850 test: 40 must cap at 80, got %', public.jadara_order_cap(c2);
  END IF;

  -- ── 11. a client sees only his own score; anon sees none ───────────────
  PERFORM pg_temp.as_user(c2);
  j := public.my_jadara();
  IF (j->>'score')::integer <> public._jadara_score(c2) THEN
    RAISE EXCEPTION '850 test: my_jadara disagrees with the arithmetic for c2';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_jadara_events
              WHERE customer_id = c2 AND order_id IN (o1, o2, o3, o4)) THEN
    RAISE EXCEPTION '850 test: c2 can see another customer''s events';
  END IF;
  IF has_function_privilege('anon', 'public.my_jadara()', 'EXECUTE') THEN
    RAISE EXCEPTION '850 test: anon can call my_jadara';
  END IF;
  IF has_function_privilege('authenticated', 'public._jadara_score(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '850 test: a client can call the arithmetic directly';
  END IF;

  -- ── 12. every number is editable from the panel, unknown keys refused ──
  PERFORM pg_temp.as_user(ow);
  j := public.admin_update_jadara_settings('{"first_penalty": 25}'::jsonb);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '850 test: settings edit failed: %', j; END IF;
  IF (SELECT first_penalty FROM public.jadara_settings WHERE id='default') <> 25 THEN
    RAISE EXCEPTION '850 test: first_penalty did not change to 25';
  END IF;
  j := public.admin_update_jadara_settings('{"frist_penalty": 25}'::jsonb);
  IF (j->>'code') <> 'UNKNOWN_SETTING' THEN
    RAISE EXCEPTION '850 test: a misspelt setting must be refused by name, got %', j;
  END IF;

  -- ── 13. a non-owner admin without SETTINGS_EDIT cannot edit ────────────
  PERFORM pg_temp.as_user(c1);
  j := public.admin_update_jadara_settings('{"first_penalty": 1}'::jsonb);
  IF (j->>'code') <> 'FORBIDDEN' THEN
    RAISE EXCEPTION '850 test: a customer edited the settings: %', j;
  END IF;

  RAISE NOTICE '850 test: جدارة scores two separate events, caps by score, and never writes the facts it reads';
END $$;

ROLLBACK;
