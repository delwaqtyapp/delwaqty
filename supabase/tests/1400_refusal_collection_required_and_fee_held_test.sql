-- 1400: a refusal whose fee collection nobody recorded is held, not paid blind, and a
-- reason alone no longer reports one.
--
-- Re-cut of #1814's 1351 test. Two things changed under it: the ground is
-- 1386's (the two-argument answer already names the fee paid or held, so
-- this file asserts those flags beside the hold itself, and after release
-- the repeat tap reads paid through 1398's ledger-aware splice), and the
-- admin scope is 675's (an unassigned admin sees nothing), so the fixture
-- seeds a region, an admin assignment and the customer's region the way
-- 1398's suite does, instead of relying on an admin who sees everything.
--
-- What this must prove, in the order the money moves:
--   * the two-argument route the installed app posts still records the refusal, and its
--     incident now carries the hold - owed, unpaid, and named - instead of a silent zero;
--   * that held fee is findable without knowing the incident id, and only by someone
--     who holds the settlement permission;
--   * the boolean routes are untouched: the not-collected branch still pays the full
--     fee immediately as the guarantee, and the collected branch still books the net
--     earning and the commission debt, neither of them creating a hold;
--   * a reason with no collection answer is refused, names the missing argument, and
--     closes nothing - no incident, no state change, no money;
--   * the held fee is releasable through 1398's existing door, and once released it
--     stops appearing as owed;
--   * a held fee on an ordinarily-resolved incident is payable through that door,
--     while a rejected refusal washed to resolved by ordinary closure stays
--     refused by name - marker and all - and the backfill never re-holds it.
-- Run after migrations 1338, 1339, 1398 and 1400. Synthetic fixtures; everything rolls
-- back.
BEGIN;
SELECT plan(50);

CREATE TEMP TABLE _t1400 (cap_uid uuid, oth_uid uuid, cust uuid, admin uuid,
                          m1 uuid, d1 uuid, r1 uuid, r2 uuid, r3 uuid, r4 uuid,
                          o1 uuid, o2 uuid, o3 uuid, o4 uuid, inc1 uuid,
                          admin2 uuid, r5 uuid, r6 uuid, o5 uuid, o6 uuid);
GRANT SELECT ON _t1400 TO anon, authenticated;

-- ── fixture: one captain, four delivering orders, one finance admin ──
SELECT lives_ok($t$
DO $f$
DECLARE
  cap uuid := gen_random_uuid(); oth uuid := gen_random_uuid();
  cu  uuid := gen_random_uuid(); fin uuid := gen_random_uuid();
  fin2 uuid := gen_random_uuid();
  own uuid := gen_random_uuid();
  m1  uuid := gen_random_uuid(); d1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid(); r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid(); r4 uuid := gen_random_uuid();
  r5 uuid := gen_random_uuid(); r6 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid();
  o5 uuid := gen_random_uuid(); o6 uuid := gen_random_uuid();
  v_region uuid; v_region2 uuid;
BEGIN
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[cap, cu, fin, fin2, own]) g
    ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cap, cap::text||'@example.invalid', 'Held Fee Captain', 'driver'),
    (cu,  cu::text||'@example.invalid',  'Refusing Customer', 'customer'),
    (fin, fin::text||'@example.invalid', 'Finance Staff', 'admin'),
    (fin2, fin2::text||'@example.invalid', 'Other Region Staff', 'admin'),
    (own, own::text||'@example.invalid', 'Owner', 'owner')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, cap, 'Held Fee Shop', 15, 20, 'active', true);
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (d1, cap, 'Held Fee Captain');
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                            delivery_fee, total_amount, payment_status)
    VALUES (o1, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o2, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o3, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o4, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o5, cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o6, cu, m1, d1, 'delivering', 10, 15, 25, 'paid');
  INSERT INTO public.rides(id, driver_id, order_id, status,
                           pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (r1, d1, o1, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r2, d1, o2, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r3, d1, o3, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r4, d1, o4, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r5, d1, o5, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r6, d1, o6, 'inTrip', 30.0, 31.0, 30.1, 31.1);
  -- the collected branch needs a commission rate or it refuses with
  -- COMMISSION_RATE_MISSING, so the fixture states the rate it is testing against:
  -- a per-captain account override keyed 'driver:<user id>' at 10 (percent, the
  -- scale _resolve_commission_rate reads), the shape 1338's section 6b seeds
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account', 'driver:' || cap::text, 10, 'EGP', CURRENT_DATE - 30, true);
  -- the settlement permission the release door and the held-fee read both require
  INSERT INTO public.financial_permissions(user_id, permission, granted_by)
    VALUES (fin, 'reverse_captain_compensation', own),
           (fin2, 'reverse_captain_compensation', own);
  -- 675's scope: an admin sees a customer only inside an assigned region, so
  -- the fixture states the region it is testing against
  v_region := gen_random_uuid();
  INSERT INTO public.regions(id, code, name_ar, type) VALUES (v_region, 'fx1400-' || v_region::text, 'منطقة اختبار', 'city');
  UPDATE public.users SET region_id = v_region WHERE id = cu;
  -- admin_management_no_self forbids an admin supervising himself, so the
  -- supervisor (and the grant/assignment author) is the owner, as in 1398's suite
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (fin, own, true), (fin2, own, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES (fin, v_region, 'descendants', own);
  -- the second finance admin holds the same permission in a different
  -- region: the release door's region scope is what refuses him
  v_region2 := gen_random_uuid();
  INSERT INTO public.regions(id, code, name_ar, type) VALUES (v_region2, 'fx1400b-' || v_region2::text, 'منطقة تانية', 'city');
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES (fin2, v_region2, 'descendants', own);
  INSERT INTO public.user_region_preferences(user_id, region_id, source) VALUES (cu, v_region, 'verified');
  INSERT INTO _t1400 VALUES (cap, oth, cu, fin, m1, d1, r1, r2, r3, r4, o1, o2, o3, o4, NULL, fin2, r5, r6, o5, o6);
END
$f$;
$t$, 'fixture: one captain, six delivering orders, two finance admins in two regions');

-- ── the installed app's route: recorded, held, not paid ──
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o1, 'customer would not take it');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the two-argument refusal did not record: %', v;
  END IF;
  IF v ->> 'captain_fee_held' IS DISTINCT FROM 'true'
     OR v ->> 'captain_fee_paid' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'the answer does not name the fee held and unpaid: %', v;
  END IF;
  UPDATE _t1400 SET inc1 = (v ->> 'incident_id')::uuid;
END
$f$;
$t$, 'the two-argument route records the refusal and its answer names the fee held');

SELECT is((SELECT refusal_fee_collection FROM public.delivery_incidents WHERE id = (SELECT inc1 FROM _t1400)),
  'unrecorded', 'the incident says the collection was not recorded');

SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents WHERE id = (SELECT inc1 FROM _t1400)),
  true, 'and the fee is held rather than silently unpaid');

SELECT ok((SELECT refusal_fee_held_reason FROM public.delivery_incidents WHERE id = (SELECT inc1 FROM _t1400))
          LIKE 'collection unrecorded:%', 'the hold says why it is held, in words a person can read');

SELECT is((SELECT count(*) FROM public.driver_earnings WHERE order_id = (SELECT o1 FROM _t1400)),
  0::bigint, 'nothing was paid on the held route');

-- ── the held fee can be found, and only by someone allowed to settle it ──
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_held_refusal_fees();
  PERFORM set_config('role', 'postgres', true);
  IF (v ->> 'code') IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION 'a captain without the settlement permission was allowed to list held fees: %', v;
  END IF;
END
$f$;
$t$, 'a captain without the settlement permission is refused the held-fee list');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_held_refusal_fees();
  PERFORM set_config('role', 'postgres', true);
  IF (v ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'the finance admin could not list held fees: %', v;
  END IF;
  IF jsonb_array_length(v -> 'held') <> 1 THEN
    RAISE EXCEPTION 'the held fee is not findable without its incident id: %', v -> 'held';
  END IF;
  IF (v -> 'held' -> 0 ->> 'incident_id')::uuid IS DISTINCT FROM t.inc1 THEN
    RAISE EXCEPTION 'the listed held fee is not the one this refusal created';
  END IF;
  IF (v -> 'held' -> 0 ->> 'fee')::numeric <> 15 THEN
    RAISE EXCEPTION 'the listed fee is not the order''s delivery fee: %', v -> 'held' -> 0;
  END IF;
END
$f$;
$t$, 'the finance admin finds the held fee by reading the list, not by knowing its id');

-- ── the boolean routes are untouched ──
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o2, 'walked away', false);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the not-collected route failed: %', v;
  END IF;
END
$f$;
$t$, 'the boolean not-collected route still reports');

SELECT is((SELECT count(*) FROM public.driver_earnings
            WHERE order_id = (SELECT o2 FROM _t1400) AND type = 'cancellation_compensation'),
  1::bigint, 'the not-collected branch still pays the full guaranteed fee at once');

SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o2 FROM _t1400) AND kind = 'customer_refused'),
  false, 'and it creates no hold, because it already knows the cash position');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o3, 'paid in cash', true);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the collected route failed: %', v;
  END IF;
END
$f$;
$t$, 'the boolean collected route still reports');

SELECT is((SELECT amount FROM public.driver_earnings
            WHERE order_id = (SELECT o3 FROM _t1400) AND type = 'refusal_fee'),
  13.50::numeric, 'the collected branch still books the fee less commission as the net earning');

-- The collected fee re-flagged held (the state a duplicate tap used to
-- write): the release door counts both earning types, so it answers
-- ALREADY_PAID instead of hitting driver_earnings_order_uidx as a raw
-- unique violation.
UPDATE public.delivery_incidents SET refusal_fee_held = true
 WHERE order_id = (SELECT o3 FROM _t1400) AND kind = 'customer_refused';
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o3;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'ALREADY_PAID' THEN
    RAISE EXCEPTION 'a re-flagged collected fee was not answered ALREADY_PAID: %', v;
  END IF;
END
$f$;
$t$, 'a re-flagged collected fee answers ALREADY_PAID, not a database error');
SELECT is((SELECT count(*) FROM public.driver_earnings WHERE order_id = (SELECT o3 FROM _t1400)),
  1::bigint, 'and the captain is still paid exactly once');

-- ── a reason with no cash position is refused and closes nothing ──
-- throws_like, not throws_ok: throws_ok's third argument is the expected error
-- message, so passing the title there compares the title against the message
SELECT throws_like(
  format('SELECT public.captain_report_customer_refused(%L::uuid, %L, %L::text)',
         (SELECT o4 FROM _t1400), 'no collection answer', 'not at the door'),
  'COLLECTION_REQUIRED:%', 'the reason-only route refuses');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t1400;
  BEGIN
    PERFORM public.captain_report_customer_refused(t.o4, 'no collection answer', 'not at the door'::text);
  EXCEPTION WHEN OTHERS THEN
    IF position('p_fee_collected' in SQLERRM) = 0 THEN
      RAISE EXCEPTION 'the refusal does not name the missing argument: %', SQLERRM;
    END IF;
  END;
END
$f$;
$t$, 'and the message names p_fee_collected, so a client author can fix the call');

SELECT is((SELECT status FROM public.orders WHERE id = (SELECT o4 FROM _t1400)),
  'delivering', 'the refused call closed nothing');

SELECT is((SELECT count(*) FROM public.delivery_incidents WHERE order_id = (SELECT o4 FROM _t1400)),
  0::bigint, 'and recorded no incident at all');

-- The resolution rule, pinned by a test rather than discovered by a caller. The reason
-- route's third argument is text and 1338's is boolean, so an untyped literal in that
-- position is resolved to text and reaches the refusing route. A SQL caller who writes a
-- bare string here gets a refusal that is correct and unexpected; the test says so out
-- loud so the next reader finds the rule instead of the bug report.
SELECT throws_like(
  format('SELECT public.captain_report_customer_refused(%L::uuid, %L, %L)',
         (SELECT o4 FROM _t1400), 'bare string', 'not at the door'),
  'COLLECTION_REQUIRED:%', 'a bare string literal in the third position reaches the refusing route');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  -- a boolean literal, not a string: this one resolves to 1338's route and pays
  v := public.captain_report_customer_refused(t.o4, 'bare boolean', false);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'OK' THEN
    RAISE EXCEPTION 'a bare boolean literal did not reach the boolean route: %', v;
  END IF;
END
$f$;
$t$, 'and a bare boolean literal reaches the boolean route, so the rule cuts both ways');

-- ── the release door is region-scoped like its siblings ──
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.admin2::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(t.inc1);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'FORBIDDEN_REGION' THEN
    RAISE EXCEPTION 'an out-of-region permission holder released a held fee: %', v;
  END IF;
END
$f$;
$t$, 'a permission holder from another region is refused the release');
SELECT is((SELECT count(*) FROM public.driver_earnings WHERE order_id = (SELECT o1 FROM _t1400)),
  0::bigint, 'and the refused release paid nothing');

-- ── the held fee is releasable through the existing door ──
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(t.inc1);
  PERFORM set_config('role', 'postgres', true);
  IF (v ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'the held fee could not be released: %', v;
  END IF;
END
$f$;
$t$, 'the held fee is released by 1398''s door, once somebody knows the cash position');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_held_refusal_fees();
  PERFORM set_config('role', 'postgres', true);
  IF jsonb_array_length(v -> 'held') <> 0 THEN
    RAISE EXCEPTION 'a released fee is still listed as owed: %', v -> 'held';
  END IF;
END
$f$;
$t$, 'and a released fee stops being listed as owed');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o1, 'repeat tap after release');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'ALREADY_REPORTED'
     OR v ->> 'captain_fee_paid' IS DISTINCT FROM 'true'
     OR v ->> 'captain_fee_held' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'the repeat tap after release does not read paid: %', v;
  END IF;
END
$f$;
$t$, 'and the captain''s repeat tap after release answers paid, not held');

-- ── a rejected refusal's fee is not payable, and pre-existing fees are held ──
-- o6 is refused through the installed route and then rejected as false:
-- the rejection clears the hold, and the release door refuses the rejected
-- incident by name. o5 is the pre-existing shape 1400's backfill exists
-- for: recorded unrecorded, owed, unheld - simulated by clearing the
-- trigger's flag - and a second apply of 1400 holds it again, while the
-- rejected o6 and the already-paid o1 stay unheld.
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o6, 'false claim');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the o6 refusal did not record: %', v;
  END IF;
END
$f$;
$t$, 'a sixth refusal records through the installed route');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o6;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_reject_customer_refusal(v_inc, 'الكابتن سلم الطلب');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the false refusal was not rejected: %', v;
  END IF;
END
$f$;
$t$, 'the finance admin rejects the false refusal');
SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o6 FROM _t1400) AND kind = 'customer_refused'),
  false, 'and the rejection clears the hold, so the fee leaves the owed list');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o6;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'INVALID_STATUS' OR v ->> 'status' IS DISTINCT FROM 'rejected' THEN
    RAISE EXCEPTION 'a rejected refusal''s fee was not refused by name: %', v;
  END IF;
END
$f$;
$t$, 'releasing a rejected incident is refused, naming the rejected status');
SELECT is((SELECT count(*) FROM public.driver_earnings WHERE order_id = (SELECT o6 FROM _t1400)),
  0::bigint, 'and no money moved for the false claim');

-- ── resolved pays, washed-rejected does not ───────────────────────────────
-- o7's held fee is closed by ordinary resolution before anyone releases
-- it: resolution touches no refusal money, so the fee stays owed and
-- the release door pays it. Refusing every non-open incident stranded
-- exactly this fee - owed, listed, unpayable, with no reopen door.
-- o8 is rejected as false and then closed by the same ordinary
-- resolution, which flips its status to 'resolved' and overwrites the
-- judgment columns: the release door must still refuse it, naming the
-- rejected judgment 1398's marker kept, and the backfill below must
-- not re-hold it now that its status reads resolved.
CREATE TEMP TABLE zz1400_r2 AS
SELECT gen_random_uuid() AS o7, gen_random_uuid() AS r7,
       gen_random_uuid() AS o8, gen_random_uuid() AS r8;
GRANT SELECT ON zz1400_r2 TO anon, authenticated;
INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                          delivery_fee, total_amount, payment_status)
SELECT x.o7, t.cust, t.m1, t.d1, 'delivering', 10, 15, 25, 'paid' FROM zz1400_r2 x CROSS JOIN _t1400 t
UNION ALL SELECT x.o8, t.cust, t.m1, t.d1, 'delivering', 10, 15, 25, 'paid' FROM zz1400_r2 x CROSS JOIN _t1400 t;
INSERT INTO public.rides(id, driver_id, order_id, status,
                         pickup_latitude, pickup_longitude,
                         dropoff_latitude, dropoff_longitude)
SELECT x.r7, t.d1, x.o7, 'inTrip', 30.0, 31.0, 30.1, 31.1 FROM zz1400_r2 x CROSS JOIN _t1400 t
UNION ALL SELECT x.r8, t.d1, x.o8, 'inTrip', 30.0, 31.0, 30.1, 31.1 FROM zz1400_r2 x CROSS JOIN _t1400 t;
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(x.o7, 'held, then resolved');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the o7 refusal did not record: %', v;
  END IF;
END
$f$;
$t$, 'a seventh refusal records through the installed route, held');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = x.o7;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.resolve_delivery_incident(v_inc, 'dismissed');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the held incident was not closed by ordinary resolution: %', v;
  END IF;
END
$f$;
$t$, 'an admin closes the held incident by ordinary resolution before releasing it');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb; q jsonb;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_held_refusal_fees();
  PERFORM set_config('role', 'postgres', true);
  SELECT e INTO q FROM jsonb_array_elements(v -> 'held') e
   WHERE (e ->> 'order_id')::uuid = x.o7;
  IF q IS NULL THEN
    RAISE EXCEPTION 'the resolved incident''s held fee is not on the owed list: %', v -> 'held';
  END IF;
  IF q ->> 'incident_status' IS DISTINCT FROM 'resolved' THEN
    RAISE EXCEPTION 'the listed fee does not name its resolved status: %', q;
  END IF;
END
$f$;
$t$, 'the held list still shows the resolved incident''s fee, naming its status');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = x.o7;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  IF (v ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION 'the held fee on the resolved incident could not be released: %', v;
  END IF;
END
$f$;
$t$, 'and the release door pays it: resolution touched no refusal money');
SELECT is((SELECT e.type || '/' || e.amount::text FROM public.driver_earnings e, zz1400_r2 x
            WHERE e.order_id = x.o7),
  'cancellation_compensation/15.00', 'the captain is paid the full fee after resolution');
SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o7 FROM zz1400_r2) AND kind = 'customer_refused'),
  false, 'and the hold clears');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(x.o8, 'false claim, then washed');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the o8 refusal did not record: %', v;
  END IF;
END
$f$;
$t$, 'an eighth refusal records through the installed route, held');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = x.o8;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_reject_customer_refusal(v_inc, 'الكابتن سلم الطلب');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the false refusal was not rejected: %', v;
  END IF;
END
$f$;
$t$, 'the finance admin rejects the false refusal');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = x.o8;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.resolve_delivery_incident(v_inc, 'dismissed');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the rejected incident was not closed by ordinary resolution: %', v;
  END IF;
END
$f$;
$t$, 'ordinary resolution flips the rejected incident to resolved');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; x zz1400_r2%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t1400; SELECT * INTO x FROM zz1400_r2;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = x.o8;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'INVALID_STATUS' OR v ->> 'status' IS DISTINCT FROM 'rejected' THEN
    RAISE EXCEPTION 'a washed rejected refusal''s fee was not refused by name: %', v;
  END IF;
END
$f$;
$t$, 'but releasing it is still refused, naming the rejected judgment the marker kept');
SELECT is((SELECT count(*) FROM public.driver_earnings WHERE order_id = (SELECT o8 FROM zz1400_r2)),
  0::bigint, 'and no money moved for the washed false claim');
SELECT is((SELECT i.status || '/' || (i.refusal_rejected_at IS NOT NULL)::text
             FROM public.delivery_incidents i, zz1400_r2 x WHERE i.order_id = x.o8),
  'resolved/true', 'the row reads resolved with its rejection marker still set');

SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o5, 'recorded before the hold existed');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the o5 refusal did not record: %', v;
  END IF;
  -- the pre-1400 shape: unrecorded, owed, and no flag anywhere
  UPDATE public.delivery_incidents
     SET refusal_fee_held = false, refusal_fee_held_reason = NULL
   WHERE order_id = t.o5 AND kind = 'customer_refused';
END
$f$;
$t$, 'a pre-existing unrecorded refusal stands unheld, as the installed app left it');

\i supabase/migrations/1400_refusal_collection_required_and_fee_held.sql

SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o5 FROM _t1400) AND kind = 'customer_refused'),
  true, 'the backfill holds the pre-existing unrecorded fee');
SELECT lives_ok($t$
DO $f$
DECLARE t _t1400%ROWTYPE; v jsonb; q jsonb;
BEGIN
  SELECT * INTO t FROM _t1400;
  PERFORM set_config('request.jwt.claim.sub', t.admin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_held_refusal_fees();
  PERFORM set_config('role', 'postgres', true);
  SELECT e INTO q FROM jsonb_array_elements(v -> 'held') e
   WHERE (e ->> 'order_id')::uuid = t.o5;
  IF q IS NULL THEN
    RAISE EXCEPTION 'the backfilled fee is not findable in the held list: %', v -> 'held';
  END IF;
END
$f$;
$t$, 'and the backfilled fee is findable without its incident id');
SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o6 FROM _t1400) AND kind = 'customer_refused'),
  false, 'while the rejected fee stays unheld: the backfill does not resurrect a judged-false claim');
SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o1 FROM _t1400) AND kind = 'customer_refused'),
  false, 'and the already-paid fee stays unheld: the ledger already answered it');
SELECT is((SELECT refusal_fee_held FROM public.delivery_incidents
            WHERE order_id = (SELECT o8 FROM zz1400_r2) AND kind = 'customer_refused'),
  false, 'and the backfill does not re-hold the reject-then-resolved fee: the marker excludes what the status flip washed');
SELECT is((SELECT count(*) FROM public.driver_earnings WHERE order_id = (SELECT o7 FROM zz1400_r2)),
  1::bigint, 'while the resolved-and-released fee stays paid exactly once');

SELECT * FROM finish();
ROLLBACK;
