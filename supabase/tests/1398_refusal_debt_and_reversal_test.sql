-- 1398: who pays when the customer refuses the delivery.
--
-- Re-cut of #1814's 1344 test on today's ground (1338/1339 as #1899 left
-- them, 1386's fee flags, 1354's grace-at-zero clock). The money assertions
-- are the old file's; what changed is the ground under three of them: the
-- collected earning is 1339's 'refusal_fee', the repeat-tap answer carries
-- 1386's flags (and reads the ledger after a release, which is 1398's
-- splice), and the lock section now also proves 1354's zero semantics
-- survive on the commission balance while a fee-only zero starts no clock.
--
-- It must: pay the captain the fee on every reason (the fee is for the trip);
-- charge the merchant the fee when the fault is his (short, wrong, damaged) and
-- refund the customer in full when the order was paid; charge nobody when the
-- refusal has no reason; make 'not_wanted' and only 'not_wanted' a debt on the
-- customer that blocks his next order; let an admin settle or write the debt off;
-- let an admin reject a refusal, which returns the merchant's charge, voids the
-- debt (and creates none), records the platform's cost and never touches the captain's pay; keep a rejected refusal terminal for
-- the stamp's money and the held fee's release after any status flip, marker and all, while a held fee closed by ordinary
-- resolution stays payable; keep a refusal fee out of the debt
-- that locks a shop; and give the merchant a way to dispute the charge from his
-- own wallet.
--
-- What this file does NOT prove, on purpose: it drives the real path
-- (captain_report_customer_refused -> the finalizer -> the order row) rather
-- than inserting incidents, earnings and charges by hand, because a test that
-- inserts the fact stays green through the exact bug it was written to catch.
-- The region branch of the admin gate is 361's and is not re-proven here: the
-- finance fixture holds the named permissions with no region assignment, so the
-- allowed calls prove the permission gate passes, and the bystander assertions
-- cover the refusal.
--
-- Run after migrations 1398-1401. Synthetic fixtures; everything rolls back.
BEGIN;
-- The plan is the count of assertion calls in this file (SELECT is/ok/
-- lives_ok/throws_*), counted from the file itself, not trimmed to
-- whichever number makes the run quiet.
SELECT plan(183);

CREATE TEMP TABLE _t912 (cap_uid uuid, cust uuid, oth uuid, fin uuid, own uuid, mow uuid,
                         m1 uuid, m2 uuid, d1 uuid,
                         r_paid uuid, r_short uuid, r_paidshort uuid, r_wrong uuid,
                         r_damaged uuid, r_none uuid, r_invalid uuid, r_debt uuid,
                         r_reject uuid, r_mreject uuid, r_settle uuid,
                         o_paid uuid, o_short uuid, o_paidshort uuid, o_wrong uuid,
                         o_damaged uuid, o_none uuid, o_invalid uuid, o_debt uuid,
                         o_reject uuid, o_mreject uuid, o_settle uuid,
                         o_cash uuid, r_cash uuid);
GRANT SELECT ON _t912 TO anon, authenticated;
-- The fixture records which step died and why, in the test's own title: the CI log
-- cuts a failing line at about 120 characters and drops the died: diagnostic.
CREATE TEMP TABLE _t912_fxerr (step text, msg text);

DO $fx$
DECLARE v_step text := 'declare'; v_reg uuid := gen_random_uuid(); cap uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
        oth uuid := gen_random_uuid(); fin uuid := gen_random_uuid();
        own uuid := gen_random_uuid(); mow uuid := gen_random_uuid();
        m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
        d1 uuid := gen_random_uuid();
        r_paid uuid := gen_random_uuid(); r_short uuid := gen_random_uuid();
        r_paidshort uuid := gen_random_uuid(); r_wrong uuid := gen_random_uuid();
        r_damaged uuid := gen_random_uuid(); r_none uuid := gen_random_uuid();
        r_invalid uuid := gen_random_uuid(); r_debt uuid := gen_random_uuid();
        r_reject uuid := gen_random_uuid(); r_mreject uuid := gen_random_uuid();
        r_settle uuid := gen_random_uuid();
        o_paid uuid := gen_random_uuid(); o_short uuid := gen_random_uuid();
        o_paidshort uuid := gen_random_uuid(); o_wrong uuid := gen_random_uuid();
        o_damaged uuid := gen_random_uuid(); o_none uuid := gen_random_uuid();
        o_invalid uuid := gen_random_uuid(); o_debt uuid := gen_random_uuid();
        o_reject uuid := gen_random_uuid(); o_mreject uuid := gen_random_uuid();
        o_settle uuid := gen_random_uuid();
        o_cash uuid := gen_random_uuid(); r_cash uuid := gen_random_uuid();
BEGIN
  -- financial_permissions has foreign keys to auth.users, so the six ids exist there
  -- first, as 601_admin_money_fixes_test and financial_helpers_561_regression seed them.
  v_step := 'auth.users';
  INSERT INTO auth.users(id, email)
    SELECT g, g::text || '@example.invalid' FROM unnest(ARRAY[cap, cu, oth, fin, own, mow]) g
    ON CONFLICT (id) DO NOTHING;
  v_step := 'users';
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (cap, cap::text||'@example.invalid', 'Refusal Captain', 'driver'),
    (cu,  cu::text||'@example.invalid',  'Refusing Customer', 'customer'),
    (oth, oth::text||'@example.invalid', 'Bystander', 'customer'),
    (fin, fin::text||'@example.invalid', 'Finance Staff', 'admin'),
    (own, own::text||'@example.invalid', 'Owner', 'owner'),
    (mow, mow::text||'@example.invalid', 'Shop Owner', 'merchant')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;

  v_step := 'financial_permissions';
  INSERT INTO public.financial_permissions (user_id, permission, granted_by) VALUES
    (fin, 'reverse_captain_compensation', own),
    (fin, 'settle_customer_debt', own),
    (fin, 'write_off_customer_debt', own);

  -- 361's _admin_scope_allows: is_admin() (675: admin_management row), then an assignment that
  -- covers the customer's region (scope set explicitly: 860 made the default 'self'), and the
  -- region on users AND on user_region_preferences. Without these fin gets a denial that looks like a bug.
  v_step := 'finance admin scope';
  INSERT INTO public.regions(id, code, name_ar, type) VALUES (v_reg, 'fx912-' || v_reg::text, 'منطقة اختبار', 'city');
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (fin, own, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES (fin, v_reg, 'descendants', own);
  UPDATE public.users SET region_id = v_reg WHERE id IN (cu, oth);
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
    SELECT g, v_reg, 'verified' FROM unnest(ARRAY[cu, oth]) g;

  v_step := 'merchants';
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, mow, 'Refusal Shop', 15, 20, 'active', true),
           (m2, own, 'Second Shop', 15, 20, 'active', true);
  v_step := 'drivers';
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (d1, cap, 'Refusal Captain');

  v_step := 'orders';
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, subtotal,
                            delivery_fee, total_amount, payment_status)
    VALUES (o_paid,     cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o_short,    cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_paidshort,cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o_wrong,    cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_damaged,  cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_none,     cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_invalid,  cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_debt,     cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_reject,   cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_mreject,  cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_settle,   cu, m1, d1, 'delivering', 10, 15, 25, 'pending'),
           (o_cash,     cu, m1, d1, 'delivering', 10, 15, 25, 'pending');

  v_step := 'rides';
  INSERT INTO public.rides(id, driver_id, order_id, status,
                           pickup_latitude, pickup_longitude,
                           dropoff_latitude, dropoff_longitude)
    VALUES (r_paid, d1, o_paid, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_short, d1, o_short, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_paidshort, d1, o_paidshort, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_wrong, d1, o_wrong, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_damaged, d1, o_damaged, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_none, d1, o_none, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_invalid, d1, o_invalid, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_debt, d1, o_debt, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_reject, d1, o_reject, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_mreject, d1, o_mreject, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_settle, d1, o_settle, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_cash, d1, o_cash, 'inTrip', 30.0, 31.0, 30.1, 31.1);
  -- the captain is at the door: the arrival check is what decides whether
  -- the fee is paid at report time or held for review
  INSERT INTO public.driver_locations(driver_id, latitude, longitude, updated_at)
    VALUES (d1, 30.1, 31.1, now())
  ON CONFLICT (driver_id) DO UPDATE
    SET latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude,
        updated_at = EXCLUDED.updated_at;

  v_step := 'fixture table';
  INSERT INTO _t912 VALUES (cap, cu, oth, fin, own, mow, m1, m2, d1,
    r_paid, r_short, r_paidshort, r_wrong, r_damaged, r_none, r_invalid, r_debt,
    r_reject, r_mreject, r_settle,
    o_paid, o_short, o_paidshort, o_wrong, o_damaged, o_none, o_invalid, o_debt,
    o_reject, o_mreject, o_settle, o_cash, r_cash);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t912_fxerr VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;
SELECT ok(NOT EXISTS (SELECT 1 FROM _t912_fxerr),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70) FROM _t912_fxerr LIMIT 1),
                          'captain, customer, two shops, owner, finance admin, eleven orders'));

-- A helper: report a refusal as the captain, with a reason, and with the answer
-- to the door's other question - did he collect the fee in cash. The default is
-- false, which is "the customer did not pay it": 1338's route then credits the fee
-- from the platform, the same earning type and amount the reason route used to
-- post, so every case below keeps the money assertion it was written with.
CREATE OR REPLACE FUNCTION pg_temp.t912_report(p_order uuid, p_note text, p_reason text,
                                               p_collected boolean DEFAULT false)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE t _t912%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(p_order, p_note, p_reason, p_collected);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- The held refusal at o_invalid (the 4-arg captain report, 'held arrival fixture') leaves
-- the shared customer owing 15.00, and the block that case proves is a BEFORE INSERT
-- trigger on orders - so every later fixture order for the same customer dies on it at
-- its INSERT. This is the explicit reset those fixtures call. It names what it clears and
-- why, instead of pointing them at a second customer: a fixture that carries state
-- between cases cannot be run alone, and the state has to be cleared where it is carried.
-- The block assertion itself is untouched - this clears a fixture's leftover, it does not
-- stop the trigger firing.
--
-- The settlement is a real settlement, so it carries a real settler: 1398's constraint
-- says a settled debt has both settled_at and settled_by, and a reset that
-- skips settled_by is a repair that breaks the invariant it is repairing around. The
-- settler is the fixture's own finance admin (t.fin), the same one the write-off case
-- uses, not a new row.
CREATE OR REPLACE FUNCTION pg_temp.t912_clear_debts() RETURNS bigint LANGUAGE sql AS $fn$
  WITH cleared AS (
    UPDATE public.customer_delivery_debts d
       SET status = 'settled', settled_at = now(),
           settled_by = (SELECT fin FROM _t912),
           settle_reference = 'fixture reset between cases',
           settle_note = 'the fixture that proved the block is done with this debt'
     WHERE d.user_id = (SELECT cust FROM _t912) AND d.status = 'open'
    RETURNING 1)
  SELECT count(*) FROM cleared
$fn$;

-- ── 'not_wanted': the customer keeps paying the fee, and owes it if unpaid ──
-- With the rollout switch still off, an old client is not held even without a fix.
DELETE FROM public.driver_locations WHERE driver_id = (SELECT d1 FROM _t912);
CREATE TEMP TABLE zz1398_paid AS
SELECT pg_temp.t912_report((SELECT o_paid FROM _t912), 'مش عايزه', 'not_wanted') AS result;
GRANT SELECT ON zz1398_paid TO anon, authenticated;
SELECT is((SELECT result->>'ok' FROM zz1398_paid),
  'true', 'a not_wanted refusal on a paid order is recorded');
SELECT is((SELECT (result->>'captain_amount')::numeric FROM zz1398_paid),
  15::numeric, 'with the gate off, the paid response reports the posted amount without arrival');
INSERT INTO public.driver_locations(driver_id,latitude,longitude,updated_at)
SELECT d1,30.1,31.1,now() FROM _t912;
SELECT is((SELECT e.type || '/' || e.amount::text FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_paid),
  'cancellation_compensation/15.00', 'the captain is paid the fee as one ledger row');
SELECT is((SELECT coalesce(sum(wt.amount), 0)::text FROM public.wallet_transactions wt, _t912 t
            WHERE wt.wallet_id = (SELECT w.id FROM public.wallets w WHERE w.user_id = t.cust)
              AND wt.reference_type = 'refund' AND wt.reference_id = t.o_paid),
  '10.00', 'the customer is refunded the goods only: he kept the fee');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_paid),
  0::bigint, 'a paid order leaves no debt');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_paid),
  0::bigint, 'the merchant is not charged when the customer simply changed his mind');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t912;
  UPDATE public.orders SET payment_status = 'paid', updated_at = now() WHERE id = t.o_paid;
END
$f$;
$t$, 'the customer pays the delivery fee afterwards');

SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_paid AND e.type = 'cancellation_compensation'),
  1::bigint, 'the later payment does not touch the captain''s fee');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_paid AND e.amount < 0),
  0::bigint, 'the later payment reverses nothing');

-- ── the merchant's fault: he pays the trip, the customer pays nothing ─────
SELECT is((pg_temp.t912_report((SELECT o_short FROM _t912), 'ناقص صنف', 'short') ->> 'ok'),
  'true', 'a short order refusal is recorded');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_short AND e.type = 'cancellation_compensation'),
  1::bigint, 'the captain is paid on a merchant-fault refusal too');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_short),
  0::bigint, 'a short order leaves the customer owing nothing');
SELECT is((SELECT l.kind || '/' || l.amount::text FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_short),
  'refusal_delivery_fee/-15.00', 'the merchant is charged the fee as a named ledger row');
SELECT is((SELECT count(*) FROM public.notifications n, _t912 t
            WHERE n.user_id = t.mow AND n.data ->> 'event' = 'refusal_fee_charged'
              AND n.data ->> 'order_id' = t.o_short::text),
  1::bigint, 'the merchant is told in Arabic, with the order, the reason and the amount');

SELECT is((pg_temp.t912_report((SELECT o_paidshort FROM _t912), 'غلط', 'wrong') ->> 'ok'),
  'true', 'a wrong order refusal on a paid order is recorded');
-- Both identities, because 1398 splits the refund across two: when a canonical refund
-- already owns the order's reference, the fee remainder is credited under
-- 'refusal_refund_remainder' (the CASE on p_reference_type), since 558's uniqueness will
-- not let a second row reuse 'refund'. Summing only 'refund' reads 10.00 and calls a
-- customer who was made whole short-changed.
-- Measured by summing the wallet rows directly rather than through
-- _order_refund_credited, so the assertion reads the money and not the
-- helper: the helper counts the remainder identity since 1398 (and its
-- legacy NULL-user shape since 1401, proven in 1401's own test), and the
-- partial-refund section below asserts through the helper itself.
SELECT is((SELECT coalesce(sum(wt.amount), 0)::numeric FROM public.wallet_transactions wt, _t912 t
            WHERE wt.wallet_id = (SELECT w.id FROM public.wallets w WHERE w.user_id = t.cust)
              AND wt.type = 'credit'
              AND (wt.reference_id = t.o_paidshort
                   OR wt.reference_id IN (SELECT r.id FROM public._1398_refusal_refund_remainders r
                                           WHERE r.order_id = t.o_paidshort))),
  25::numeric, 'on a merchant fault the customer is refunded the fee as well: he pays nothing');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_paidshort AND l.kind = 'refusal_delivery_fee'),
  1::bigint, 'the merchant is charged even though the customer had paid the fee');

SELECT is((pg_temp.t912_report((SELECT o_damaged FROM _t912), 'تالف', 'damaged') ->> 'ok'),
  'true', 'a damaged order refusal is recorded');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l
            WHERE l.kind = 'refusal_delivery_fee'
              AND l.order_id IN ((SELECT o_short FROM _t912),
                                 (SELECT o_paidshort FROM _t912),
                                 (SELECT o_damaged FROM _t912))),
  3::bigint, 'all three merchant-fault reasons charge the merchant');

-- ── no reason, and a reason that is not one of the four ───────────────────
SELECT is((pg_temp.t912_report((SELECT o_none FROM _t912), 'مش فاهم', NULL) ->> 'ok'),
  'true', 'a refusal with no reason is still recorded');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_none AND e.type = 'cancellation_compensation'),
  1::bigint, 'the captain is paid on a refusal with no reason');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_none),
  0::bigint, 'a refusal with no reason charges the customer nothing');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_none),
  0::bigint, 'a refusal with no reason charges the merchant nothing');

-- The counter that makes a reason-less report safe to allow: the owner can see which
-- captain keeps arriving without a reason. It is a list, not a gate - the captain above
-- was paid, and these assertions read the list rather than stop the payment.
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT set_config('role', 'authenticated', true);
SELECT is(public.admin_list_reason_less_refusals() ->> 'ok',
  'true', 'the finance admin can read the reason-less refusal list');
-- The list is region-scoped like its sibling, and this captain has no region: a regional
-- admin does not see him. That is the permission model being tested rather than assumed.
--
-- Empty is the rule working here, and it is also the exact shape that produced a
-- held-fee defect in a sibling list earlier today, so it is worth saying which is which:
-- this captain's region never resolved, so he is invisible to a regional admin and
-- visible to the owner two assertions down. In production that is correct only BECAUSE
-- the owner sees him - a captain whose region never resolved would otherwise be
-- invisible to every regional admin, and the owner's view is the only thing that keeps
-- him from rotting unnoticed. What would make this test wrong: if the owner's call below
-- returned nothing either, empty would then mean the list cannot see the incident at
-- all, rather than that scoping worked.
SELECT is(jsonb_array_length(public.admin_list_reason_less_refusals() -> 'captains'),
  0, 'a regional admin does not see a captain outside their region');
-- The owner-level admin, who has no region assignments, sees the whole thing - which is
-- where a captain's habit across regions belongs.
SELECT set_config('request.jwt.claim.sub', (SELECT own FROM _t912)::text, true);
SELECT is((public.admin_list_reason_less_refusals() -> 'captains' -> 0 ->> 'refusals')::int,
  1, 'the owner sees the reason-less refusal counted against the captain who reported it');
SELECT set_config('request.jwt.claim.sub', (SELECT cap_uid FROM _t912)::text, true);
SELECT is(public.admin_list_reason_less_refusals() ->> 'code',
  'FORBIDDEN', 'the captain cannot read the reason-less list');
SELECT set_config('role', 'postgres', true);

SELECT is((pg_temp.t912_report((SELECT o_invalid FROM _t912), 'سبب مخترع', 'other') ->> 'code'),
  'INVALID_REASON', 'a reason outside the four is refused');
SELECT is((SELECT count(*) FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_invalid),
  0::bigint, 'the refused reason leaves no incident behind');

-- ── the debt, the block, and the admin who releases it ────────────────────
SELECT is((pg_temp.t912_report((SELECT o_debt FROM _t912), 'مش عايزه', 'not_wanted') ->> 'ok'),
  'true', 'a not_wanted refusal on a cash order is recorded');
SELECT is((SELECT d.status || '/' || d.amount::text FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_debt),
  'open/15.00', 'the unpaid fee becomes a debt on the customer, once');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; v_msg text; v_new uuid := gen_random_uuid();
BEGIN
  SELECT * INTO t FROM _t912;
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee,
                              total_amount, payment_status)
    VALUES (v_new, t.cust, t.m1, 'pending', 10, 15, 25, 'pending');
    RAISE EXCEPTION 'the order was accepted while the customer owed the delivery fee';
  EXCEPTION WHEN OTHERS THEN
    v_msg := SQLERRM;
    IF v_msg LIKE '%the order was accepted%' THEN RAISE; END IF;
  END;
  IF v_msg NOT LIKE '%ORDER_BLOCKED_DELIVERY_DEBT%' THEN
    RAISE EXCEPTION 'the block did not fire, the error was: %', v_msg;
  END IF;
  IF v_msg NOT LIKE '%رسوم توصيل%' THEN
    RAISE EXCEPTION 'the block carried no Arabic sentence: %', v_msg;
  END IF;
END
$f$;
$t$, 'an open debt refuses the next order, and the refusal speaks Arabic');

SELECT set_config('request.jwt.claim.sub', (SELECT cust FROM _t912)::text, true);
SELECT is(public.get_my_order_block() ->> 'blocked', 'true',
  'the app can ask about the block before checkout');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb; v_debt uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  -- The id is read BEFORE the role switch, on purpose. authenticated has no
  -- SELECT on customer_delivery_debts (1398 revokes it, and this file asserts
  -- exactly that two sections below), so looking the id up as that role makes the
  -- block die of a missing privilege instead of testing the permission it is
  -- about. The assertion is unchanged: the function must still answer FORBIDDEN.
  SELECT d.id INTO v_debt FROM public.customer_delivery_debts d WHERE d.order_id = t.o_debt;
  PERFORM set_config('request.jwt.claim.sub', t.oth::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_write_off_customer_debt(v_debt, 'ملوش ذنب');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION 'a customer wrote off a debt: %', v;
  END IF;
END
$f$;
$t$, 'someone without the permission cannot write a debt off');

SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_write_off_customer_debt(
            (SELECT d.id FROM public.customer_delivery_debts d, _t912 t
              WHERE d.order_id = t.o_debt),
            'العميل بلغ إن الكابتن مردش') ->> 'ok',
  'true', 'the finance admin writes the debt off and says why');

SELECT is((SELECT d.status FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_debt),
  'written_off', 'the debt records that an admin forgave it');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; v_new uuid := gen_random_uuid();
BEGIN
  SELECT * INTO t FROM _t912;
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee,
                            total_amount, payment_status)
  VALUES (v_new, t.cust, t.m1, 'pending', 10, 15, 25, 'pending');
END
$f$;
$t$, 'with the debt written off the customer can order again');

-- ── the refusal that was not true ─────────────────────────────────────────
SELECT is((pg_temp.t912_report((SELECT o_reject FROM _t912), 'مش عايزه', 'not_wanted') ->> 'ok'),
  'true', 'a fourth not_wanted refusal is recorded, with its debt');

SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, _t912 t WHERE i.order_id = t.o_reject),
            'الكابتن سلم الطلب فعلا') ->> 'platform_borne',
  'true', 'rejecting the refusal records what the platform carries');

SELECT is((SELECT e.type || '/' || e.amount::text FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_reject),
  'cancellation_compensation/15.00',
  'the captain''s fee is untouched by the rejection, to the piastre');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.driver_id = t.d1 AND e.amount < 0),
  0::bigint, 'no negative row exists anywhere on the captain''s ledger');
SELECT is((SELECT c.amount::text FROM public.platform_borne_refusal_costs c, _t912 t
            WHERE c.order_id = t.o_reject),
  '15.00', 'the platform''s cost of the guarantee is its own named line');

SELECT is((SELECT i.status FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_reject),
  'rejected', 'the incident records that the claim was rejected');
SELECT is((SELECT d.status FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_reject),
  'void', 'the debt the false refusal created is void');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb; n bigint; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  -- Same rule as the write-off block: the incident id is read before the role
  -- switch, so the assertion tests the function's status guard and not the
  -- caller's ability to read delivery_incidents as authenticated (row security
  -- hides the row from that role, which turned the argument into NULL and the
  -- answer into NOT_FOUND).
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o_reject;
  PERFORM set_config('request.jwt.claim.sub', t.fin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_reject_customer_refusal(v_inc, 'تاني');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'INVALID_STATUS' THEN
    RAISE EXCEPTION 'a second rejection was accepted: %', v;
  END IF;
  SELECT count(*) INTO n FROM public.platform_borne_refusal_costs c, _t912 t2
   WHERE c.order_id = t2.o_reject;
  IF n <> 1 THEN
    RAISE EXCEPTION 'the second rejection recorded the cost again: % rows', n;
  END IF;
END
$f$;
$t$, 'a second rejection answers INVALID_STATUS and records nothing twice');

-- a rejected merchant charge goes back to the shop
SELECT is((pg_temp.t912_report((SELECT o_mreject FROM _t912), 'ناقص', 'short') ->> 'ok'),
  'true', 'a merchant-fault refusal is recorded for the rejection case');

SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, _t912 t WHERE i.order_id = t.o_mreject),
            'الطلب كان سليم والكابتن اللي غلط') ->> 'merchant_reversed',
  'true', 'rejecting a merchant-fault refusal gives the shop its fee back');

SELECT is((SELECT l.kind || '/' || l.amount::text FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_mreject AND l.kind = 'refusal_delivery_fee_reversal'),
  'refusal_delivery_fee_reversal/15.00', 'the reversal is its own row on the merchant ledger');

SELECT is((SELECT earnings_balance FROM public.drivers WHERE id = (SELECT d1 FROM _t912)),
  (SELECT COALESCE(sum(e.amount), 0) FROM public.driver_earnings e WHERE e.driver_id = (SELECT d1 FROM _t912)),
  'the captain''s balance is the ledger sum, and the ledger has no take-back in it');

-- ── the fee never locks a shop ────────────────────────────────────────────
SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t912;
  -- a shop whose only debt is refusal fees, whose grace clock ran out long ago
  UPDATE public.merchant_commission_accounts
     SET grace_started_at = now() - interval '30 hours'
   WHERE merchant_id = t.m1;
  -- a second shop in commission debt, same clock
  PERFORM public._mwallet_post(t.m2, 'commission', -15, t.o_invalid, 'test commission', NULL);
  UPDATE public.merchant_commission_accounts
     SET grace_started_at = now() - interval '30 hours'
   WHERE merchant_id = t.m2;
END
$f$;
$t$, 'two shops go into debt: one by refusal fees only, one by commission');

SELECT is(public._merchant_lock_state((SELECT m1 FROM _t912)) ->> 'state', 'grace',
  'refusal fees alone never lock a shop, however long the grace clock has run');
SELECT is(public._merchant_lock_state((SELECT m2 FROM _t912)) ->> 'state', 'locked',
  'commission debt still locks a shop exactly as it did');

-- 1354's zero semantics, composed with the fee exclusion: a shop whose only
-- negative is a refusal fee gets no clock at all, and a shop whose
-- commission balance lands exactly on zero with no fee outstanding gets
-- 1354's clock, exactly as it did before this file.
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
SELECT gen_random_uuid(), t.mow, 'Fee Only Shop', 15, 20, 'active', true FROM _t912 t;
CREATE TEMP TABLE zz1398_shops AS
SELECT (SELECT id FROM public.merchants WHERE name = 'Fee Only Shop') AS m3,
       gen_random_uuid() AS m4, gen_random_uuid() AS o3, gen_random_uuid() AS o4;
GRANT SELECT ON zz1398_shops TO anon, authenticated;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
SELECT m4, t.mow, 'Zero Commission Shop', 15, 20, 'active', true FROM zz1398_shops, _t912 t;
-- The ledger check wants an order behind every non-topup row, so each post
-- below names a fixture order of its own shop.
INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, delivery_fee, total_amount, payment_status)
SELECT z.o3, t.oth, z.m3, 'cancelled', 10, 15, 25, 'pending' FROM zz1398_shops z, _t912 t
UNION ALL SELECT z.o4, t.oth, z.m4, 'cancelled', 10, 15, 25, 'pending' FROM zz1398_shops z, _t912 t;
SELECT public._mwallet_post((SELECT m3 FROM zz1398_shops), 'refusal_delivery_fee', -15, (SELECT o3 FROM zz1398_shops), 'fixture fee only', NULL);
SELECT is((SELECT grace_started_at FROM public.merchant_commission_accounts
            WHERE merchant_id = (SELECT m3 FROM zz1398_shops)),
  NULL::timestamptz, 'a refusal fee alone starts no grace clock');
SELECT is(public._merchant_lock_state((SELECT m3 FROM zz1398_shops)) ->> 'state', 'open',
  'and the fee-only shop is open, not locked by a clock the fee started');
SELECT is((public._merchant_lock_state((SELECT m3 FROM zz1398_shops)) ->> 'refusal_fee_debt')::numeric,
  15::numeric, 'while the fee it owes is reported as its own number');
SELECT public._mwallet_post((SELECT m4 FROM zz1398_shops), 'topup', 15, NULL, 'fixture topup', NULL);
SELECT public._mwallet_post((SELECT m4 FROM zz1398_shops), 'commission', -15, (SELECT o4 FROM zz1398_shops), 'fixture commission to zero', NULL);
SELECT ok((SELECT grace_started_at FROM public.merchant_commission_accounts
            WHERE merchant_id = (SELECT m4 FROM zz1398_shops)) IS NOT NULL,
  'a commission balance landing exactly on zero still starts 1354''s clock');
SELECT is(public._merchant_lock_state((SELECT m4 FROM zz1398_shops)) ->> 'state', 'grace',
  'and that shop is in grace, exactly as 1354 leaves it');

-- ── the merchant can put the charge in front of someone who can undo it ───
SELECT set_config('request.jwt.claim.sub', (SELECT mow FROM _t912)::text, true);
SELECT is(public.merchant_refusal_charges() ->> 'ok', 'true',
  'the shop owner can read his refusal charges');

SELECT is(public.merchant_dispute_refusal_fee((SELECT o_short FROM _t912),
            'الطلب كان كامل ومفيش حاجة ناقصة') ->> 'ok',
  'true', 'the shop owner disputes the charge from his own wallet');

SELECT is((SELECT i.merchant_disputed_at IS NOT NULL FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_short),
  true, 'the dispute is recorded on the incident an admin reviews');

SELECT is((SELECT public.merchant_dispute_refusal_fee((SELECT o_short FROM _t912), 'تاني') ->> 'code'),
  'ALREADY_DISPUTED', 'a second dispute answers ALREADY_DISPUTED');

-- ── a dispute survives ordinary resolution ────────────────────────────────
-- resolve_delivery_incident closes the incident and touches no refusal
-- money. Resolving first must not strand the merchant's charge: the dispute
-- still arrives, the review list still shows it (naming its status), and
-- the reject door still reverses it. 'rejected' stays terminal.
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.resolve_delivery_incident(
            (SELECT i.id FROM public.delivery_incidents i, _t912 t WHERE i.order_id = t.o_damaged),
            'dismissed') ->> 'ok',
  'true', 'an admin closes the damaged incident by ordinary resolution');

SELECT set_config('request.jwt.claim.sub', (SELECT mow FROM _t912)::text, true);
SELECT is(public.merchant_dispute_refusal_fee((SELECT o_damaged FROM _t912),
            'الطلب التالف ده مش من عندنا') ->> 'ok',
  'true', 'the merchant can still dispute the charge after resolution');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb; q jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.fin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_list_disputed_refusal_fees();
  PERFORM set_config('role', 'postgres', true);
  SELECT e INTO q FROM jsonb_array_elements(v -> 'disputes') e
   WHERE (e ->> 'order_id')::uuid = t.o_damaged;
  IF q IS NULL THEN
    RAISE EXCEPTION 'the resolved incident''s dispute is not on the review list: %', v;
  END IF;
  IF q ->> 'incident_status' IS DISTINCT FROM 'resolved' THEN
    RAISE EXCEPTION 'the listed dispute does not name its resolved status: %', q;
  END IF;
END
$f$;
$t$, 'the review list shows the dispute on the resolved incident, naming its status');

SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, _t912 t WHERE i.order_id = t.o_damaged),
            'الاعتراض صح والطلب كان سليم') ->> 'merchant_reversed',
  'true', 'rejecting the resolved incident''s dispute gives the shop its fee back');

SELECT is((SELECT l.kind || '/' || l.amount::text FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_damaged AND l.kind = 'refusal_delivery_fee_reversal'),
  'refusal_delivery_fee_reversal/15.00', 'the reversal lands as its own row after resolution');

SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o_damaged;
  PERFORM set_config('request.jwt.claim.sub', t.fin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_reject_customer_refusal(v_inc, 'تاني');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'INVALID_STATUS' THEN
    RAISE EXCEPTION 'a rejected refusal was decided twice: %', v;
  END IF;
END
$f$;
$t$, 'and rejected stays terminal: a second decision answers INVALID_STATUS');

-- ── settling a debt an admin saw paid ────────────────────────────────────
SELECT is((pg_temp.t912_report((SELECT o_settle FROM _t912), 'مش عايزه', 'not_wanted') ->> 'ok'),
  'true', 'a fifth not_wanted refusal leaves a debt to settle');

SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_settle_customer_debt(
            (SELECT d.id FROM public.customer_delivery_debts d, _t912 t
              WHERE d.order_id = t.o_settle),
            'InstaPay 4471', 'وصل تحويل من العميل') ->> 'ok',
  'true', 'the finance admin settles the debt against a transfer he saw');

SELECT is((SELECT d.status || '/' || d.settle_reference FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_settle),
  'settled/InstaPay 4471', 'the debt keeps the reference it was settled against');

SELECT set_config('request.jwt.claim.sub', (SELECT cust FROM _t912)::text, true);
SELECT is(public.get_my_order_block() ->> 'blocked', 'false',
  'nothing is open any more, so nothing is blocked');

-- ── the surface ──────────────────────────────────────────────────────────
SELECT ok(NOT has_function_privilege('anon', 'public.admin_reject_customer_refusal(uuid,text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.admin_settle_customer_debt(uuid,text,text,uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.admin_write_off_customer_debt(uuid,text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.get_my_order_block()', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.merchant_dispute_refusal_fee(uuid,text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.merchant_refusal_charges(integer)', 'EXECUTE'),
  'anon cannot execute any of the six functions');

SELECT ok(NOT has_table_privilege('authenticated', 'public.customer_delivery_debts', 'SELECT'),
  'a client cannot read the debt table directly; it asks get_my_order_block()');

-- ── a rejected refusal never puts a debt on the customer ─────────────────
-- o_paidshort was a paid order refused for a merchant-fault reason, so the
-- customer was refunded in full. Rejecting that refusal must leave him with no
-- debt at all: the owner's rule is a debt only for not_wanted.
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, _t912 t WHERE i.order_id = t.o_paidshort),
            'الطلب كان صح') ->> 'ok',
  'true', 'a paid merchant-fault refusal can be rejected');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_paidshort),
  0::bigint, 'rejecting a refusal leaves the customer with no debt');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_paidshort AND e.type = 'cancellation_compensation' AND e.amount = 15.00),
  1::bigint, 'and the captain''s fee on that order is still whole');
SELECT is((SELECT c.amount::text FROM public.platform_borne_refusal_costs c, _t912 t
            WHERE c.order_id = t.o_paidshort),
  '15.00', 'the platform carries that fee on the named line');

SELECT ok((SELECT arrival_gate_enabled IS FALSE FROM public._1398_refusal_rollout WHERE id = 1),
  'hold gate defaults off for installed legacy clients');
SELECT lives_ok($flag$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public.owner_set_refusal_arrival_gate(true, 'fixture nonowner');
    RAISE EXCEPTION 'the nonowner switched the fee gate';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF;
  END;
  RESET ROLE;
  PERFORM set_config('request.jwt.claim.sub', t.own::text, true);
  SET LOCAL ROLE authenticated;
  v := public.owner_set_refusal_arrival_gate(true, 'fixture owner');
  RESET ROLE;
  IF v->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION '%', v; END IF;
END;
$f$;
$flag$, 'only an owner can switch the hold gate on');

-- ── the arrival check: a payment guard, in both directions ───────────────
SELECT is(public._refusal_fee_at_door((SELECT d1 FROM _t912), (SELECT r_paid FROM _t912)) ->> 'at_door',
  'true', 'a fresh fix at the dropoff point is the door');
SELECT lives_ok($t$
DO $f$ BEGIN
  UPDATE public.driver_locations SET updated_at = now() - interval '10 minutes' WHERE driver_id = (SELECT d1 FROM _t912);
END $f$;
$t$, 'the fix goes stale');
SELECT is(public._refusal_fee_at_door((SELECT d1 FROM _t912), (SELECT r_paid FROM _t912)) ->> 'at_door',
  'false', 'a stale fix holds the fee instead of paying it');
-- The gate in front of the payment, through the real door: the switch is on and
-- the fix is stale, so the report must record the refusal, hold the fee and reach
-- no payment at all. Nothing is paid that would then have to be taken back.
SELECT lives_ok($held$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o_invalid, 'held arrival fixture', 'not_wanted', false);
  RESET ROLE;
  IF v ->> 'ok' IS DISTINCT FROM 'true'
     OR v ->> 'captain_fee_held' IS DISTINCT FROM 'true'
     OR v ->> 'captain_amount' IS NOT NULL
     OR NOT EXISTS (SELECT 1 FROM public.delivery_incidents
                     WHERE id = (v ->> 'incident_id')::uuid
                       AND refusal_fee_held AND refusal_reason_code = 'not_wanted')
     OR EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = t.o_invalid) THEN
    RAISE EXCEPTION 'stale arrival paid the fee or did not hold it: %', v;
  END IF;
END;
$f$;
$held$, 'the gate holds the fee on a stale fix: the refusal is recorded, the reason is stamped, no earnings are posted');
SELECT is((SELECT refusal_fee_collection FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_invalid AND i.kind = 'customer_refused'),
  'not_collected', 'a held fee carries the collection answer the captain gave, which is the state an admin works');
SELECT lives_ok($t$
DO $f$ BEGIN
  UPDATE public.driver_locations SET latitude = 30.15, updated_at = now() WHERE driver_id = (SELECT d1 FROM _t912);
END $f$;
$t$, 'the fix is five kilometres away');
SELECT is(public._refusal_fee_at_door((SELECT d1 FROM _t912), (SELECT r_paid FROM _t912)) ->> 'at_door',
  'false', 'a fix far from the door holds the fee instead of paying it');
SELECT lives_ok($t$
DO $f$ BEGIN
  DELETE FROM public.driver_locations WHERE driver_id = (SELECT d1 FROM _t912);
END $f$;
$t$, 'the fix disappears entirely');
SELECT is(public._refusal_fee_at_door((SELECT d1 FROM _t912), (SELECT r_paid FROM _t912)) ->> 'at_door',
  'false', 'no fix at all is never read as a pass');

-- Held, and the captain says he took the fee in cash. The held path used to
-- drop that answer: the incident stayed 'unrecorded', the customer got a
-- not_wanted debt for cash in the captain's hand, and release paid the full
-- fee on top. The answer is recorded on the incident even though the
-- earning is held, so no debt is created and the release prices the
-- collected case the way the boolean route does.
CREATE TEMP TABLE zz1398_heldcash AS SELECT gen_random_uuid() AS oid, gen_random_uuid() AS ride;
GRANT SELECT ON zz1398_heldcash TO anon, authenticated;
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT h.oid,t.oth,t.m1,t.d1,'delivering',10,15,25,'pending' FROM zz1398_heldcash h CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT h.ride,t.d1,h.oid,'inTrip',30,31,30.1,31.1 FROM zz1398_heldcash h CROSS JOIN _t912 t;
SELECT lives_ok($t$
DO $f$
DECLARE t _t912%ROWTYPE; h zz1398_heldcash%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912; SELECT * INTO h FROM zz1398_heldcash;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(h.oid, 'held and collected', 'not_wanted', true);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' OR v ->> 'captain_fee_held' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the held collected report did not record as held: %', v;
  END IF;
END
$f$;
$t$, 'a held report whose captain collected the fee records as held');
SELECT is((SELECT i.refusal_fee_collection FROM public.delivery_incidents i, zz1398_heldcash h
            WHERE i.order_id = h.oid AND i.kind = 'customer_refused'),
  'collected', 'and the collection answer is on the incident, not dropped by the hold');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, zz1398_heldcash h
            WHERE d.order_id = h.oid),
  0::bigint, 'so the customer owes no debt for a fee already in the captain''s hand');
SELECT is((SELECT count(*) FROM public.driver_earnings e, zz1398_heldcash h
            WHERE e.order_id = h.oid),
  0::bigint, 'and nothing is paid while the fee is held');
CREATE TEMP TABLE zz1398_heldcash_inc AS
SELECT i.id FROM public.delivery_incidents i, zz1398_heldcash h WHERE i.order_id = h.oid;
GRANT SELECT ON zz1398_heldcash_inc TO authenticated;
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT set_config('role', 'authenticated', true);
SELECT is(public.admin_release_held_refusal_fee(
            (SELECT id FROM zz1398_heldcash_inc)) ->> 'ok',
  'true', 'the finance admin releases the held collected fee');
SELECT set_config('role', 'postgres', true);
SELECT is((SELECT e.type FROM public.driver_earnings e, zz1398_heldcash h
            WHERE e.order_id = h.oid),
  'refusal_fee', 'the release books the collected path''s earning type, not a second full fee');
SELECT is((SELECT e.amount FROM public.driver_earnings e, zz1398_heldcash h
            WHERE e.order_id = h.oid),
  15 - public.calculate_commission(15,
    public._resolve_commission_rate('driver', (SELECT d1 FROM _t912),
      public._driver_region((SELECT d1 FROM _t912)))),
  'at the net amount that path books: the fee less the platform commission');
SELECT is((SELECT count(*) FROM public.platform_commissions pc, zz1398_heldcash h
            WHERE pc.reference_type = 'order_driver' AND pc.reference_id = h.oid),
  1::bigint, 'and the platform commission row the collected path writes');
SELECT is((SELECT i.refusal_fee_held FROM public.delivery_incidents i, zz1398_heldcash h
            WHERE i.order_id = h.oid AND i.kind = 'customer_refused'),
  false, 'and the hold clears once the collected case is priced');

-- The held fee on o_invalid is released through the admin door, and the
-- captain's repeat tap afterwards must read paid: 1386's flags read only
-- the collection record, which stays 'unrecorded' (nobody answered at the
-- door), so 1398's splice teaches the repeat answer to read the ledger.
-- The incident id is captured before the role switch: authenticated holds no
-- SELECT on delivery_incidents, so reading it inside the assertion below dies
-- with permission denied instead of testing the release door.
CREATE TEMP TABLE zz1398_held_inc AS
SELECT i.id FROM public.delivery_incidents i, _t912 t WHERE i.order_id = t.o_invalid;
GRANT SELECT ON zz1398_held_inc TO authenticated;
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT set_config('role', 'authenticated', true);
SELECT is(public.admin_release_held_refusal_fee(
            (SELECT id FROM zz1398_held_inc)) ->> 'ok',
  'true', 'the finance admin releases the held fee');
SELECT set_config('role', 'postgres', true);
SELECT is((SELECT e.amount FROM public.driver_earnings e, _t912 t WHERE e.order_id = t.o_invalid),
  15::numeric, 'the release posts the full fee as the captain''s earning');
SELECT lives_ok($rep$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o_invalid, 'repeat tap');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'ALREADY_REPORTED'
     OR v ->> 'captain_fee_paid' IS DISTINCT FROM 'true'
     OR v ->> 'captain_fee_held' IS DISTINCT FROM 'false' THEN
    RAISE EXCEPTION 'a released fee does not read as paid on the repeat tap: %', v;
  END IF;
END;
$f$;
$rep$, 'after release, the repeat tap answers paid, not held');

-- The same repeat tap through the four-argument route, gate still on and
-- still no fix: the wrapper re-evaluates the gate, but a duplicate answer
-- sets no hold. Re-flagging a paid fee held sent the release door into the
-- earnings unique index as a raw error.
SELECT lives_ok($rep4$
DO $f$
DECLARE t _t912%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(t.o_invalid, 'repeat tap through the wrapper', 'not_wanted', false);
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'ALREADY_REPORTED' THEN
    RAISE EXCEPTION 'the wrapper repeat tap did not answer duplicate: %', v;
  END IF;
  IF EXISTS (SELECT 1 FROM public.delivery_incidents
              WHERE order_id = t.o_invalid AND refusal_fee_held) THEN
    RAISE EXCEPTION 'a duplicate answer re-flagged a paid fee held';
  END IF;
  IF (SELECT count(*) FROM public.driver_earnings WHERE order_id = t.o_invalid) <> 1 THEN
    RAISE EXCEPTION 'the repeat tap moved the captain''s earnings';
  END IF;
END;
$f$;
$rep4$, 'a duplicate answer through the wrapper does not re-flag a paid fee held');

-- ──────────── a second apply of 1398 is a no-op, not a refusal ─────────────
-- The chain applies each file once, so the two guards that accept the post-apply
-- state - the splice pins - have never been exercised on
-- a database that already carries this file. This section applies 1398 again, in
-- this transaction, and measures the result. ON_ERROR_STOP is on, so a refusal
-- aborts the file with the migration's own message instead of being summarised here.
-- The measurement is taken before the second apply and compared after it, the way
-- 1243_reapply_is_a_noop_test.sql does it: no hash is pinned in this file, because a
-- pinned hash proves the pin agrees with itself. What is asserted is that the body
-- did not move and that no row did.
-- RESET ROLE first: earlier sections borrow a role through set_config, and the
-- migration's DDL must run as the owner or it fails on a privilege error that would
-- read as the re-apply being refused.
-- The chain does not end at this file: 1401 widened _order_refund_credited past
-- the body this file leaves (P1, 682/af5c97a0) to P2 (1054/81d39449), and this
-- file's guard accepts only its pre-image or P1, so a bare second apply on the
-- chain's end state is refused by name - correctly, because that state is not
-- this file's to patch. What is asserted here is that a second apply is a no-op
-- on this file's own post-state, so 1401 is rolled back first (its rollback
-- reads P2 and restores P1) and re-applied after the assertions below: the
-- chain is restored in numeric order, 1398 then 1401, before the sections
-- that read the widened helper.
RESET ROLE;
\i supabase/rollback/1401_order_refund_credited_counts_remainders_rollback.sql
CREATE TEMP TABLE _reapply_before AS
SELECT (SELECT md5(prosrc) FROM pg_proc
         WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure) AS body_md5,
       (SELECT length(prosrc) FROM pg_proc
         WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure) AS body_len,
       pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure) AS lock_def,
       pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure) AS legacy_def,
       pg_get_functiondef('public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure) AS reason_def,
       (SELECT count(*) FROM public.customer_delivery_debts) AS debts,
       (SELECT count(*) FROM public.merchant_commission_ledger) AS ledger,
       (SELECT count(*) FROM public.platform_borne_refusal_costs) AS costs,
       (SELECT count(*) FROM public.driver_earnings) AS earnings;

\i supabase/migrations/1398_refusal_debt_and_reversal.sql

SELECT is((SELECT md5(prosrc) FROM pg_proc
            WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure),
  (SELECT body_md5 FROM _reapply_before),
  'a second apply leaves _mwallet_post byte for byte: the pin accepted its own post-image and the replace wrote the same text');
SELECT is((SELECT length(prosrc) FROM pg_proc
            WHERE oid = 'public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure),
  (SELECT body_len FROM _reapply_before),
  'a second apply leaves the length too, so the md5 above is not the only thing agreeing');
-- Four, not three: 1400 adds captain_report_customer_refused(uuid, text, text) - the
-- route that refuses a reason-only report because a reason cannot say who holds the fee.
-- It is a later file in this chain, so it is present here; a count of three
-- would assert a tree in which 1400 does not exist.
SELECT is((SELECT count(*) FROM pg_proc WHERE proname = 'captain_report_customer_refused'),
  4::bigint, 'a second apply leaves the four routes: 1338''s two, this file''s one, and 1400''s refusing one');
SELECT ok(pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure) = (SELECT lock_def FROM _reapply_before)
  AND pg_get_functiondef('public.captain_report_customer_refused(uuid,text)'::regprocedure) = (SELECT legacy_def FROM _reapply_before)
  AND pg_get_functiondef('public.captain_report_customer_refused(uuid,text,text,boolean)'::regprocedure) = (SELECT reason_def FROM _reapply_before),
  'reapply leaves the merchant lock and both refusal definitions unchanged');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts), (SELECT debts FROM _reapply_before),
  'a second apply creates no debt row');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger), (SELECT ledger FROM _reapply_before),
  'a second apply posts no ledger row');
SELECT is((SELECT count(*) FROM public.platform_borne_refusal_costs), (SELECT costs FROM _reapply_before),
  'a second apply records no platform cost');
SELECT is((SELECT count(*) FROM public.driver_earnings), (SELECT earnings FROM _reapply_before),
  'a second apply pays the captain nothing and takes nothing back');

-- Restore the chain in numeric order: 1401 widens the helper back to P2, the
-- state the partial-refund sections below were written against.
\i supabase/migrations/1401_order_refund_credited_counts_remainders.sql

-- 85/100 was already refunded on the canonical order UUID. Use the real
-- wallet writer to seed that credit, then report as the authenticated captain.
CREATE TEMP TABLE zz1398_partial AS SELECT gen_random_uuid() AS oid, gen_random_uuid() AS ride;
GRANT SELECT ON zz1398_partial TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT p.oid,t.cust,t.m1,t.d1,'delivering',85,15,100,'paid' FROM zz1398_partial p CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT p.ride,t.d1,p.oid,'inTrip',30,31,30.1,31.1 FROM zz1398_partial p CROSS JOIN _t912 t;
SELECT set_config('delwaqty.wallet_credit_internal','on',true);
SELECT public._wallet_credit(t.cust,85,'fixture original refund','refund',p.oid)
FROM zz1398_partial p CROSS JOIN _t912 t;
SELECT is(public._order_refund_credited((SELECT oid FROM zz1398_partial)),85::numeric,
  'fixture: 85 is already credited under the order UUID');
SELECT is((pg_temp.t912_report((SELECT oid FROM zz1398_partial),'partial refund fixture','wrong')->>'refunded')::numeric,
  15::numeric,'merchant fault credits exactly the 15 remainder');
SELECT is(public._order_refund_credited((SELECT oid FROM zz1398_partial)),100::numeric,
  'the lifetime refund cap sees the original 85 and the new 15');
SELECT is((SELECT w.amount FROM public.wallet_transactions w
            JOIN public._1398_refusal_refund_remainders r ON w.reference_id=r.id AND w.user_id=r.user_id
            JOIN zz1398_partial p ON p.oid=r.order_id
           WHERE w.type='credit' AND w.reference_type='refusal_refund_remainder'),15::numeric,
  'the 15 is in a real credit with a distinct, order-linked identity');
SELECT is((SELECT l.amount FROM public.merchant_commission_ledger l JOIN zz1398_partial p ON p.oid=l.order_id
  WHERE l.kind='refusal_delivery_fee'),-15::numeric,'the merchant is charged only with the full customer refund');
SELECT is((pg_temp.t912_report((SELECT oid FROM zz1398_partial),'repeat','wrong')->>'code'),
  'ALREADY_REPORTED','a retry does not write a second refund');
SELECT is(public._order_refund_credited((SELECT oid FROM zz1398_partial)),100::numeric,
  'a retry does not exceed the 100 lifetime cap');
SELECT is((SELECT payment_status FROM public.orders WHERE id=(SELECT oid FROM zz1398_partial)),
  'refunded','the order reflects the full lifetime refund');

SELECT throws_like($immutable$
  DELETE FROM public._1398_refusal_refund_remainders
   WHERE order_id=(SELECT oid FROM zz1398_partial);
$immutable$,'WALLET_LEDGER_GUARD:%','the order-to-remainder mapping is append-only like its wallet credit');

-- Each pre-existing row occupies the actual order/kind unique key. Keep
-- all three mismatches independent and show a matching active debit survives.
CREATE TEMP TABLE zz1398_conflict AS SELECT kind,gen_random_uuid() AS oid,gen_random_uuid() AS ride
FROM unnest(ARRAY['wrong_shop','wrong_amount','reversed','exact']) AS cases(kind);
GRANT SELECT ON zz1398_conflict TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT p.oid,t.cust,t.m1,t.d1,'delivering',85,15,100,'paid' FROM zz1398_conflict p CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT p.ride,t.d1,p.oid,'inTrip',30,31,30.1,31.1 FROM zz1398_conflict p CROSS JOIN _t912 t;
SELECT public._mwallet_post(CASE WHEN p.kind='wrong_shop' THEN t.m2 ELSE t.m1 END,
  'refusal_delivery_fee',CASE WHEN p.kind='wrong_amount' THEN -7 ELSE -15 END,p.oid,'fixture occupied key',NULL)
FROM zz1398_conflict p CROSS JOIN _t912 t;
SELECT public._mwallet_post(t.m1,'refusal_delivery_fee_reversal',15,p.oid,'fixture reversed key',NULL)
FROM zz1398_conflict p CROSS JOIN _t912 t WHERE p.kind='reversed';
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l JOIN zz1398_conflict p ON p.oid=l.order_id
            WHERE l.kind IN ('refusal_delivery_fee','refusal_delivery_fee_reversal')),
  5::bigint,'fixture: four named debit rows and the one reversal are on the ledger');
SELECT throws_like($wrong_shop$
  SELECT pg_temp.t912_report((SELECT oid FROM zz1398_conflict WHERE kind='wrong_shop'),'conflict','wrong');
$wrong_shop$,'REFUSAL_FEE_POST_FAILED:%','a different merchant is not an idempotent match');
SELECT throws_like($wrong_amount$
  SELECT pg_temp.t912_report((SELECT oid FROM zz1398_conflict WHERE kind='wrong_amount'),'conflict','wrong');
$wrong_amount$,'REFUSAL_FEE_POST_FAILED:%','a different fee amount is not an idempotent match');
SELECT throws_like($reversed$
  SELECT pg_temp.t912_report((SELECT oid FROM zz1398_conflict WHERE kind='reversed'),'conflict','wrong');
$reversed$,'REFUSAL_FEE_POST_FAILED:%','a reversed charge is not an idempotent match');
SELECT is((SELECT count(*) FROM zz1398_conflict p JOIN public.orders o ON o.id=p.oid
           WHERE p.kind<>'exact' AND o.status='delivering' AND o.payment_status='paid'
             AND public._order_refund_credited(p.oid)=0),3::bigint,
  'all three failed cancellations rolled back the customer credit and left the order open');
-- credited_total, not refunded: refunded is this call's top-up alone (the
-- cancellation path already returned the 85, so the top-up is 15 - the same
-- reading zz1398_partial asserts), and credited_total is the lifetime sum
SELECT is((pg_temp.t912_report((SELECT oid FROM zz1398_conflict WHERE kind='exact'),'matching','wrong')->>'credited_total')::numeric,
  100::numeric,'an exact unreversed debit allows the refund and cancellation');
SELECT is((SELECT l.amount FROM public.merchant_commission_ledger l JOIN zz1398_conflict p ON p.oid=l.order_id
          CROSS JOIN _t912 t WHERE p.kind='exact' AND l.merchant_id=t.m1 AND l.kind='refusal_delivery_fee'),
  -15::numeric,'the matching merchant keeps exactly one debit of 15');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.notifications n JOIN zz1398_conflict p ON n.data->>'order_id'=p.oid::text
                       WHERE n.data->>'event'='refusal_fee_charged'),
  'an exact-match no-op and refused conflicts do not send a new-charge notice');


-- ──────── the wrapper pays what the boolean route pays, and nothing else ────
-- The four-argument report is a wrapper: it asks why, it decides whether the
-- payment step is reached, and it hands every amount to 1338's boolean route.
-- This section proves that on two identical paid orders refused the same way, one
-- through each door: the earning type and the amount must be equal, because a
-- second opinion about money is the defect this file was re-cut to remove.
--
-- The switch is set directly here rather than through the owner function: this is
-- fixture setup, not a claim about who may switch it.
UPDATE public._1398_refusal_rollout SET arrival_gate_enabled = false WHERE id = 1;
CREATE TEMP TABLE zz1398_eq AS
SELECT gen_random_uuid() AS o4, gen_random_uuid() AS r4,
       gen_random_uuid() AS o3, gen_random_uuid() AS r3,
       gen_random_uuid() AS omf, gen_random_uuid() AS rmf;
-- The section below borrows the captain's role to call the boolean route as the app
-- would, and a borrowed role cannot read this session's temp table unless it is
-- granted, the way _t912 is granted at the top of the file. Without this the read is
-- a permission error, not a wrong number, and it aborts the file instead of failing
-- one assertion.
GRANT SELECT ON zz1398_eq TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT x.o4, t.cust, t.m1, t.d1, 'delivering', 85, 15, 100, 'paid' FROM zz1398_eq x CROSS JOIN _t912 t
UNION ALL SELECT x.o3, t.cust, t.m1, t.d1, 'delivering', 85, 15, 100, 'paid' FROM zz1398_eq x CROSS JOIN _t912 t
UNION ALL SELECT x.omf, t.cust, t.m1, t.d1, 'delivering', 85, 15, 100, 'paid' FROM zz1398_eq x CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT x.r4, t.d1, x.o4, 'inTrip', 30, 31, 30.1, 31.1 FROM zz1398_eq x CROSS JOIN _t912 t
UNION ALL SELECT x.r3, t.d1, x.o3, 'inTrip', 30, 31, 30.1, 31.1 FROM zz1398_eq x CROSS JOIN _t912 t
UNION ALL SELECT x.rmf, t.d1, x.omf, 'inTrip', 30, 31, 30.1, 31.1 FROM zz1398_eq x CROSS JOIN _t912 t;
INSERT INTO public.driver_locations(driver_id, latitude, longitude, updated_at)
SELECT t.d1, 30.1, 31.1, now() FROM _t912 t
ON CONFLICT (driver_id) DO UPDATE
  SET latitude = 30.1, longitude = 31.1, updated_at = now();

SELECT is((pg_temp.t912_report((SELECT o4 FROM zz1398_eq), 'equivalence four', 'not_wanted', false) ->> 'ok'),
  'true', 'the four-argument report answers the refusal');
SELECT is((SELECT i.refusal_fee_collection FROM public.delivery_incidents i, zz1398_eq x WHERE i.order_id = x.o4),
  'not_collected', 'and the boolean route recorded the collection answer it was given');

SELECT set_config('request.jwt.claim.sub', (SELECT cap_uid FROM _t912)::text, true);
SELECT set_config('role', 'authenticated', true);
CREATE TEMP TABLE zz1398_eq3 AS
SELECT public.captain_report_customer_refused((SELECT o3 FROM zz1398_eq), 'equivalence three', false) AS result;
SELECT set_config('role', 'postgres', true);

SELECT is((SELECT e.type FROM public.driver_earnings e, zz1398_eq x WHERE e.order_id = x.o4),
          (SELECT e.type FROM public.driver_earnings e, zz1398_eq x WHERE e.order_id = x.o3),
  'the wrapper and the boolean route earn the captain the same earning type');
SELECT is((SELECT e.amount FROM public.driver_earnings e, zz1398_eq x WHERE e.order_id = x.o4),
          (SELECT e.amount FROM public.driver_earnings e, zz1398_eq x WHERE e.order_id = x.o3),
  'and the same amount, so the wrapper adds no opinion about money');

-- The three end states of a merchant-fault refusal, through the composed path.
-- The order matters and it is the only order that works: the boolean route first,
-- because it cancels the order and refunds the part that keeps the fee; then the
-- reason is stamped; then the ceiling door tops the customer up to total_amount;
-- then the effects post the merchant's charge. Reversed, the effects guard refuses
-- to charge a merchant before the customer's refund reaches its ceiling.
SELECT is((pg_temp.t912_report((SELECT omf FROM zz1398_eq), 'equivalence merchant fault', 'wrong', false) ->> 'ok'),
  'true', 'a merchant-fault refusal through the wrapper answers');
SELECT is(public._order_refund_credited((SELECT omf FROM zz1398_eq)), 100::numeric,
  'the customer is made whole to total_amount, the delivery fee included');
SELECT is((SELECT l.amount FROM public.merchant_commission_ledger l, zz1398_eq x
            WHERE l.order_id = x.omf AND l.kind = 'refusal_delivery_fee'),
  -15::numeric, 'the merchant bears the delivery fee as one named charge');
SELECT is((SELECT e.amount FROM public.driver_earnings e, zz1398_eq x WHERE e.order_id = x.omf),
  15::numeric, 'the captain is paid the full fee on a merchant-fault refusal');

-- ── the fee the captain already took in cash is not owed, and not charged twice ──
-- The captain says at the door that he collected the fee. That mark is written on the
-- incident by the report route, and _refusal_reason_effects used to ignore it: the
-- customer got a debt for money already in the captain's hand, was blocked at
-- checkout, and the wallet collection could take it again. The third assertion is the
-- one that stops a fix from clearing the mark to make the first two pass.
SELECT is((pg_temp.t912_report((SELECT o_cash FROM _t912), 'مش عايزه', 'not_wanted', true) ->> 'ok'),
  'true', 'a not_wanted refusal the captain collected in cash is recorded');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, _t912 t
            WHERE d.order_id = t.o_cash),
  0::bigint, 'the customer owes nothing for a fee the captain says he already took');
SELECT set_config('request.jwt.claim.sub', (SELECT cust FROM _t912)::text, true);
SELECT is((SELECT count(*) FROM jsonb_array_elements(public.get_my_order_block() -> 'debts') e
            WHERE (e ->> 'order_id')::uuid = (SELECT o_cash FROM _t912)),
  0::bigint, 'and the checkout block names no debt for the order he already paid');
SELECT is((SELECT i.refusal_fee_collection FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_cash AND i.kind = 'customer_refused'),
  'collected', 'the collection answer the captain gave is still on the record');

-- ── a reason that arrives on a retry moves its money ──────────────────────
-- Report without a reason, then retry with one: the stamp fills the reason
-- in, and the retry must run the merchant-fault top-up and the reason
-- effects in the same call. Skipping them on the duplicate answer recorded
-- the reason and silently kept both the customer's top-up and the
-- merchant's charge.
CREATE TEMP TABLE zz1398_retry AS
SELECT gen_random_uuid() AS o_r1, gen_random_uuid() AS r_r1,
       gen_random_uuid() AS o_r2, gen_random_uuid() AS r_r2;
GRANT SELECT ON zz1398_retry TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT x.o_r1,t.cust,t.m1,t.d1,'delivering',85,15,100,'paid' FROM zz1398_retry x CROSS JOIN _t912 t
UNION ALL SELECT x.o_r2,t.cust,t.m1,t.d1,'delivering',10,15,25,'pending' FROM zz1398_retry x CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT x.r_r1,t.d1,x.o_r1,'inTrip',30,31,30.1,31.1 FROM zz1398_retry x CROSS JOIN _t912 t
UNION ALL SELECT x.r_r2,t.d1,x.o_r2,'inTrip',30,31,30.1,31.1 FROM zz1398_retry x CROSS JOIN _t912 t;
SELECT is((pg_temp.t912_report((SELECT o_r1 FROM zz1398_retry), 'لسه مش عارف', NULL) ->> 'ok'),
  'true', 'a paid refusal with no reason is recorded first');
SELECT is(public._order_refund_credited((SELECT o_r1 FROM zz1398_retry)), 85::numeric,
  'with no reason yet, the customer is refunded the goods only');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, zz1398_retry x
            WHERE l.order_id = x.o_r1 AND l.kind = 'refusal_delivery_fee'),
  0::bigint, 'and the merchant is charged nothing yet');
SELECT is((pg_temp.t912_report((SELECT o_r1 FROM zz1398_retry), 'طلع غلط', 'wrong') ->> 'ok'),
  'true', 'the retry that brings the reason is answered');
SELECT is(public._order_refund_credited((SELECT o_r1 FROM zz1398_retry)), 100::numeric,
  'and the retry tops the customer up to the whole order, fee included');
SELECT is((SELECT l.amount FROM public.merchant_commission_ledger l, zz1398_retry x
            WHERE l.order_id = x.o_r1 AND l.kind = 'refusal_delivery_fee'),
  -15::numeric, 'and charges the merchant the fee in the same call');
SELECT is((SELECT count(*) FROM public.driver_earnings e, zz1398_retry x
            WHERE e.order_id = x.o_r1 AND e.type = 'cancellation_compensation'),
  1::bigint, 'while the captain is still paid exactly once');
SELECT is((pg_temp.t912_report((SELECT o_r2 FROM zz1398_retry), 'لسه مش عارف', NULL) ->> 'ok'),
  'true', 'a cash refusal with no reason is recorded first');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, zz1398_retry x
            WHERE d.order_id = x.o_r2),
  0::bigint, 'with no reason yet, the customer owes nothing');
SELECT is((pg_temp.t912_report((SELECT o_r2 FROM zz1398_retry), 'مش عايزه', 'not_wanted') ->> 'ok'),
  'true', 'the retry that brings not_wanted is answered');
SELECT is((SELECT d.status || '/' || d.amount::text FROM public.customer_delivery_debts d, zz1398_retry x
            WHERE d.order_id = x.o_r2),
  'open/15.00', 'and the retry creates the debt the reason carries');

-- ── a rejected refusal stays rejected for the stamp's money ────────────────
-- Report without a reason, reject it as false, then retry with a reason:
-- the stamp used to fill the reason in on the rejected incident and run
-- its money - 'wrong' topped the customer up to the whole order and
-- charged the merchant, 'not_wanted' created the debt - on a claim an
-- admin had already judged false, with no door left to undo it (rejected
-- is terminal, the disputed list excludes it). The judgment now lives in
-- refusal_rejected_at, which ordinary resolution cannot wash away:
-- resolve flips the status to 'resolved' and overwrites resolution and
-- the resolver columns, but never the marker. So the retry stamps
-- nothing and moves nothing, before and after a wash, and the two
-- helpers refuse the row on their own read even when a reason is
-- written onto it by hand.
CREATE TEMP TABLE zz1398_rejretry AS
SELECT gen_random_uuid() AS o_j1, gen_random_uuid() AS r_j1,
       gen_random_uuid() AS o_j2, gen_random_uuid() AS r_j2,
       gen_random_uuid() AS o_j3, gen_random_uuid() AS r_j3;
GRANT SELECT ON zz1398_rejretry TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT x.o_j1,t.cust,t.m1,t.d1,'delivering',85,15,100,'paid' FROM zz1398_rejretry x CROSS JOIN _t912 t
UNION ALL SELECT x.o_j2,t.cust,t.m1,t.d1,'delivering',10,15,25,'pending' FROM zz1398_rejretry x CROSS JOIN _t912 t
UNION ALL SELECT x.o_j3,t.cust,t.m1,t.d1,'delivering',85,15,100,'paid' FROM zz1398_rejretry x CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT x.r_j1,t.d1,x.o_j1,'inTrip',30,31,30.1,31.1 FROM zz1398_rejretry x CROSS JOIN _t912 t
UNION ALL SELECT x.r_j2,t.d1,x.o_j2,'inTrip',30,31,30.1,31.1 FROM zz1398_rejretry x CROSS JOIN _t912 t
UNION ALL SELECT x.r_j3,t.d1,x.o_j3,'inTrip',30,31,30.1,31.1 FROM zz1398_rejretry x CROSS JOIN _t912 t;
SELECT is((pg_temp.t912_report((SELECT o_j1 FROM zz1398_rejretry), 'لسه مش عارف', NULL) ->> 'ok'),
  'true', 'a paid refusal with no reason is recorded, to be judged');
SELECT is(public._order_refund_credited((SELECT o_j1 FROM zz1398_rejretry)), 85::numeric,
  'with no reason yet, the customer is refunded the goods only');
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, zz1398_rejretry x WHERE i.order_id = x.o_j1),
            'الكابتن سلم الطلب فعلا') ->> 'ok',
  'true', 'the finance admin rejects the reason-less refusal as false');
SELECT is((SELECT i.status FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j1),
  'rejected', 'the incident records that the claim was rejected');
SELECT is((pg_temp.t912_report((SELECT o_j1 FROM zz1398_rejretry), 'طلع غلط', 'wrong') ->> 'ok'),
  'true', 'the captain''s retry with a reason is answered');
SELECT is(public._order_refund_credited((SELECT o_j1 FROM zz1398_rejretry)), 85::numeric,
  'but it tops nobody up: the claim was already judged false');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, zz1398_rejretry x
            WHERE l.order_id = x.o_j1 AND l.kind = 'refusal_delivery_fee'),
  0::bigint, 'and charges the merchant nothing');
SELECT ok((SELECT i.refusal_reason_code IS NULL FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j1),
  'and stamps no reason onto the rejected incident');
SELECT is((SELECT count(*) FROM public.driver_earnings e, zz1398_rejretry x
            WHERE e.order_id = x.o_j1 AND e.type = 'cancellation_compensation'),
  1::bigint, 'while the captain keeps the fee he was paid at the report');
SELECT ok((SELECT i.refusal_rejected_at IS NOT NULL FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j1),
  'and the judgment is marked on the row, where a status flip cannot wash it');

SELECT is((pg_temp.t912_report((SELECT o_j2 FROM zz1398_rejretry), 'لسه مش عارف', NULL) ->> 'ok'),
  'true', 'a cash refusal with no reason is recorded, to be judged');
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, zz1398_rejretry x WHERE i.order_id = x.o_j2),
            'العميل استلم الطلب') ->> 'ok',
  'true', 'the finance admin rejects that refusal too');
SELECT is((pg_temp.t912_report((SELECT o_j2 FROM zz1398_rejretry), 'مش عايزه', 'not_wanted') ->> 'ok'),
  'true', 'the retry that brings not_wanted is answered');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, zz1398_rejretry x
            WHERE d.order_id = x.o_j2),
  0::bigint, 'but it creates no debt on a claim judged false');
SELECT ok((SELECT i.refusal_reason_code IS NULL FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j2),
  'and stamps no reason onto that rejected incident either');

SELECT is((pg_temp.t912_report((SELECT o_j3 FROM zz1398_rejretry), 'لسه مش عارف', NULL) ->> 'ok'),
  'true', 'a third paid refusal with no reason is recorded');
SELECT set_config('request.jwt.claim.sub', (SELECT fin FROM _t912)::text, true);
SELECT is(public.admin_reject_customer_refusal(
            (SELECT i.id FROM public.delivery_incidents i, zz1398_rejretry x WHERE i.order_id = x.o_j3),
            'الطلب اتسلم والبلاغ غلط') ->> 'ok',
  'true', 'and rejected as false');
SELECT is(public.resolve_delivery_incident(
            (SELECT i.id FROM public.delivery_incidents i, zz1398_rejretry x WHERE i.order_id = x.o_j3),
            'dismissed') ->> 'ok',
  'true', 'ordinary resolution then closes the rejected incident');
SELECT is((SELECT i.status FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j3),
  'resolved', 'the status now reads resolved: the wash the baseline door performs');
SELECT ok((SELECT i.refusal_rejected_at IS NOT NULL FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j3),
  'but the rejection marker is still on the row');
SELECT is((pg_temp.t912_report((SELECT o_j3 FROM zz1398_rejretry), 'طلع غلط', 'wrong') ->> 'ok'),
  'true', 'the washed incident''s retry with a reason is answered');
SELECT is(public._order_refund_credited((SELECT o_j3 FROM zz1398_rejretry)), 85::numeric,
  'and still tops nobody up: terminality survived the status flip');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, zz1398_rejretry x
            WHERE l.order_id = x.o_j3 AND l.kind = 'refusal_delivery_fee'),
  0::bigint, 'and charges the merchant nothing after the wash');
SELECT ok((SELECT i.refusal_reason_code IS NULL FROM public.delivery_incidents i, zz1398_rejretry x
            WHERE i.order_id = x.o_j3),
  'and stamps no reason onto the washed incident');
SELECT lives_ok($t$
DO $f$
DECLARE x zz1398_rejretry%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO x FROM zz1398_rejretry;
  -- A reason written onto the washed row by any path that is not the
  -- wrapper's stamp: the helpers must refuse it on their own read, so
  -- the guard does not depend on the one caller that stamps.
  UPDATE public.delivery_incidents SET refusal_reason_code = 'wrong'
   WHERE order_id = x.o_j3 AND kind = 'customer_refused';
  PERFORM public._refusal_reason_effects(x.o_j3);
  v := public._merchant_fault_refund(x.o_j3);
  IF v ->> 'refusal_rejected' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the merchant-fault door did not refuse the rejected refusal by name: %', v;
  END IF;
  IF public._order_refund_credited(x.o_j3) <> 85 THEN
    RAISE EXCEPTION 'the helpers topped the customer up on a rejected refusal: %',
      public._order_refund_credited(x.o_j3);
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_commission_ledger l
              WHERE l.order_id = x.o_j3 AND l.kind = 'refusal_delivery_fee') THEN
    RAISE EXCEPTION 'the helpers charged the merchant on a rejected refusal';
  END IF;
END
$f$;
$t$, 'the helpers refuse the washed row on their own read, even with a reason written onto it');
SELECT is(public._order_refund_credited((SELECT o_j3 FROM zz1398_rejretry)), 85::numeric,
  'and the customer is still refunded the goods only after both helpers ran');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, zz1398_rejretry x
            WHERE l.order_id = x.o_j3 AND l.kind = 'refusal_delivery_fee'),
  0::bigint, 'and the merchant still bears no charge');

-- ── a confirmed transfer cancelled by the refusal still collected the fee ──
-- 528's cancel trigger moves a confirmed direct row to 'cancelled' on the
-- same order update that closes the refusal, keeping 'confirmed' only in
-- direct_payment_events. Reading only the live state created a debt for a
-- fee the shop had confirmed and refunds directly.
CREATE TEMP TABLE zz1398_c5 AS SELECT gen_random_uuid() AS oid, gen_random_uuid() AS ride;
GRANT SELECT ON zz1398_c5 TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT c.oid,t.cust,t.m1,t.d1,'delivering',10,15,25,'pending' FROM zz1398_c5 c CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT c.ride,t.d1,c.oid,'inTrip',30,31,30.1,31.1 FROM zz1398_c5 c CROSS JOIN _t912 t;
INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
SELECT c.oid, t.m1, 'instapay', 'fixture payee', 'confirmed' FROM zz1398_c5 c CROSS JOIN _t912 t;
SELECT is((pg_temp.t912_report((SELECT oid FROM zz1398_c5), 'مش عايزه', 'not_wanted', false) ->> 'ok'),
  'true', 'a not_wanted refusal on a confirmed-transfer order is recorded');
SELECT is((SELECT state FROM public.order_direct_payments d, zz1398_c5 c WHERE d.order_id = c.oid),
  'cancelled', 'the cancellation moved the confirmed row to cancelled, as 528 leaves it');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d, zz1398_c5 c
            WHERE d.order_id = c.oid),
  0::bigint, 'and no debt is created for a fee the shop confirmed');

-- ── the merchant charge reads the ceiling through the one helper ──────────
-- A pre-existing canonical refund credit whose user_id is NULL (the legacy
-- shape) reaches the ceiling in _order_refund_credited's reference-key sum.
-- The charge guard used to sum by wt.user_id alone, missed it, and failed
-- the whole cancellation closed on a customer who had been made whole.
CREATE TEMP TABLE zz1398_align AS SELECT gen_random_uuid() AS oid, gen_random_uuid() AS ride;
GRANT SELECT ON zz1398_align TO anon, authenticated;
SELECT pg_temp.t912_clear_debts();
INSERT INTO public.orders(id,user_id,merchant_id,driver_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT a.oid,t.cust,t.m1,t.d1,'delivering',85,15,100,'paid' FROM zz1398_align a CROSS JOIN _t912 t;
INSERT INTO public.rides(id,driver_id,order_id,status,pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
SELECT a.ride,t.d1,a.oid,'inTrip',30,31,30.1,31.1 FROM zz1398_align a CROSS JOIN _t912 t;
INSERT INTO public.wallet_transactions (wallet_id, user_id, type, amount, balance_after, reference_type, reference_id, description)
SELECT w.id, NULL, 'credit', 85, 0, 'refund', a.oid, 'legacy canonical refund credit'
  FROM zz1398_align a CROSS JOIN _t912 t JOIN public.wallets w ON w.user_id = t.cust;
SELECT is((pg_temp.t912_report((SELECT oid FROM zz1398_align), 'غلط', 'wrong') ->> 'ok'),
  'true', 'a merchant-fault refusal over a legacy NULL-user refund is recorded');
SELECT is(public._order_refund_credited((SELECT oid FROM zz1398_align)), 100::numeric,
  'the customer is made whole: the legacy 85 and the 15 remainder');
SELECT is((SELECT l.amount FROM public.merchant_commission_ledger l, zz1398_align a
            WHERE l.order_id = a.oid AND l.kind = 'refusal_delivery_fee'),
  -15::numeric, 'and the merchant charge posts instead of failing closed');

SELECT * FROM finish();
ROLLBACK;
