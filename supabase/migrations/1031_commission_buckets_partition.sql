-- 1031_commission_buckets_partition.sql
--
-- WHAT THIS IS
--   The revenue breakdown's numbers did not add up, and the reason was structural rather than
--   arithmetic: total_commission sums every platform_commissions row with status <> 'reversed'
--   (958:203), while commission_7pct and commission_3pct are computed by a different predicate
--   entirely. _commission_bucket_amount matched rows on pc.commission_rate = the rate configured for
--   CURRENT_DATE (958:404-416), with a fallback to 7 or 3 when no rule exists. Two predicates over the
--   same table are not a partition, and the consequence is worse than a mismatch: every rate change in
--   the product's history silently moves the affected rows out of both buckets while the total keeps
--   counting them, so a repricing hides historical commission on real figures. An owner reading his
--   own revenue sees a total his own breakdown cannot account for, and the rows that went missing are
--   the old ones.
--
-- WHAT REPLACES IT
--   The discriminator that makes a real partition was already in the data.
--   platform_commissions.reference_type carries a baseline CHECK (000_baseline:344) admitting exactly
--   order, order_driver, ride, service_booking and pos_sale, and the column is NOT NULL, so the five
--   values tile the table with nothing left over. The helper now buckets by that column instead of by
--   rate:
--
--     provider  order_driver, ride
--     merchant  order, pos_sale
--     service   service_booking
--
--   Same status filter and same created_at window as the total, so provider + merchant + service
--   equals total_commission exactly, by construction rather than by arithmetic that happens to agree.
--   A row priced at an override or historical rate now lands in the bucket its type says, which is the
--   failure that has actually been happening.
--
-- THE SAME DEFECT ON THE KPI SCREEN, FIXED HERE
--   platform_kpi_summary's own 'platform_commission' summed every row in the window with no status
--   filter at all, so that card counted commission that had been reversed while the breakdown's total
--   did not. Two screens on the same page disagreeing about the same money is the same defect as the
--   buckets: a number computed from a different predicate than the one it is supposed to agree with.
--   It now carries the same status <> 'reversed' filter. This is a deliberate change to a figure an
--   owner sees, it moves that figure down by the reversed amount, and it is called out here and in the
--   PR body so nobody discovers it as a surprise in a diff: a KPI card that counts undone money is not
--   a conservative reading, it is a wrong one.
--
-- WHY service_booking GETS ITS OWN FIELD RATHER THAN FOLDING INTO provider
--   Folding it would be a guess about who is owed the money. A service booking's commission belongs to
--   a service provider, whose account is a different account type, and nothing in the row says
--   otherwise. So the screens gain 'commission_service_booking' and the two old keys keep emitting, so
--   the app does not break. They keep their names, which are now historical: commission_7pct is the
--   provider bucket and commission_3pct is the merchant bucket, whatever rate the row was priced at.
--
--   The question that decided this: can a merchant account hold a service_booking commission row at
--   all? Answered from the write path, not from a guess: the only writer of reference_type =
--   'service_booking' is 000_baseline:18437-18447, and it writes service_providers.user_id. A merchant
--   cannot hold one. That would let the service rows be folded into merchant without double-counting -
--   but the five screens are platform-wide with no member filter (374:137/141, 383:30/34, 460:134/138,
--   547:44/48, 958:185/188), so every reference_type appears on them at once and the third line is
--   needed regardless of who can write what.
--
-- THE FOUR BODIES THIS FILE REPLACES, AND THE FORWARD CHANGE BEHIND THEM
--   _commission_bucket_amount, platform_kpi_summary, platform_revenue_breakdown and
--   platform_revenue_overview. Each is pinned below by md5(prosrc) and each is re-emitted whole.
--
--   On production today _commission_bucket_amount is the baseline body byte for byte - 771 characters,
--   md5 2f9f0e05f21e6f397640486820deafe8, from 000_baseline:1485. 958 re-emits it at 812 characters
--   (dd4b938c026ab32bf5c80c1816fe7f89), and this file re-emits it again from there. So the chain is
--   771 -> 812 -> this file: each step is a forward change written against the body before it, and none
--   of them discards a body that the applied history does not account for. This file therefore carries
--   no ACKNOWLEDGED-OVERWRITE declaration, and the reader who wonders why production's body is the
--   baseline's has the answer here rather than having to ask.
--
--   Because the guard pins 958's body, this file refuses to apply before 958 and names it. That is
--   correct: this is a change on top of 958, not a replacement of it.
--
-- WHAT CHANGES FOR A CALLER
--   The helper is stricter about its third argument: an unknown bucket name now raises instead of
--   quietly counting provider money. Before, anything that was not 'merchant' was treated as
--   'provider', which is the kind of default that makes a typo look like a number. The three callers
--   in the tree pass only 'provider', 'merchant' and now 'service'.
--
-- THE APP
--   Checked before writing this, because a key the app sums would have to ship in the same release: the
--   Flutter client reads only commission_3pct (lib/features/admin/domain/entities/platform_intelligence.dart:101
--   and :562) and never reads commission_7pct at all. No Dart code sums the two keys. So the two old
--   keys keep emitting unchanged in shape, and the third key is additive.
--
-- THE TEST THIS BREAKS ON PURPOSE
--   supabase/tests/958_revenue_view_commission_status_test.sql asserted the rate semantics: a settled
--   'order' row priced at 7 counted in commission_7pct. Under this file it counts in commission_3pct,
--   because it is a merchant row. That assertion is updated here rather than left to fail, and the
--   updated one asserts the property that matters: the buckets plus the service bucket equal the total.

-- the bucket helper: the rate predicate goes, the reference_type partition arrives
DO $guard__commission_bucket_amount$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public._commission_bucket_amount(timestamp with time zone, timestamp with time zone, text)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1031: public._commission_bucket_amount is missing';
  END IF;
  IF v_md5 <> 'dd4b938c026ab32bf5c80c1816fe7f89' THEN
    RAISE EXCEPTION '1031: public._commission_bucket_amount body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard__commission_bucket_amount$;
-- ─── preflight: what the partition rests on, before anything is replaced ─────────────────────
-- reference_type admitting exactly five kinds of money, and refusing to be null. Both live in the
-- baseline (000_baseline:122 and :344) and neither is written by this file, so the partition held by
-- inheritance: it stays true only while nobody drops or widens that constraint, and if someone does,
-- every assertion in the postcheck stays green while the buckets stop adding up to the total.
-- Asserted here, before the first replacement, so a database that has lost the constraint fails
-- before this file changes anything rather than after it has changed four bodies.
-- By shape, not by name: a constraint with the right name and the wrong columns is the same failure
-- as a dropped one, and only the definition tells you.
DO $reference_type_preflight$
DECLARE
  v_conname  text;
  v_def      text;
  v_values   text[];
  v_notnull  boolean;
  v_expected text[] := ARRAY['order', 'order_driver', 'pos_sale', 'ride', 'service_booking'];
BEGIN
  SELECT c.conname, pg_get_constraintdef(c.oid)
    INTO v_conname, v_def
    FROM pg_constraint c
   WHERE c.conrelid = 'public.platform_commissions'::regclass
     AND c.contype = 'c'
     AND pg_get_constraintdef(c.oid) ILIKE '%reference_type%';
  IF v_conname IS NULL THEN
    RAISE EXCEPTION '1031: platform_commissions carries no CHECK on reference_type - the partition by reference_type has nothing left to stand on';
  END IF;
  SELECT array_agg(DISTINCT m[1] ORDER BY m[1]) INTO v_values
    FROM regexp_matches(v_def, '''([^'']+)''', 'g') AS m;
  IF v_values IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION '1031: the CHECK on reference_type (%) admits %, not the five the partition assumes (%): %',
      v_conname, v_values, v_expected, v_def;
  END IF;
  SELECT a.attnotnull INTO v_notnull
    FROM pg_attribute a
   WHERE a.attrelid = 'public.platform_commissions'::regclass
     AND a.attname  = 'reference_type'
     AND NOT a.attisdropped;
  IF v_notnull IS NOT TRUE THEN
    RAISE EXCEPTION '1031: platform_commissions.reference_type is nullable - a commission row with no type falls into no bucket and out of the total: %', v_def;
  END IF;
END
$reference_type_preflight$;

CREATE OR REPLACE FUNCTION public._commission_bucket_amount(p_from timestamp with time zone, p_to timestamp with time zone, p_bucket text)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_types text[];
BEGIN
  v_types := CASE lower(COALESCE(p_bucket, ''))
               WHEN 'merchant' THEN ARRAY['order', 'pos_sale']
               WHEN 'provider' THEN ARRAY['order_driver', 'ride']
               WHEN 'service'  THEN ARRAY['service_booking']
               ELSE NULL
             END;
  IF v_types IS NULL THEN
    RAISE EXCEPTION 'unknown commission bucket %, expected provider, merchant or service', p_bucket;
  END IF;
  RETURN (SELECT COALESCE(SUM(pc.commission_amount), 0)
            FROM public.platform_commissions pc
           WHERE pc.reference_type = ANY(v_types)
             AND pc.status <> 'reversed'
             AND pc.created_at >= p_from
             AND pc.created_at <= p_to);
END;
$function$;
-- platform_kpi_summary: the service bucket joins the two keys, and its own platform_commission stops counting reversed money
DO $guard_platform_kpi_summary$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.platform_kpi_summary(timestamp with time zone, timestamp with time zone, uuid)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1031: public.platform_kpi_summary is missing';
  END IF;
  IF v_md5 <> '12650572b03b3fbc5d63505ef90504b7' THEN
    RAISE EXCEPTION '1031: public.platform_kpi_summary body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard_platform_kpi_summary$;
CREATE OR REPLACE FUNCTION public.platform_kpi_summary(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
  v_has_revenue boolean;
  v_now timestamptz := now();
  v_from timestamptz := COALESCE(p_from, '1970-01-01'::timestamptz);
  v_to   timestamptz := COALESCE(p_to, v_now);
  v_regions uuid[];
  v_result jsonb;
BEGIN
  v_member_id := auth.uid();
  IF v_member_id IS NULL THEN
    RETURN NULL;
  END IF;
  IF NOT has_permission('MEMBER_VIEW') THEN
    RETURN NULL;
  END IF;

  v_has_revenue := has_permission('PLATFORM_REVENUE');
  v_regions := public._kpi_effective_regions(p_region_id);

  SELECT jsonb_build_object(
    -- Members
    'total_users',         (SELECT count(*) FROM users u WHERE v_regions IS NULL OR public._user_in_regions(u.id, v_regions)),
    'customers',           (SELECT count(*) FROM users u WHERE u.user_type = 'customer' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'providers',           (SELECT count(*) FROM users u WHERE u.user_type = 'provider' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'delivery_users',      (SELECT count(*) FROM users u WHERE u.user_type = 'delivery' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'merchant_users',      (SELECT count(*) FROM users u WHERE u.user_type = 'merchant' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'driver_users',        (SELECT count(*) FROM users u WHERE u.user_type = 'driver' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'new_users_period',    (SELECT count(*) FROM users u WHERE u.created_at >= v_from AND u.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'pending_verification',(SELECT count(*) FROM users u WHERE u.verification_status = 'pending' AND u.user_type IN ('provider','delivery','merchant','driver') AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'verified_members',    (SELECT count(*) FROM users u WHERE u.verification_status = 'approved' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'rejected_members',    (SELECT count(*) FROM users u WHERE u.verification_status = 'rejected' AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'new_today',           (SELECT count(*) FROM users u WHERE u.created_at >= date_trunc('day', v_now) AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'new_this_week',       (SELECT count(*) FROM users u WHERE u.created_at >= date_trunc('week', v_now) AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),
    'new_this_month',      (SELECT count(*) FROM users u WHERE u.created_at >= date_trunc('month', v_now) AND (v_regions IS NULL OR public._user_in_regions(u.id, v_regions))),

    -- Drivers
    'total_drivers',       (SELECT count(*) FROM drivers d WHERE v_regions IS NULL OR public._user_in_regions(d.user_id, v_regions)),
    'online_drivers',      (SELECT count(*) FROM drivers d WHERE d.is_online = true AND (v_regions IS NULL OR public._user_in_regions(d.user_id, v_regions))),
    'verified_drivers',    (SELECT count(*) FROM drivers d WHERE d.is_verified = true AND (v_regions IS NULL OR public._user_in_regions(d.user_id, v_regions))),

    -- Merchants
    'total_merchants',     (SELECT count(*) FROM merchants m WHERE v_regions IS NULL OR public._merchant_region_id(m.id) = ANY(v_regions)),
    'active_merchants',    (SELECT count(*) FROM merchants m WHERE m.status = 'active' AND (v_regions IS NULL OR public._merchant_region_id(m.id) = ANY(v_regions))),
    'merchants_by_type',   (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('type', type, 'count', c)), '[]'::jsonb)
      FROM (SELECT m.type, count(*) as c FROM merchants m
            WHERE v_regions IS NULL OR public._merchant_region_id(m.id) = ANY(v_regions)
            GROUP BY m.type) sub
    ),

    -- Orders
    'total_orders',        (SELECT count(*) FROM orders o WHERE v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions)),
    'orders_today',        (SELECT count(*) FROM orders o WHERE o.created_at >= date_trunc('day', v_now) AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'orders_this_week',    (SELECT count(*) FROM orders o WHERE o.created_at >= date_trunc('week', v_now) AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'orders_this_month',   (SELECT count(*) FROM orders o WHERE o.created_at >= date_trunc('month', v_now) AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'completed_orders',    (SELECT count(*) FROM orders o WHERE o.status = 'delivered' AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'pending_orders',      (SELECT count(*) FROM orders o WHERE o.status = 'pending' AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'cancelled_orders',    (SELECT count(*) FROM orders o WHERE o.status = 'cancelled' AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),

    -- Rides & Deliveries
    'total_rides',         (SELECT count(*) FROM rides r WHERE r.service_type = 'ride' AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'completed_rides',     (SELECT count(*) FROM rides r WHERE r.service_type = 'ride' AND r.status = 'completed' AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'active_rides',        (SELECT count(*) FROM rides r WHERE r.service_type = 'ride' AND r.status IN ('searching','matched','arrived','inTrip') AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'total_deliveries',    (SELECT count(*) FROM rides r WHERE r.service_type != 'ride' AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'completed_deliveries',(SELECT count(*) FROM rides r WHERE r.service_type != 'ride' AND r.status = 'completed' AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'active_deliveries',   (SELECT count(*) FROM rides r WHERE r.service_type != 'ride' AND r.status IN ('searching','matched','arrived','inTrip') AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),

    -- Service Bookings (region via service address geocode)
    'total_service_bookings',  (SELECT count(*) FROM service_bookings sb WHERE v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions)),
    'completed_service_bookings',(SELECT count(*) FROM service_bookings sb WHERE sb.status = 'completed' AND (v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions))),

    -- Financial (conditional on permission)
    'total_gmv',           CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(o.total_amount), 0) FROM orders o WHERE o.status = 'delivered' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions)))
    ELSE 0 END,
    'ride_gmv',            CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(r.fare), 0) FROM rides r WHERE r.service_type = 'ride' AND r.status = 'completed' AND r.completed_at >= v_from AND r.completed_at <= v_to AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions)))
    ELSE 0 END,
    'delivery_gmv',        CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(r.fare), 0) FROM rides r WHERE r.service_type != 'ride' AND r.status = 'completed' AND r.completed_at >= v_from AND r.completed_at <= v_to AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions)))
    ELSE 0 END,
    'service_gmv',         CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(sb.final_price), 0) FROM service_bookings sb WHERE sb.status = 'completed' AND sb.completed_at >= v_from AND sb.completed_at <= v_to AND (v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions)))
    ELSE 0 END,
    'platform_commission', CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions)))
    ELSE 0 END,
    'driver_earnings_total',CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(de.amount), 0) FROM driver_earnings de WHERE de.created_at >= v_from AND de.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions((SELECT d.user_id FROM drivers d WHERE d.id = de.driver_id), v_regions)))
    ELSE 0 END,
    'total_wallet_liability',CASE WHEN v_has_revenue THEN
      (SELECT COALESCE(SUM(w.balance), 0) FROM wallets w WHERE v_regions IS NULL OR public._user_in_regions(w.user_id, v_regions))
    ELSE 0 END,
    -- Commission buckets cannot be region-split without redefining the
    -- bucket helper; scoped admins get 0 rather than platform-wide numbers.
    'commission_7pct',     CASE WHEN v_has_revenue AND v_regions IS NULL THEN
      public._commission_bucket_amount(v_from, v_to, 'provider')
    ELSE 0 END,
    'commission_3pct',     CASE WHEN v_has_revenue AND v_regions IS NULL THEN
      public._commission_bucket_amount(v_from, v_to, 'merchant')
    ELSE 0 END,
    'commission_service_booking', CASE WHEN v_has_revenue AND v_regions IS NULL THEN
      public._commission_bucket_amount(v_from, v_to, 'service')
    ELSE 0 END,

    -- Risk
    'open_complaints',     (SELECT count(*) FROM complaints c WHERE c.status NOT IN ('resolved','rejected','dismissed','closed') AND (v_regions IS NULL OR COALESCE(public._order_region(c.order_id), public._ride_region(c.ride_id), (SELECT urp.region_id FROM public.user_region_preferences urp WHERE urp.user_id = c.complainant_id LIMIT 1)) = ANY(v_regions))),
    'escalated_complaints', (SELECT count(*) FROM complaints c WHERE c.escalated_at IS NOT NULL AND c.status NOT IN ('resolved','rejected','dismissed','closed') AND (v_regions IS NULL OR COALESCE(public._order_region(c.order_id), public._ride_region(c.ride_id), (SELECT urp.region_id FROM public.user_region_preferences urp WHERE urp.user_id = c.complainant_id LIMIT 1)) = ANY(v_regions))),
    'active_sanctions',    (SELECT count(*) FROM sanctions s WHERE s.is_active = true AND (v_regions IS NULL OR public._user_in_regions(s.target_user_id, v_regions))),
    'pending_withdrawals', (SELECT count(*) FROM withdrawal_requests wr WHERE wr.status = 'pending' AND (v_regions IS NULL OR public._user_in_regions((SELECT d.user_id FROM drivers d WHERE d.id = wr.driver_id), v_regions))),
    'payment_failures',    (SELECT count(*) FROM payment_transactions pt WHERE pt.status = 'failed' AND pt.created_at >= v_from AND pt.created_at <= v_to AND (v_regions IS NULL OR public._order_region(pt.order_id) = ANY(v_regions))),

    -- Period
    'date_from', v_from
  ) || jsonb_build_object('date_to', v_to) INTO v_result;

  RETURN v_result;
END;
$function$;
-- platform_revenue_breakdown: the service bucket joins the two keys
DO $guard_platform_revenue_breakdown$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.platform_revenue_breakdown(timestamp with time zone, timestamp with time zone, uuid)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1031: public.platform_revenue_breakdown is missing';
  END IF;
  IF v_md5 <> '63def265f065e625458a497cd47a131c' THEN
    RAISE EXCEPTION '1031: public.platform_revenue_breakdown body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard_platform_revenue_breakdown$;
CREATE OR REPLACE FUNCTION public.platform_revenue_breakdown(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_region_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
  v_has_revenue boolean;
  v_now timestamptz := now();
  v_from timestamptz := COALESCE(p_from, '1970-01-01'::timestamptz);
  v_to   timestamptz := COALESCE(p_to, v_now);
  v_regions uuid[];
BEGIN
  v_member_id := auth.uid();
  IF v_member_id IS NULL OR NOT has_permission('MEMBER_VIEW') THEN
    RETURN NULL;
  END IF;
  v_has_revenue := has_permission('PLATFORM_REVENUE');
  IF NOT v_has_revenue THEN
    RETURN jsonb_build_object('error', 'insufficient_permissions');
  END IF;

  v_regions := public._kpi_effective_regions(p_region_id);

  RETURN jsonb_build_object(
    'orders_gmv',     (SELECT COALESCE(SUM(o.total_amount), 0) FROM orders o WHERE o.status = 'delivered' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'ride_gmv',       (SELECT COALESCE(SUM(r.fare), 0) FROM rides r WHERE r.service_type = 'ride' AND r.status = 'completed' AND r.completed_at >= v_from AND r.completed_at <= v_to AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'delivery_gmv',   (SELECT COALESCE(SUM(r.fare), 0) FROM rides r WHERE r.service_type != 'ride' AND r.status = 'completed' AND r.completed_at >= v_from AND r.completed_at <= v_to AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions))),
    'service_gmv',    (SELECT COALESCE(SUM(sb.final_price), 0) FROM service_bookings sb WHERE sb.status = 'completed' AND sb.completed_at >= v_from AND sb.completed_at <= v_to AND (v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions))),
    'total_gmv',      (SELECT COALESCE(SUM(o.total_amount), 0) FROM orders o WHERE o.status = 'delivered' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions)))
      + (SELECT COALESCE(SUM(r.fare), 0) FROM rides r WHERE r.status = 'completed' AND r.completed_at >= v_from AND r.completed_at <= v_to AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions)))
      + (SELECT COALESCE(SUM(sb.final_price), 0) FROM service_bookings sb WHERE sb.status = 'completed' AND sb.completed_at >= v_from AND sb.completed_at <= v_to AND (v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions))),
    'total_commission',     (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'fulfilled_commission', (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'settled' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'pending_commission',   (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'computed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    -- Buckets are not region-splittable without redefining the helper;
    -- scoped admins get 0 rather than platform-wide numbers.
    'commission_7pct',      CASE WHEN v_regions IS NULL THEN public._commission_bucket_amount(v_from, v_to, 'provider') ELSE 0 END,
    'commission_3pct',      CASE WHEN v_regions IS NULL THEN public._commission_bucket_amount(v_from, v_to, 'merchant') ELSE 0 END,
    'commission_service_booking', CASE WHEN v_regions IS NULL THEN public._commission_bucket_amount(v_from, v_to, 'service') ELSE 0 END,
    'provider_earnings',    (SELECT COALESCE(SUM(sb.final_price), 0) FROM service_bookings sb WHERE sb.status = 'completed' AND sb.completed_at >= v_from AND sb.completed_at <= v_to AND (v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions))),
    'driver_earnings',      (SELECT COALESCE(SUM(de.amount), 0) FROM driver_earnings de WHERE de.created_at >= v_from AND de.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions((SELECT d.user_id FROM drivers d WHERE d.id = de.driver_id), v_regions))),
    'refund_count',         (SELECT count(*) FROM orders o WHERE o.status = 'cancelled' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'financial_by_day', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('date', day, 'gmv', gmv, 'commission', 0)), '[]'::jsonb)
      FROM (
        SELECT date_trunc('day', o.created_at)::date as day, COALESCE(SUM(o.total_amount), 0) as gmv
        FROM orders o WHERE o.status = 'delivered' AND o.created_at >= v_from AND o.created_at <= v_to
          AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))
        GROUP BY day ORDER BY day
      ) sub
    ),
    'date_from', v_from,
    'date_to',   v_to
  );
END;
$function$;
-- platform_revenue_overview: same
DO $guard_platform_revenue_overview$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public.platform_revenue_overview(text, text, date, date)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '1031: public.platform_revenue_overview is missing';
  END IF;
  IF v_md5 <> '19009eb55a99affc2c43b8460e44dfa3' THEN
    RAISE EXCEPTION '1031: public.platform_revenue_overview body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard_platform_revenue_overview$;
CREATE OR REPLACE FUNCTION public.platform_revenue_overview(p_period text DEFAULT 'all'::text, p_service_category text DEFAULT NULL::text, p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_member_id uuid;
  v_has_revenue boolean;
  v_now timestamptz := now();
  v_from timestamptz;
  v_to   timestamptz;
  v_regions uuid[];
BEGIN
  v_member_id := auth.uid();
  IF v_member_id IS NULL OR NOT has_permission('MEMBER_VIEW') THEN
    RETURN NULL;
  END IF;
  v_has_revenue := has_permission('PLATFORM_REVENUE');
  IF NOT v_has_revenue THEN
    RETURN jsonb_build_object('error', 'insufficient_permissions');
  END IF;
  v_regions := public._kpi_effective_regions(NULL);

  v_to := v_now;
  v_from := CASE p_period
    WHEN 'today' THEN date_trunc('day', v_now)
    WHEN 'yesterday' THEN date_trunc('day', v_now) - interval '1 day'
    WHEN '7d' THEN v_now - interval '7 days'
    WHEN '30d' THEN v_now - interval '30 days'
    WHEN 'month' THEN date_trunc('month', v_now)
    WHEN 'last_month' THEN date_trunc('month', v_now) - interval '1 month'
    WHEN 'year' THEN date_trunc('year', v_now)
    WHEN 'custom' THEN COALESCE(p_from::timestamptz, '1970-01-01'::timestamptz)
    ELSE '1970-01-01'::timestamptz
  END;

  IF p_period = 'custom' AND p_to IS NOT NULL THEN
    v_to := p_to::timestamptz + interval '1 day';
  END IF;

  RETURN jsonb_build_object(
    'total_gmv',      (SELECT COALESCE(SUM(o.total_amount), 0) FROM orders o WHERE o.status = 'delivered' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions)))
      + (SELECT COALESCE(SUM(r.fare), 0) FROM rides r WHERE r.status = 'completed' AND r.completed_at >= v_from AND r.completed_at <= v_to AND (v_regions IS NULL OR COALESCE(public._merchant_region_id(r.merchant_id), public._point_region_id(r.pickup_latitude, r.pickup_longitude)) = ANY(v_regions)))
      + (SELECT COALESCE(SUM(sb.final_price), 0) FROM service_bookings sb WHERE sb.status = 'completed' AND sb.completed_at >= v_from AND sb.completed_at <= v_to AND (v_regions IS NULL OR public._point_region_id(sb.address_latitude, sb.address_longitude) = ANY(v_regions))),
    'total_commission',(SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    -- Buckets are not region-splittable; scoped admins get 0, not globals.
    'commission_7pct', CASE WHEN v_regions IS NULL THEN public._commission_bucket_amount(v_from, v_to, 'provider') ELSE 0 END,
    'commission_3pct', CASE WHEN v_regions IS NULL THEN public._commission_bucket_amount(v_from, v_to, 'merchant') ELSE 0 END,
    'commission_service_booking', CASE WHEN v_regions IS NULL THEN public._commission_bucket_amount(v_from, v_to, 'service') ELSE 0 END,
    'refund_count',    (SELECT count(*) FROM orders o WHERE o.status = 'cancelled' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'period',          p_period,
    'date_from',       v_from,
    'date_to',         v_to
  );
END;
$function$;
DO $postcheck$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc WHERE oid = 'public._commission_bucket_amount(timestamp with time zone, timestamp with time zone, text)'::regprocedure;
  IF v_md5 <> '48d15163294a84b8143371e7bc622c6e' THEN
    RAISE EXCEPTION '1031: the bucket helper is %, so the partition did not land as written', v_md5;
  END IF;
  IF (SELECT prosrc FROM pg_proc WHERE oid = 'public.platform_revenue_breakdown(timestamp with time zone, timestamp with time zone, uuid)'::regprocedure) NOT LIKE '%commission_service_booking%' THEN
    RAISE EXCEPTION '1031: platform_revenue_breakdown does not emit the service bucket';
  END IF;
  IF (SELECT prosrc FROM pg_proc WHERE oid = 'public.platform_revenue_overview(text, text, date, date)'::regprocedure) NOT LIKE '%commission_service_booking%' THEN
    RAISE EXCEPTION '1031: platform_revenue_overview does not emit the service bucket';
  END IF;
  IF (SELECT prosrc FROM pg_proc WHERE oid = 'public.platform_kpi_summary(timestamp with time zone, timestamp with time zone, uuid)'::regprocedure) NOT LIKE '%commission_service_booking%' THEN
    RAISE EXCEPTION '1031: platform_kpi_summary does not emit the service bucket';
  END IF;
  IF (SELECT prosrc FROM pg_proc WHERE oid = 'public.platform_kpi_summary(timestamp with time zone, timestamp with time zone, uuid)'::regprocedure) NOT LIKE '%pc.status <> ''reversed'' AND pc.created_at >= v_from%' THEN
    RAISE EXCEPTION '1031: platform_kpi_summary still counts reversed commission in platform_commission';
  END IF;
  RAISE NOTICE '1031: the commission buckets are a partition of the total by reference_type, and the three screens report the service bucket';
END
$postcheck$;

-- ─── the helper's guard, called rather than read ─────────────────────────────────────────────
-- The md5 in the postcheck above proves the body is the body this file wrote. This proves the body
-- still raises: a helper that returned 0 for an unknown bucket would pass every number in the test
-- file on the fixtures it uses, and the money would leave the screens silently. It runs after the
-- replacement, because before it there is no guard to call.
DO $bucket_guard_called$
BEGIN
  BEGIN
    PERFORM public._commission_bucket_amount('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, '1031_unknown_bucket_probe');
    RAISE EXCEPTION '1031: the bucket helper accepted an unknown bucket name instead of raising - money that is not provider, merchant or service would leave every screen silently';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM LIKE '1031:%' THEN
      RAISE;
    END IF;
    IF SQLERRM NOT LIKE 'unknown commission bucket%' THEN
      RAISE EXCEPTION '1031: the bucket helper raised on an unknown bucket, but not with its guard: %', SQLERRM;
    END IF;
  END;
  RAISE NOTICE '1031: the helper still refuses an unknown bucket';
END
$bucket_guard_called$;

