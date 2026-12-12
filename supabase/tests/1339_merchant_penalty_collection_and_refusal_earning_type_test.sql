-- 1339: the collection path for the merchant's 20, and the refusal's own type.
--
-- Proves, in order: the outstanding index and the view exist; the view lists only
-- what is still owed, with the shop's name, and drops a row once it is settled -
-- and it never lists a pending or disputed penalty, because an unacknowledged
-- claim (owner decision 2026-12-12 11:26 EET) is not yet a collectible debt;
-- the admin door refuses a caller who is not an admin, refuses an id that does not
-- exist and a row that is no longer outstanding (a pending row included), and on a
-- real outstanding row it returns INSURANCE_NOT_LIVE and leaves the row outstanding
-- with nothing recorded against it - the debit refuses, so nothing is marked
-- collected by a path that collected nothing; the admin review of a disputed
-- penalty refuses non-admins (the captain and the merchant included), refuses a
-- penalty that was never objected to, executes exactly once on accept (the
-- captain's 15 lands once, a repeat decision moves nothing), and on reject
-- records the decision and moves no money at all; a door refusal whose fee was collected writes refusal_fee and
-- not trip, and the row lands in the 'earnings' bucket; the captain's dashboard
-- counts that fee in today's earnings; the earnings summary reports it as
-- refusal_fees while trip_net and trip_count stay at zero; the collected fee
-- does NOT raise the withdrawable balance (the captain already holds the cash,
-- so withdrawing it again would pay him twice) and the day view marks it
-- in_hand, while the platform-borne fee is withdrawable and not in hand; and
-- the type check still rejects a type nobody defined.
--
-- Fixtures roll back.
BEGIN;

DO $$
DECLARE
  mo uuid := gen_random_uuid();  -- merchant owner
  du uuid := gen_random_uuid();  -- captain's user
  cu uuid := gen_random_uuid();  -- customer
  au uuid := gen_random_uuid();  -- admin, by the owner role
  dr uuid := gen_random_uuid();  -- captain
  m1 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid();  -- the door refusal
  o2 uuid := gen_random_uuid();  -- a penalty that is already settled
  o3 uuid := gen_random_uuid();  -- the refusal the platform pays for
  o4 uuid := gen_random_uuid();  -- a penalty still pending acknowledgement
  o5 uuid := gen_random_uuid();  -- a disputed penalty the admin accepts
  o6 uuid := gen_random_uuid();  -- a disputed penalty the admin rejects
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  r3 uuid := gen_random_uuid();
  r4 uuid := gen_random_uuid();
  r5 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();  -- still owed
  p2 uuid := gen_random_uuid();  -- settled already
  p3 uuid := gen_random_uuid();  -- pending_ack, never objected to
  p4 uuid := gen_random_uuid();  -- disputed, admin accepts
  p5 uuid := gen_random_uuid();  -- disputed, admin rejects
  v jsonb; v2 jsonb; amt numeric; ty text; bk text; st text; wd_before numeric; wd_after numeric; n integer;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[mo,du,cu,au]) x;
  -- The auth.users insert above fires on_auth_user_created (000_baseline:19451),
  -- so all four rows already exist as role 'customer' (475) before this runs and
  -- ON CONFLICT (id) DO NOTHING writes nothing - the CASE in it never lands. The
  -- admin is therefore promoted explicitly, the way 675/690/749's fixtures do it.
  -- Without that line au is a customer, the door refuses him as a non-admin, and
  -- this file proves nothing about NOT_FOUND: it would pass FORBIDDEN off as the
  -- answer to a question it never asked.
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid',
           CASE WHEN x = au THEN 'owner' ELSE 'customer' END,
           '1339 fixture', '+2010928'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[mo,du,cu,au]) x ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner', user_type = 'owner', verification_status = 'approved'
   WHERE id = au;
  INSERT INTO public.merchants(id, owner_user_id, name, status, is_open, delivery_fee, min_order,
                               latitude, longitude)
    VALUES (m1, mo, '1339 shop', 'active', true, 20, 20, 30.00000000, 31.00000000);
  INSERT INTO public.drivers(id, user_id, full_name, status, is_verified, is_active,
                             accepts_deliveries, service_types, max_delivery_distance_km,
                             max_weight_kg, current_latitude, current_longitude, location_updated_at)
    VALUES (dr, du, '1339 captain', 'approved', true, true, true, ARRAY['parcel']::text[],
            15, 20, 30.01000000, 31.01000000, now());
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, currency, effective_from, is_active)
    VALUES ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status,
                            payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, cu, m1, '1339 shop', dr, 'delivering', 'pending', 'cash', 100, 22.50, 122.50),
           (o2, cu, m1, '1339 shop', dr, 'delivering', 'pending', 'cash', 100, 20, 120),
           (o3, cu, m1, '1339 shop', dr, 'delivering', 'pending', 'cash', 100, 18, 118),
           (o4, cu, m1, '1339 shop', dr, 'cancelled',  'pending', 'cash', 100, 20, 120),
           (o5, cu, m1, '1339 shop', dr, 'cancelled',  'pending', 'cash', 100, 20, 120),
           (o6, cu, m1, '1339 shop', dr, 'cancelled',  'pending', 'cash', 100, 20, 120);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r2, cu, m1, o3, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r3, cu, m1, o4, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r4, cu, m1, o5, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400),
           (r5, cu, m1, o6, 'food_delivery', 'motorcycle', 'arrived',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 42.0, 1.400);

  -- ── 1. the way to find an outstanding penalty exists ──────────────────────
  ASSERT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_penalties_outstanding_idx'),
    '1339: the outstanding index is missing, so an unpaid penalty is a row nobody can find';
  ASSERT to_regclass('public.merchant_penalties_outstanding') IS NOT NULL,
    '1339: the outstanding view is missing';

  -- ── 2. the view carries the shop and drops what is settled ────────────────
  -- p1/p2 are executed penalties (the merchant acknowledged, or an admin
  -- accepted), so they carry executed_at; p3 is still pending and p4/p5 are
  -- disputed. Only executed-and-unpaid belongs in the collection queue.
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, ride_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason, state,
                                        executed_at, objected_at, objection_note)
    VALUES (p1, m1, o2, r1, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture', 'outstanding', now(), NULL, NULL),
           (p2, m1, o1, r1, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture', 'outstanding', now(), NULL, NULL),
           (p3, m1, o4, r3, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture', 'pending_ack', NULL, NULL, NULL),
           (p4, m1, o5, r4, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture', 'disputed', NULL, now(), 'captain never arrived'),
           (p5, m1, o6, r5, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture', 'disputed', NULL, now(), 'wrong shop');
  UPDATE public.merchant_penalties
     SET state = 'collected', collected_at = now(), collected_from = 'manual'
   WHERE id = p2;
  ASSERT (SELECT count(*) FROM public.merchant_penalties_outstanding) = 1,
    '1339: the outstanding view must list the one row still owed, got '
    ||(SELECT count(*) FROM public.merchant_penalties_outstanding)::text;
  ASSERT (SELECT merchant_name FROM public.merchant_penalties_outstanding) = '1339 shop',
    '1339: the view must carry the shop name, got '
    ||coalesce((SELECT merchant_name FROM public.merchant_penalties_outstanding), 'null');
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties_outstanding WHERE id = p2),
    '1339: a settled penalty must not sit in the outstanding queue';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties_outstanding WHERE id IN (p3, p4, p5)),
    '1339: a pending or disputed penalty is not a collectible debt and must not sit in the outstanding queue';
  -- the review queue is its own surface: both disputed rows, with the objection
  ASSERT (SELECT count(*) FROM public.merchant_penalties_pending_review) = 2,
    '1339: the pending-review view must list both disputed penalties, got '
    ||(SELECT count(*) FROM public.merchant_penalties_pending_review)::text;
  ASSERT (SELECT objection_note FROM public.merchant_penalties_pending_review WHERE id = p4) = 'captain never arrived',
    '1339: the review queue must carry the merchant objection for the admin';
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('disputed') a WHERE a.id IN (p4, p5);
  ASSERT n = 2, '1339: the admin list must show both disputed penalties, found '||n;
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('disputed') a WHERE a.id = p3;
  ASSERT n = 0, '1339: the disputed list must not carry the merely pending penalty';
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  SELECT count(*) INTO n FROM public.admin_list_merchant_penalties('disputed');
  PERFORM set_config('role', 'none', true);
  ASSERT n = 0, '1339: a captain must see nothing through the admin list, found '||n;

  -- ── 3. the door ───────────────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p1, 'captain tries to settle his own');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN', '1339: a captain must not reach the settlement door, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1339: a refused caller settled the penalty';

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(gen_random_uuid(), 'no such penalty');
  ASSERT (v->>'code') = 'NOT_FOUND', '1339: an unknown id must be NOT_FOUND, got '||v::text;
  v := public.admin_settle_merchant_penalty(p2, 'already settled');
  ASSERT (v->>'code') = 'NOT_OUTSTANDING', '1339: a settled penalty must be NOT_OUTSTANDING, got '||v::text;
  v := public.admin_settle_merchant_penalty(p1, 'collect it');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'INSURANCE_NOT_LIVE',
    '1339: the debit must refuse with INSURANCE_NOT_LIVE until insurance is live, got '||v::text;
  ASSERT (v->>'detail') LIKE 'INSURANCE_NOT_LIVE%',
    '1339: the refusal must name what is missing, got '||coalesce(v->>'detail','null');
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p1) = 'outstanding',
    '1339: a refused debit marked the penalty collected - the row would read as paid with no money moved';
  ASSERT (SELECT collected_by FROM public.merchant_penalties WHERE id = p1) IS NULL,
    '1339: a refused debit recorded a settler';
  -- a pending penalty cannot be collected: execution (acknowledgement or an
  -- admin accept) is what makes it a debt, and p3 has had neither
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_settle_merchant_penalty(p3, 'collect the pending one');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'NOT_OUTSTANDING',
    '1339: a pending penalty must refuse settlement as NOT_OUTSTANDING, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p3) = 'pending_ack',
    '1339: the settlement door moved a pending penalty';

  -- ── 3b. admin review of a disputed penalty: accept executes once ──────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p4, 'accept', 'captain decides his own claim');
  ASSERT (v->>'code') = 'FORBIDDEN', '1339: the captain must not decide his own claim, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.admin_decide_merchant_penalty(p4, 'reject', 'merchant decides his own objection');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'FORBIDDEN', '1339: the merchant must not decide his own objection, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p4) = 'disputed',
    '1339: a refused decider moved the disputed penalty';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o5),
    '1339: a refused decider credited the captain';

  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p3, 'accept', 'never objected to');
  ASSERT (v->>'code') = 'NOT_DISPUTED',
    '1339: an un-objected penalty is the merchant''s to acknowledge, not the admin''s to execute, got '||v::text;
  v := public.admin_decide_merchant_penalty(p4, 'maybe', 'not a decision');
  ASSERT (v->>'code') = 'INVALID_DECISION', '1339: a non-decision must be refused by name, got '||v::text;
  v := public.admin_decide_merchant_penalty(gen_random_uuid(), 'accept', 'no such penalty');
  ASSERT (v->>'code') = 'NOT_FOUND', '1339: an unknown id must be NOT_FOUND, got '||v::text;
  v := public.admin_decide_merchant_penalty(p4, 'accept', 'arrival fix and shop camera agree');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'EXECUTED',
    '1339: an admin accept must execute the penalty, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p4) = 'outstanding',
    '1339: an accepted penalty must become the collectible outstanding debt';
  ASSERT (SELECT decided_by FROM public.merchant_penalties WHERE id = p4) = au,
    '1339: the accept must record which admin decided';
  ASSERT (SELECT decision_note FROM public.merchant_penalties WHERE id = p4) = 'arrival fix and shop camera agree',
    '1339: the accept must record the admin''s reason';
  ASSERT (SELECT executed_at FROM public.merchant_penalties WHERE id = p4) IS NOT NULL,
    '1339: an accepted penalty must carry its execution stamp';
  SELECT amount INTO amt FROM public.driver_earnings
   WHERE order_id = o5 AND type = 'cancellation_compensation';
  ASSERT amt = 15, '1339: an admin accept must credit the captain 15, got '||coalesce(amt::text,'null');
  ASSERT EXISTS (SELECT 1 FROM public.merchant_penalties_outstanding WHERE id = p4),
    '1339: an accepted penalty must join the collection queue';

  -- a repeat decision is a no-op: the money moved once, at the accept
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p4, 'accept', 'again');
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'ALREADY_EXECUTED',
    '1339: a repeat accept must answer ALREADY_EXECUTED, got '||v::text;
  v := public.admin_decide_merchant_penalty(p4, 'reject', 'changed my mind');
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'ALREADY_EXECUTED',
    '1339: a reject after execution must not claw the credit back, got '||v::text;
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o5;
  ASSERT n = 1, '1339: the captain must hold exactly one credit for the accepted penalty, found '||n;

  -- ── 3c. admin reject: recorded, and no money moves ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p5, 'reject', 'the fix was spoofed; no trip was made');
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false) AND (v->>'code') = 'REJECTED',
    '1339: an admin reject must close the penalty as rejected, got '||v::text;
  ASSERT (SELECT state FROM public.merchant_penalties WHERE id = p5) = 'rejected',
    '1339: a rejected penalty must sit in rejected';
  ASSERT (SELECT decided_by FROM public.merchant_penalties WHERE id = p5) = au,
    '1339: the reject must record which admin decided';
  ASSERT (SELECT executed_at FROM public.merchant_penalties WHERE id = p5) IS NULL,
    '1339: a rejected penalty carries an execution stamp';
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o6),
    '1339: a rejected penalty credited the captain';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties_outstanding WHERE id = p5),
    '1339: a rejected penalty sits in the collection queue';
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchant_penalties_pending_review WHERE id = p5),
    '1339: a decided penalty still sits in the review queue';
  PERFORM set_config('request.jwt.claim.sub', au::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.admin_decide_merchant_penalty(p5, 'accept', 'reconsider');
  ASSERT (v->>'code') = 'ALREADY_DECIDED',
    '1339: a decided penalty must refuse a second decision, got '||v::text;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  v := public.merchant_ack_merchant_penalty(p5);
  PERFORM set_config('role', 'none', true);
  ASSERT (v->>'code') = 'NOT_PENDING',
    '1339: a rejected penalty must refuse a late acknowledgement, got '||v::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.driver_earnings WHERE order_id = o6),
    '1339: a late acknowledgement credited the captain on a rejected penalty';

  -- ── 4. a collected refusal is a refusal, not a trip ───────────────────────
  wd_before := public._driver_withdrawable_balance(dr);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o1, 'customer refused', true);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1339: the refusal must be accepted, got '||v::text;
  SELECT type, bucket, amount INTO ty, bk, amt FROM public.driver_earnings WHERE order_id = o1;
  ASSERT ty = 'refusal_fee',
    '1339: the collected refusal is booked as '||coalesce(ty,'null')||', not refusal_fee';
  ASSERT bk = 'earnings',
    '1339: refusal_fee landed in bucket '||coalesce(bk,'null')||', not earnings';
  -- 22.50 fee at 7% = 1.58 commission, so the captain's earning is 20.92
  ASSERT amt = 20.92, '1339: the captain earning must still be the fee less commission, got '||coalesce(amt::text,'null');

  -- ── 4b. cash in hand is not withdrawable a second time ────────────────────
  -- He holds the 22.50; the earning row is 20.92 and the 1.58 commission is a
  -- wallet debt. If the withdrawable balance rose by the earning, he could
  -- withdraw the same money on top of the cash. It must not move at all.
  wd_after := public._driver_withdrawable_balance(dr);
  ASSERT wd_after = wd_before,
    '1339: a collected refusal raised the withdrawable balance from '||wd_before::text
    ||' to '||wd_after::text||' - the captain holds the cash and could withdraw it again';
  ASSERT EXISTS (SELECT 1 FROM public.account_day_totals
                  WHERE account_type = 'captain' AND account_id = dr
                    AND kind = 'refusal_fee' AND in_hand AND net = 20.92),
    '1339: account_day_totals must mark the collected refusal_fee in_hand at 20.92';
  ASSERT NOT EXISTS (SELECT 1 FROM public.account_day_totals
                      WHERE account_type = 'captain' AND account_id = dr
                        AND kind = 'refusal_fee' AND NOT in_hand),
    '1339: account_day_totals shows a collected refusal_fee as not in hand';

  -- ── 5. the captain's dashboard counts the fee he was paid ─────────────────
  -- Today's total is the 20.92 refusal fee PLUS the 15 cancellation
  -- compensation section 3b credited him when the admin accepted p4: the
  -- dashboard counts both types (1339 widened its filter to exactly
  -- that), so 20.92 alone would be the number only if the accept had
  -- paid nobody. 15 + 20.92 = 35.92.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.driver_dashboard_stats(dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'today_earnings')::numeric, 0) = 35.92,
    '1339: today''s earnings must include the refusal fee and the accepted penalty (20.92 + 15), got '||coalesce(v->>'today_earnings','null');

  -- ── 6. the summary separates it from trips ────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.get_driver_earnings_summary(dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'trip_net')::numeric, 0) = 0,
    '1339: a refusal is still counted in trip_net, got '||coalesce(v->>'trip_net','null');
  ASSERT COALESCE((v->>'trip_count')::integer, 0) = 0,
    '1339: a refusal is still counted as a trip, got '||coalesce(v->>'trip_count','null');
  ASSERT COALESCE((v->>'refusal_fees')::numeric, 0) = 20.92,
    '1339: refusal_fees must report the fee he was paid, got '||coalesce(v->>'refusal_fees','null');
  ASSERT COALESCE((v->>'total')::numeric, 0) = 20.92,
    '1339: the total must still include the refusal fee, got '||coalesce(v->>'total','null');
  ASSERT COALESCE((v->>'count')::integer, 0) = 1,
    '1339: count must count the row that makes up the total, got '||coalesce(v->>'count','null');

  -- ── 7. the refusal the platform pays for also counts in today ─────────────
  -- The two branches must not land on different sides of the same screen: the
  -- platform-borne fee is money the captain was paid, and before 1339 it never
  -- appeared in his today total at all.
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.captain_report_customer_refused(o3, 'customer walked away', false);
  v2 := public.driver_dashboard_stats(dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'ok')::boolean, false), '1339: the platform-borne refusal must be accepted, got '||v::text;
  SELECT type INTO ty FROM public.driver_earnings WHERE order_id = o3;
  ASSERT ty = 'cancellation_compensation',
    '1339: the platform-borne refusal must still book cancellation_compensation, got '||coalesce(ty,'null');
  ASSERT COALESCE((v2->>'today_earnings')::numeric, 0) = 53.92,
    '1339: today''s earnings must include both refusal branches and the accepted penalty (20.92 + 18 + 15), got '
    ||coalesce(v2->>'today_earnings','null');
  -- The platform-borne fee is the mirror image: he holds no cash for it, so
  -- it IS withdrawable (+18 exactly) and the day view must not mark it in hand.
  -- The day view groups by kind, so its cancellation_compensation line is
  -- the day's two credits together: the 15 from the accepted penalty (3b)
  -- and this 18 - net 33, neither in hand.
  ASSERT public._driver_withdrawable_balance(dr) = wd_before + 18,
    '1339: the platform-borne fee must be withdrawable in full, balance is '
    ||public._driver_withdrawable_balance(dr)::text;
  ASSERT EXISTS (SELECT 1 FROM public.account_day_totals
                  WHERE account_type = 'captain' AND account_id = dr
                    AND kind = 'cancellation_compensation' AND NOT in_hand AND net = 33),
    '1339: account_day_totals must show the day''s cancellation compensation (15 + 18) as not in hand at 33';

  -- ── 8. the constraint still refuses a type nobody defined ─────────────────
  BEGIN
    INSERT INTO public.driver_earnings(driver_id, order_id, type, amount)
      VALUES (dr, o2, 'made_up', 1);
    RAISE EXCEPTION '1339: driver_earnings accepted a type nobody defined';
  EXCEPTION WHEN check_violation THEN
    NULL;
  END;

  RAISE NOTICE '1339 test: all assertions passed';
END $$;

ROLLBACK;
