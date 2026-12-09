-- Test for 1292: the refusal reason code, and the merchant charge when the fault is his.
--
--   A  the column exists and only the four values are accepted; 'other' is refused
--      with INVALID_REASON and leaves no incident behind.
--   B  'short' records the reason on the incident and charges the merchant the
--      delivery fee on his commission ledger.
--   C  the captain is still paid exactly what 849 paid him before this file: one
--      cancellation_compensation row for the fee. This file does not touch that path.
--   D  'not_wanted' charges the merchant nothing.
--   E  what this file must NOT bring in: no customer debt table, no waiver table.
--   F  the door check: at the door the fee is paid at report time; away from it the
--      fee is held on the incident with its reason, and the reviewed release pays it.
--   F2 a second release pays nothing more, and does not re-set the hold.
--   F3 a caller without the financial permission is refused before any row is
--      written, and the same incident is releasable by a caller who has it.
--   G  the charge does not start the merchant lock clock, and real commission does.
--   H  1234's refund invariant on the three-argument door: it caps at what other doors already
--      credited, and a duplicate credit from _wallet_credit is not counted as a refund.
--
-- The fixture and the report helper are 1159's, unchanged: they drive the real path
-- (captain_report_customer_refused -> the finalizer -> the order row) rather than
-- inserting incidents by hand, because a test that inserts the fact stays green
-- through the exact bug it was written to catch.
--
-- Written, not yet run: there is no PostgreSQL server in this environment (the
-- bundled one has no postgis, so the chain cannot build). CI is the first execution.

BEGIN;
SELECT plan(44);

CREATE TEMP TABLE _t912 (cap_uid uuid, cust uuid, oth uuid, fin uuid, own uuid, mow uuid,
                         m1 uuid, m2 uuid, d1 uuid,
                         r_paid uuid, r_short uuid, r_paidshort uuid, r_wrong uuid,
                         r_damaged uuid, r_none uuid, r_invalid uuid, r_debt uuid,
                         r_reject uuid, r_mreject uuid, r_settle uuid,
                         o_paid uuid, o_short uuid, o_paidshort uuid, o_wrong uuid,
                         o_damaged uuid, o_none uuid, o_invalid uuid, o_debt uuid,
                         o_reject uuid, o_mreject uuid, o_settle uuid,
                         o_prior uuid, o_dupe uuid, r_prior uuid, r_dupe uuid);
GRANT SELECT ON _t912 TO anon, authenticated;
-- The fixture records which step died and why, in the test's own title: the CI log
-- cuts a failing line at about 120 characters and drops the died: diagnostic.
CREATE TEMP TABLE _t912_fxerr (step text, msg text);

DO $fx$
DECLARE v_grant jsonb; v_step text := 'declare'; v_reg uuid := gen_random_uuid(); cap uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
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
        o_prior uuid := gen_random_uuid(); o_dupe uuid := gen_random_uuid();
        r_prior uuid := gen_random_uuid(); r_dupe uuid := gen_random_uuid();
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
  -- Through the grant path, not around it. grant_financial_permission is the only
  -- way a real finance admin gets this permission, and it refuses any value that is
  -- not on its whitelist. A fixture that inserts the row directly passes while the
  -- app cannot grant the permission at all, which is exactly the defect this catches.
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_grant := public.grant_financial_permission(fin, 'reverse_captain_compensation');
  PERFORM set_config('role', 'postgres', true);
  IF coalesce((v_grant ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'grant_financial_permission refused reverse_captain_compensation: %', v_grant;
  END IF;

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
           (o_prior,    cu, m1, d1, 'delivering', 10, 15, 25, 'paid'),
           (o_dupe,     cu, m1, d1, 'delivering', 10, 15, 25, 'paid');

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
           (r_prior, d1, o_prior, 'inTrip', 30.0, 31.0, 30.1, 31.1),
           (r_dupe,  d1, o_dupe, 'inTrip', 30.0, 31.0, 30.1, 31.1);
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
    o_reject, o_mreject, o_settle,
    o_prior, o_dupe, r_prior, r_dupe);
EXCEPTION WHEN OTHERS THEN
  INSERT INTO _t912_fxerr VALUES (v_step, SQLSTATE || ' ' || SQLERRM);
END
$fx$;
SELECT ok(NOT EXISTS (SELECT 1 FROM _t912_fxerr),
  'fixture: ' || COALESCE((SELECT 'died at ' || step || ': ' || left(msg, 70) FROM _t912_fxerr LIMIT 1),
                          'captain, customer, two shops, owner, finance admin, eleven orders'));

-- The grant is the fact, not the fixture: a permission row inserted by hand would
-- prove the release works for an admin nobody can create.
SELECT is((SELECT count(*) FROM public.financial_permissions fp, _t912 t
            WHERE fp.user_id = t.fin
              AND fp.permission = 'reverse_captain_compensation'
              AND fp.granted_by = t.own
              AND fp.revoked_at IS NULL),
  1::bigint, 'the permission came from grant_financial_permission, granted by the owner');

-- a helper: report a refusal as the captain, with a reason when given
CREATE OR REPLACE FUNCTION pg_temp.t912_report(p_order uuid, p_note text, p_reason text)
RETURNS jsonb LANGUAGE plpgsql AS $fn$
DECLARE t _t912%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t912;
  PERFORM set_config('request.jwt.claim.sub', t.cap_uid::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(p_order, p_note, p_reason);
  PERFORM set_config('role', 'postgres', true);
  RETURN v;
END
$fn$;

-- ── 'not_wanted': the customer keeps paying the fee, and owes it if unpaid ──

-- ── A: the column and the four values ─────────────────────────────────────
SELECT ok(EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = 'public' AND table_name = 'delivery_incidents'
                     AND column_name = 'refusal_reason_code'),
  'delivery_incidents carries refusal_reason_code');
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint
                   WHERE conname = 'delivery_incidents_refusal_reason_code_check'),
  'the four-value check constraint is there');

SELECT is((pg_temp.t912_report((SELECT o_invalid FROM _t912), 'سبب مخترع', 'other') ->> 'code'),
  'INVALID_REASON', 'a reason outside the four is refused');
SELECT is((SELECT count(*) FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_invalid),
  0::bigint, 'the refused reason leaves no incident behind');

-- ── B: merchant fault records the reason and charges the merchant ─────────
SELECT is((pg_temp.t912_report((SELECT o_short FROM _t912), 'ناقص', 'short') ->> 'ok'),
  'true', 'a short delivery is recorded');
SELECT is((SELECT i.refusal_reason_code FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_short),
  'short', 'the incident carries the reason the captain gave');
SELECT is((SELECT l.kind || '/' || l.amount::text FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_short),
  'refusal_delivery_fee/-15.00', 'the merchant is charged the delivery fee on his own ledger');
-- The charge is money, so it is asserted where it lands and nowhere else: the kind
-- the constraint now allows, and the notification that tells him it happened.
SELECT ok(EXISTS (SELECT 1 FROM pg_constraint
                   WHERE conrelid = 'public.merchant_commission_ledger'::regclass
                     AND contype = 'c'
                     AND pg_get_constraintdef(oid) LIKE '%refusal_delivery_fee%'),
  'the ledger kind check allows the refusal fee');
-- The amount here is the same numeric the ledger row carries, at the scale the column has, so it
-- renders 15.00 and not 15: the assertion above already expects -15.00 from the same fee. The old
-- expectation here was '15', which is a formatting the code never produced; it read as a
-- non-deterministic failure and was neither non-deterministic nor a second row. A second row for
-- this user and order would raise "more than one row returned" out of the scalar subquery rather
-- than change the value, so this single assertion covers both the content and the row count.
SELECT is((SELECT n.type || '/' || (n.data ->> 'amount') || '/' || (n.data ->> 'refusal_reason_code')
             FROM public.notifications n, _t912 t
            WHERE n.user_id = t.mow AND n.data ->> 'order_id' = t.o_short::text),
  'merchant/15.00/short', 'the shop owner is told the order, the reason and the amount');

-- The returned flag must describe the ledger, not the attempt: it reads what
-- _mwallet_post returned, so a charge that did not happen cannot be reported as one.
SELECT is((pg_temp.t912_report((SELECT o_reject FROM _t912), 'ناقص', 'short') ->> 'merchant_charged'),
  'true', 'the report says the merchant was charged, and he was');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_reject AND l.kind = 'refusal_delivery_fee'),
  1::bigint, 'the row the flag promised is on the ledger');
SELECT is((pg_temp.t912_report((SELECT o_mreject FROM _t912), 'مش عايزه', 'not_wanted') ->> 'merchant_charged'),
  'false', 'the report claims no charge when nothing was charged');

-- ── C: the captain's pay is 849's, untouched by this file ────────────────
SELECT is((SELECT e.type || '/' || e.amount::text FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_short),
  'cancellation_compensation/15.00', 'the captain is paid the fee as one ledger row, as 849 does');

-- ── D: not the merchant's fault, no charge ───────────────────────────────
SELECT is((pg_temp.t912_report((SELECT o_paid FROM _t912), 'مش عايزه', 'not_wanted') ->> 'ok'),
  'true', 'a not_wanted refusal is recorded');
SELECT is((SELECT count(*) FROM public.merchant_commission_ledger l, _t912 t
            WHERE l.order_id = t.o_paid),
  0::bigint, 'the merchant is charged nothing when the customer simply did not want it');


-- ── F: the door check decides paid now or held for review ────────────────
-- o_short and o_paid were reported with the fixture's fix sitting on the dropoff
-- point, so they took the paid branch. Assert it, because a branch nobody asserts
-- is a branch nobody knows is entered.
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_paid AND e.type = 'cancellation_compensation'),
  1::bigint, 'at the door: the fee is paid at report time');

-- The captain reports the next one from a hundred kilometres away. Same driver,
-- fresh fix, so the hold is the distance and not the age.
UPDATE public.driver_locations
   SET latitude = 30.9, longitude = 31.9, updated_at = now()
 WHERE driver_id = (SELECT d1 FROM _t912);

SELECT is((pg_temp.t912_report((SELECT o_damaged FROM _t912), 'تالف', 'damaged') ->> 'captain_fee_held'),
  'true', 'away from the door: the fee is held, not paid');
SELECT is((SELECT i.refusal_fee_held::text FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_damaged),
  'true', 'the incident carries the hold for the reviewer');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_damaged),
  0::bigint, 'a held fee is not on the captain ledger yet');

-- and the hold has an exit: finance releases it, and the ledger moves
DO $rel$ DECLARE t _t912%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  -- the incident id is read before the role switch: authenticated holds no SELECT
  -- on delivery_incidents, so a subquery here kills the block before it reaches the
  -- function under test. The read is data, not authority: the call still runs as the
  -- caller, which is what the assertion is about.
  PERFORM set_config('role', 'postgres', true);
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o_damaged;
  PERFORM set_config('request.jwt.claim.sub', t.fin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('t912.release', v::text, true);
END $rel$;
SELECT is((current_setting('t912.release', true)::jsonb ->> 'code'),
  'OK', 'finance releases the held fee');
SELECT is((SELECT e.type || '/' || e.amount::text FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_damaged),
  'cancellation_compensation/15.00', 'the released fee lands on the captain ledger once');
SELECT is((SELECT i.refusal_fee_held::text FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_damaged),
  'false', 'the hold is cleared once it is paid');


-- ── F2: a second call pays nothing more ─────────────────────────────────
-- One release paying one row is not the same fact as a second release paying
-- nothing. The hold is the only thing that says "not paid yet", so assert the
-- refusal and the row count together.
DO $rel2$ DECLARE t _t912%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  -- the incident id is read before the role switch: authenticated holds no SELECT
  -- on delivery_incidents, so a subquery here kills the block before it reaches the
  -- function under test. The read is data, not authority: the call still runs as the
  -- caller, which is what the assertion is about.
  PERFORM set_config('role', 'postgres', true);
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o_damaged;
  PERFORM set_config('request.jwt.claim.sub', t.fin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('t912.rel2', v::text, true);
END $rel2$;
SELECT is((current_setting('t912.rel2', true)::jsonb ->> 'code'),
  'NOT_HELD', 'a second release refuses: the hold is already clear');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_damaged),
  1::bigint, 'a second release does not pay the fee again');
SELECT is((SELECT i.refusal_fee_held::text FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_damaged),
  'false', 'a second release does not re-set the hold');

-- ── F3: who may call it ─────────────────────────────────────────────────
-- A release anyone authenticated can reach is a way to move money with no
-- authority behind it, so the negative case is the assertion that matters.
SELECT is((pg_temp.t912_report((SELECT o_wrong FROM _t912), 'غلط', 'wrong') ->> 'captain_fee_held'),
  'true', 'a second held fee, for the permission check');

DO $rel3$ DECLARE t _t912%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  -- the incident id is read before the role switch: authenticated holds no SELECT
  -- on delivery_incidents, so a subquery here kills the block before it reaches the
  -- function under test. The read is data, not authority: the call still runs as the
  -- caller, which is what the assertion is about.
  PERFORM set_config('role', 'postgres', true);
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o_wrong;
  PERFORM set_config('request.jwt.claim.sub', t.cust::text, true);  -- the customer: no financial permission
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('t912.rel3', v::text, true);
END $rel3$;
SELECT is((current_setting('t912.rel3', true)::jsonb ->> 'code'),
  'FORBIDDEN', 'a caller without the financial permission is refused');
SELECT is((SELECT count(*) FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_wrong),
  0::bigint, 'the refused caller writes no ledger row');
SELECT is((SELECT i.refusal_fee_held::text FROM public.delivery_incidents i, _t912 t
            WHERE i.order_id = t.o_wrong),
  'true', 'the refused caller leaves the hold for someone with authority');

-- the same incident, the same call, by a caller who holds the permission: the
-- refusal was about authority, not about the fee
DO $rel4$ DECLARE t _t912%ROWTYPE; v jsonb; v_inc uuid;
BEGIN
  SELECT * INTO t FROM _t912;
  -- the incident id is read before the role switch: authenticated holds no SELECT
  -- on delivery_incidents, so a subquery here kills the block before it reaches the
  -- function under test. The read is data, not authority: the call still runs as the
  -- caller, which is what the assertion is about.
  PERFORM set_config('role', 'postgres', true);
  SELECT i.id INTO v_inc FROM public.delivery_incidents i WHERE i.order_id = t.o_wrong;
  PERFORM set_config('request.jwt.claim.sub', t.fin::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_release_held_refusal_fee(v_inc);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('t912.rel4', v::text, true);
END $rel4$;
SELECT is((current_setting('t912.rel4', true)::jsonb ->> 'code'),
  'OK', 'finance releases the fee the customer could not');
SELECT is((SELECT e.type || '/' || e.amount::text FROM public.driver_earnings e, _t912 t
            WHERE e.order_id = t.o_wrong),
  'cancellation_compensation/15.00', 'and it lands on the captain ledger once');


-- ── G: the fee must not start the shop's lock clock ──────────────────────
-- Three refusal fees are on m1's ledger by now and nothing else, so the raw balance
-- is negative and the commission-only balance is not.
SELECT is((SELECT a.grace_started_at IS NULL FROM public.merchant_commission_accounts a, _t912 t
            WHERE a.merchant_id = t.m1),
  true, 'a refusal fee does not start the merchant lock clock');

-- The same writer, with real commission debt, still starts it: the exclusion is
-- about the kind of money, not a disabled clock.
DO $clk$ BEGIN
  PERFORM public._mwallet_post((SELECT m1 FROM _t912), 'commission', -10,
                               (SELECT o_none FROM _t912), 'clock control', NULL);
END $clk$;
SELECT is((SELECT a.grace_started_at IS NOT NULL FROM public.merchant_commission_accounts a, _t912 t
            WHERE a.merchant_id = t.m1),
  true, 'real commission debt still starts it');

-- ── E: the models this file deliberately does not bring ──────────────────
SELECT ok(to_regclass('public.customer_delivery_debts') IS NULL,
  'no customer debt table: the fee is not a debt in this file');
SELECT ok(to_regclass('public.refusal_waivers') IS NULL,
  'no waiver table: the compensation model is not this file');
SELECT is((SELECT o.status || '/' || o.cancelled_by FROM public.orders o, _t912 t
            WHERE o.id = t.o_short),
  'cancelled/customer', 'the refusal closes the order the way it always did');

-- ── H: 1234's refund invariant, on the three-argument door ────────────────
-- This door is a sixth way to the same money, and 1234's postcheck names its five doors one by one,
-- so nothing watched this one. Both cases below are what the first version of this file shipped
-- broken: no case set up a prior refund, so a green run was consistent with both.
DO $$
DECLARE v_req uuid;
BEGIN
  -- A prior partial refund under the refund_request key. It does not collide with the wallet's
  -- uniqueness key (user, type, reference_id = the order), so without the cap this door credits the
  -- full ceiling on top of it and the customer ends up above the order total.
  INSERT INTO public.refund_requests(order_id, user_id, amount, reason_code, status, approved_amount)
  SELECT t.o_prior, t.cust, 10, 'missing_item', 'approved', 10 FROM _t912 t
  RETURNING id INTO v_req;
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  PERFORM public._wallet_credit(
    p_user_id := (SELECT cust FROM _t912), p_amount := 10,
    p_description := 'prior partial refund on this order',
    p_reference_type := 'refund_request', p_reference_id := v_req);
  PERFORM set_config('t912.prior_before',
    public._order_refund_credited((SELECT o_prior FROM _t912))::text, true);
  PERFORM set_config('t912.prior_res',
    pg_temp.t912_report((SELECT o_prior FROM _t912), 'ناقص', 'short')::text, true);

  -- The duplicate: this customer's wallet already holds a 'refund' credit for the order, which is
  -- the wallet's own uniqueness key. The door's wallet-row guard answers before _wallet_credit is
  -- ever called, so this case proves the guard: nothing is credited and the door reports 0 rather
  -- than the ceiling it did not credit. The duplicate check inside the door cannot fire behind that
  -- guard - same wallet, same type, same reference - so this case does not reach it.
  PERFORM public._wallet_credit(
    p_user_id := (SELECT cust FROM _t912), p_amount := 5,
    p_description := 'an earlier refund on this order',
    p_reference_type := 'refund', p_reference_id := (SELECT o_dupe FROM _t912));
  PERFORM set_config('t912.dupe_res',
    pg_temp.t912_report((SELECT o_dupe FROM _t912), 'ناقص', 'short')::text, true);
END $$;

SELECT is(current_setting('t912.prior_before')::numeric, 10::numeric,
  'fixture: the prior partial refund is on the ledger at 10 before the door runs');
SELECT is((current_setting('t912.prior_res')::jsonb ->> 'refunded')::numeric, 15::numeric,
  'over a prior 10 refund the three-argument door credits 15 of the 25 ceiling, never 25 again');
SELECT is(public._order_refund_credited((SELECT o_prior FROM _t912)), 25::numeric,
  'the credited total over the order stops at the ceiling');
SELECT is((SELECT o.payment_status FROM public.orders o, _t912 t WHERE o.id = t.o_prior), 'refunded',
  'the order is refunded once the cumulative reaches the ceiling');
SELECT is((current_setting('t912.dupe_res')::jsonb ->> 'refunded')::numeric, 0::numeric,
  'with a refund-keyed credit already on the order the door credits nothing and reports 0, not the ceiling it did not credit');
SELECT is((SELECT o.payment_status FROM public.orders o, _t912 t WHERE o.id = t.o_dupe), 'paid',
  'the order does not flip to refunded on a duplicate that credited nothing');

SELECT * FROM finish();
ROLLBACK;
