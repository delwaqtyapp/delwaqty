-- 1339: the collection path for the merchant's 20, and the refusal's own type.
--
-- Proves, in order: the outstanding index and the view exist; the view lists only
-- what is still owed, with the shop's name, and drops a row once it is settled;
-- the admin door refuses a caller who is not an admin, refuses an id that does not
-- exist and a row that is no longer outstanding, and on a real outstanding row it
-- returns INSURANCE_NOT_LIVE and leaves the row outstanding with nothing recorded
-- against it - the debit refuses, so nothing is marked collected by a path that
-- collected nothing; a door refusal whose fee was collected writes refusal_fee and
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
  r1 uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  p1 uuid := gen_random_uuid();  -- still owed
  p2 uuid := gen_random_uuid();  -- settled already
  v jsonb; v2 jsonb; amt numeric; ty text; bk text; st text; wd_before numeric; wd_after numeric;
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
           (o3, cu, m1, '1339 shop', dr, 'delivering', 'pending', 'cash', 100, 18, 118);
  INSERT INTO public.rides(id, rider_id, merchant_id, order_id, service_type, ride_type, status,
                           pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
                           driver_id, arrived_at, arrival_location_verified, arrival_distance_m,
                           accepted_distance_km)
    VALUES (r1, cu, m1, o1, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200),
           (r2, cu, m1, o3, 'food_delivery', 'motorcycle', 'inTrip',
            30.00000000, 31.00000000, 30.05000000, 31.05000000, dr, now(), true, 40.0, 1.200);

  -- ── 1. the way to find an outstanding penalty exists ──────────────────────
  ASSERT EXISTS (SELECT 1 FROM pg_indexes
                  WHERE schemaname = 'public'
                    AND indexname = 'merchant_penalties_outstanding_idx'),
    '1339: the outstanding index is missing, so an unpaid penalty is a row nobody can find';
  ASSERT to_regclass('public.merchant_penalties_outstanding') IS NOT NULL,
    '1339: the outstanding view is missing';

  -- ── 2. the view carries the shop and drops what is settled ────────────────
  INSERT INTO public.merchant_penalties(id, merchant_id, order_id, driver_id, kind, amount,
                                        captain_share, platform_share, reason)
    VALUES (p1, m1, o2, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture'),
           (p2, m1, o1, dr, 'cancel_after_captain_arrival', 20, 15, 5, '1339 fixture');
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
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.driver_dashboard_stats(dr);
  PERFORM set_config('role', 'none', true);
  ASSERT COALESCE((v->>'today_earnings')::numeric, 0) = 20.92,
    '1339: today''s earnings must include the refusal fee, got '||coalesce(v->>'today_earnings','null');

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
  ASSERT COALESCE((v2->>'today_earnings')::numeric, 0) = 38.92,
    '1339: today''s earnings must include both refusal branches (20.92 + 18), got '
    ||coalesce(v2->>'today_earnings','null');
  -- The platform-borne fee is the mirror image: he holds no cash for it, so
  -- it IS withdrawable (+18 exactly) and the day view must not mark it in hand.
  ASSERT public._driver_withdrawable_balance(dr) = wd_before + 18,
    '1339: the platform-borne fee must be withdrawable in full, balance is '
    ||public._driver_withdrawable_balance(dr)::text;
  ASSERT EXISTS (SELECT 1 FROM public.account_day_totals
                  WHERE account_type = 'captain' AND account_id = dr
                    AND kind = 'cancellation_compensation' AND NOT in_hand AND net = 18),
    '1339: account_day_totals must show the platform-borne fee as not in hand at 18';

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
