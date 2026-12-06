-- 849: the captain at the door, the customer refuses the delivery.
-- It must: be callable only by the captain carrying that order, only while the
-- order is delivering, never close an order the customer already scanned as
-- delivered, charge the customer the delivery fee only, pay the captain that
-- fee from the platform as one countable ledger row, and be idempotent.
-- Run after migration 849. Synthetic fixtures; everything rolls back.
BEGIN;
SELECT plan(20);

CREATE TEMP TABLE _t849 (cap_uid uuid, other_uid uuid, cust uuid, m1 uuid, d1 uuid, d2 uuid,
                         r1 uuid, r2 uuid, r3 uuid, r4 uuid,
                         o1 uuid, o2 uuid, o3 uuid, o4 uuid);
GRANT SELECT ON _t849 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE cap uuid := gen_random_uuid(); oth uuid := gen_random_uuid();
        cu uuid := gen_random_uuid(); m1 uuid := gen_random_uuid();
        d1 uuid := gen_random_uuid(); d2 uuid := gen_random_uuid();
        r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid();
        r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
        o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
        o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cap, cap::text||'@example.invalid', 'Refusal Captain', 'driver'),
    (oth, oth::text||'@example.invalid', 'Other Captain', 'driver'),
    (cu,  cu::text||'@example.invalid',  'Refusing Customer', 'customer')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, cap, 'Refusal Shop', 15, 20, 'active', true);
  INSERT INTO public.drivers(id, user_id, full_name) VALUES
    (d1, cap, 'Refusal Captain'), (d2, oth, 'Other Captain');
  -- o1 paid and delivering: the real case. o2 not delivering yet. o3 already
  -- scanned by the customer. o4 cash and unpaid.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                            delivery_fee, total_amount, payment_status)
    VALUES (o1, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o2, cu, m1, d1, 'confirmed',  10, 15, 25, 'paid'),
           (o3, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o4, cu, m1, d1, 'delivering', 10, 15, 25, 'pending');
  INSERT INTO public.rides(id, driver_id, order_id, status,
                           pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (r1, d1, o1, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r2, d1, o2, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r3, d1, o3, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r4, d1, o4, 'inTrip', 30.0, 31.0, 30.1, 31.1);
  -- the captain is at the door: the arrival check is what decides whether
  -- the fee is paid at report time or held for review
  INSERT INTO public.driver_locations(driver_id, latitude, longitude, updated_at)
    VALUES (d1, 30.1, 31.1, now())
  ON CONFLICT (driver_id) DO UPDATE
    SET latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude,
        updated_at = EXCLUDED.updated_at;
  -- The customer scanned the dropoff code on o3: that delivery happened. The
  -- codes are issued by the rides insert trigger when the captain is assigned,
  -- so the scan stamps the row that already exists instead of creating one.
  INSERT INTO public.delivery_handoff_challenges(ride_id, stage, code, verified_at)
    VALUES (r3, 'dropoff', '4242', now())
    ON CONFLICT (ride_id, stage) DO UPDATE
      SET code = EXCLUDED.code, verified_at = EXCLUDED.verified_at;
  INSERT INTO _t849 VALUES (cap, oth, cu, m1, d1, d2, r1, r2, r3, r4, o1, o2, o3, o4);
END
$f$;
$t$, 'fixture: one captain, one customer, four delivering-or-not orders');

-- who may call it
SELECT set_config('request.jwt.claim.sub', (SELECT cust FROM _t849)::text, true);
SELECT set_config('role', 'authenticated', true);
SELECT is((public.captain_report_customer_refused((SELECT o1 FROM _t849)) ->> 'code'),
  'FORBIDDEN', 'the customer cannot report his own refusal');
SELECT set_config('request.jwt.claim.sub', (SELECT other_uid FROM _t849)::text, true);
SELECT is((public.captain_report_customer_refused((SELECT o1 FROM _t849)) ->> 'code'),
  'FORBIDDEN', 'another captain cannot report this order');
SELECT set_config('role', 'postgres', true);

-- the states that must not close
SELECT lives_ok($t$
DO $f$
DECLARE t _t849%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t849;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o2);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'INVALID_STATE' THEN
    RAISE EXCEPTION 'an order that is not delivering was closed: %', v;
  END IF;
  IF (SELECT status FROM public.orders WHERE id = t.o2) <> 'confirmed' THEN
    RAISE EXCEPTION 'the not-delivering order changed state';
  END IF;
END
$f$;
$t$, 'an order that is not delivering answers INVALID_STATE and is left alone');

SELECT lives_ok($t$
DO $f$
DECLARE t _t849%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t849;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o3);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'DELIVERY_PROVEN' THEN
    RAISE EXCEPTION 'an order the customer already scanned was closed as a refusal: %', v;
  END IF;
  IF (SELECT status FROM public.orders WHERE id = t.o3) <> 'delivering' THEN
    RAISE EXCEPTION 'the scanned order changed state';
  END IF;
END
$f$;
$t$, 'a verified dropoff scan answers DELIVERY_PROVEN and closes nothing');

-- the real thing
SELECT lives_ok($t$
DO $f$
DECLARE t _t849%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t849;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o1, 'اتصلت مرتين ومحدش رد');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the captain could not report the refusal: %', v;
  END IF;
END
$f$;
$t$, 'the captain carrying the order reports that the customer refused it');

SELECT is((SELECT status FROM public.orders WHERE id = (SELECT o1 FROM _t849)),
  'cancelled', 'the order is closed');
SELECT is((SELECT cancelled_reason FROM public.orders WHERE id = (SELECT o1 FROM _t849)),
  'اتصلت مرتين ومحدش رد', 'the captain''s note is stored as the reason');
SELECT is((SELECT cancelled_by FROM public.orders WHERE id = (SELECT o1 FROM _t849)),
  'customer', 'the cancellation is recorded against the customer, not the captain');
SELECT is((SELECT i.kind || '/' || i.reporter_role || '/' || (i.reporter_user_id = t.cap_uid)::text
             FROM public.delivery_incidents i, _t849 t
            WHERE i.order_id = t.o1),
  'customer_refused/driver/true', 'the incident row names the captain as the reporter');
-- _wallet_credit writes wallet_id and leaves user_id null, so the row is
-- reached through the customer's wallet, not through a user_id column.
SELECT is((SELECT wt.amount FROM public.wallet_transactions wt, _t849 t
            WHERE wt.wallet_id = (SELECT w.id FROM public.wallets w WHERE w.user_id = t.cust)
              AND wt.reference_type = 'refund' AND wt.reference_id = t.o1),
  10.00, 'the customer is refunded the goods only, not the delivery fee');
SELECT is((SELECT count(*) FROM public.wallet_transactions wt, _t849 t
            WHERE wt.wallet_id = (SELECT w.id FROM public.wallets w WHERE w.user_id = t.cust)
              AND wt.reference_type = 'refund' AND wt.reference_id = t.o1),
  1::bigint, 'the delivery fee is the only thing the customer keeps paying, once');
SELECT is((SELECT e.type || '/' || e.amount::text
             FROM public.driver_earnings e, _t849 t
            WHERE e.order_id = t.o1),
  'cancellation_compensation/15.00', 'the captain is paid the fee as a platform-borne ledger row');
SELECT is((SELECT earnings_balance FROM public.drivers WHERE id = (SELECT d1 FROM _t849)),
  15.00, 'the captain''s balance mirrors the ledger');
SELECT is((SELECT status || '/' || coalesce(cancelled_by, '?')
             FROM public.rides WHERE id = (SELECT r1 FROM _t849)),
  'cancelled/customer', 'the ride is released and the refusal is recorded against the customer, not the captain');

SELECT lives_ok($t$
DO $f$
DECLARE t _t849%ROWTYPE; v jsonb; n_earn bigint; n_ref bigint;
BEGIN
  SELECT * INTO t FROM _t849;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o1, 'تاني');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'ALREADY_REPORTED' THEN
    RAISE EXCEPTION 'a second report was not recognised: %', v;
  END IF;
  SELECT count(*) INTO n_earn FROM public.driver_earnings WHERE order_id = t.o1;
  SELECT count(*) INTO n_ref FROM public.wallet_transactions wt
   WHERE wt.wallet_id = (SELECT w.id FROM public.wallets w WHERE w.user_id = t.cust)
     AND wt.reference_type = 'refund' AND wt.reference_id = t.o1;
  IF n_earn <> 1 OR n_ref <> 1 THEN
    RAISE EXCEPTION 'a second report moved money again: earnings %, refunds %', n_earn, n_ref;
  END IF;
END
$f$;
$t$, 'a second report answers ALREADY_REPORTED and pays nothing twice');

-- cash order, the customer pays nothing at all
SELECT lives_ok($t$
DO $f$
DECLARE t _t849%ROWTYPE; v jsonb; n_ref bigint;
BEGIN
  SELECT * INTO t FROM _t849;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o4);
  PERFORM set_config('role', 'postgres', true);
  IF (v ->> 'fee_collected')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION 'an unpaid order claimed the fee was collected: %', v;
  END IF;
  SELECT count(*) INTO n_ref FROM public.wallet_transactions wt
   WHERE wt.wallet_id = (SELECT w.id FROM public.wallets w WHERE w.user_id = t.cust)
     AND wt.reference_type = 'refund' AND wt.reference_id = t.o4;
  IF n_ref <> 0 THEN
    RAISE EXCEPTION 'an unpaid order was refunded money it never paid';
  END IF;
  IF (SELECT count(*) FROM public.driver_earnings WHERE order_id = t.o4) <> 1 THEN
    RAISE EXCEPTION 'the captain was not paid for the unpaid refusal';
  END IF;
END
$f$;
$t$, 'an unpaid order collects nothing, records the fact, and still pays the captain');

SELECT ok(NOT has_function_privilege('anon', 'public.captain_report_customer_refused(uuid,text,text)', 'EXECUTE'),
  'anon cannot call it');
SELECT ok(has_function_privilege('authenticated', 'public.captain_report_customer_refused(uuid,text,text)', 'EXECUTE'),
  'authenticated can call it (the function decides who may)');
SELECT ok((SELECT prosrc FROM pg_proc
            WHERE oid = 'public.captain_report_customer_refused(uuid,text,text)'::regprocedure)
          !~* 'status\s*=\s*''delivered''',
  'the refusal path can never close an order as delivered');

SELECT * FROM finish();
ROLLBACK;
