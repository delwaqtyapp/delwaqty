-- 958: the revenue views stop counting reversed commission as revenue, and stop
-- filtering two lines on status values that never existed.
--
-- THREE DEFECTS, ONE FAMILY, all in how the platform's own revenue is read:
--
-- 1. total_commission summed every platform_commissions row regardless of status
--    (383:169, 383:239). 'reversed' rows were counted as revenue.
-- 2. fulfilled_commission filtered status = 'fulfilled' and pending_commission
--    filtered status = 'pending' (383:170-171). platform_commissions_status_check
--    has admitted only computed/settled/reversed since baseline:346 and has never
--    been altered, so both lines matched nothing and have read 0 whenever the
--    view ran. After this migration fulfilled_commission reports 'settled' and
--    pending_commission reports 'computed', which is what 488 already does in
--    platform_commission_summary.
-- 3. platform_commission_summary's commission_by_rate carried no status filter
--    (488:37-40), so the by-rate breakdown disagreed with the total on the same
--    payload by exactly the reversed rows.
--
-- WHAT 'reversed' MEANS, because a status filter alone does not say it. Every
-- writer of platform_commissions.status = 'reversed' reverses a POS sale:
-- pos_void_sale / _pos_void_core (000_baseline:14837, 361:2601, 365:573,
-- 442:420) when the sale is voided at the till, and _pos_return_commission
-- (856:197, the CASE at 856:218) when the whole sale is returned. No writer ever
-- reverses an 'order', 'order_driver', 'ride' or 'service_booking' row. So today
-- a reversed row is commission the platform never earned and never collected:
-- the sale it was computed on was undone.
--
-- WHICH STATUS STRINGS ARE LIVE. platform_commissions_status_check
-- (000_baseline:346) admits computed, settled and reversed, and has never been
-- altered, so 'fulfilled' and 'pending' are strings no writer can produce. They
-- are read in five places, checked one by one rather than by grep:
--   replaced by a later migration, so no database runs these:
--     000_baseline:13838-13839  platform_commission_summary, replaced by 488
--     000_baseline:14295-14296  platform_revenue_breakdown, replaced by 383
--     374:362-363               both functions, replaced by 375, then 383/488
--     375:302-303,611-612       both functions, replaced by 383/488
--   live, and fixed here:
--     383:170-171               platform_revenue_breakdown
--   live, already correct:
--     488:29-31                 platform_commission_summary. This migration only
--                               adds the status filter its by-rate breakdown
--                               was missing (488:32-36), which is why the
--                               summary's total and its by-rate array
--                               disagreed by exactly the reversed rows.
--
-- WHAT EACH FIGURE MEANS AFTER THIS MIGRATION, in the app's own vocabulary (the
-- app calls settled "fulfilled" and computed "pending"):
--   fulfilled_commission = settled    collected and paid out
--   pending_commission   = computed   accrued, not yet paid
--   total_commission     = settled + computed, i.e. everything but reversed
-- A partially returned POS sale sits in pending_commission at its reduced
-- amount: _pos_return_commission recomputes gross/commission/net from the
-- unreturned total and sets the row back to 'computed' (856:215-219), and only a
-- return of the whole sale makes it 'reversed'.
--
-- NO FOURTH STATUS, AND NO REASON COLUMN YET. The two cases the schema cannot
-- express - earned and given back after collection, earned and never received -
-- have no writer, and a status with no writer is a figure that is always zero.
-- They arrive together with the writer that produces them; a reason column on
-- this table arrives at the same time, not before. What is written down instead
-- is on the column and on the CHECK, as the two COMMENT ON statements at the end
-- of this file, so the next reader finds it where they look for it.
--
-- A RETURN AFTER SETTLEMENT IS STILL COUNTED AS COLLECTED, and this migration
-- does not change that: _pos_return_commission returns early on a settled row
-- (856:209), so a sale returned after its commission was settled keeps the
-- commission in fulfilled_commission. Closing that needs a writer and a decision
-- about where the money comes back from, not a status.
--
-- get_admin_profile IS NOT IN THIS MIGRATION, and its status string is not the
-- reason. Its total_earnings sums platform_commissions WHERE member_id is the
-- admin's own user id (000_baseline:9782). member_id is the paying member on the
-- row - a driver, a merchant owner, a provider owner - never an admin, so the
-- figure reads 0 on every admin profile whether or not 'fulfilled' is repaired.
-- The app renders it as "Revenue earned from your managed region"
-- (lib/l10n/app_en.arb:1992-1993, admin_profile_page.dart:175), which is a
-- region-scoped revenue figure. Making it mean that needs the target admin's
-- regions, and the only helper that resolves a region scope,
-- _kpi_effective_regions (374:16), resolves it for auth.uid() rather than for
-- another user. That is its own change, with its own decision about what an
-- owner may see of another admin's revenue; it is not folded in here.
--
-- ATTRIBUTES, because a CREATE OR REPLACE resets every SET clause to whatever
-- the statement carries. 550:88 altered platform_commission_summary's
-- search_path to 'public, pg_temp' after 488 created it with 'public'. Copying
-- 488's attribute here would undo 550 and turn
-- tests/550_definer_search_path_test.sql red, which is how this was caught. This
-- file and its rollback therefore carry 'public, pg_temp' for that function, and
-- the rollback restores the body 958 found together with that attribute: the
-- state 550 left behind, not the state 488 left behind. The other two functions
-- already carried pg_temp in 383. No other ALTER touches these three: grants are
-- untouched because CREATE OR REPLACE preserves ACLs.
--
-- Guards: full-body CREATE OR REPLACE on all three, each refusing a body that is
-- neither the pinned current one nor this migration's own, so a re-run is a
-- no-op and a body that moved since is refused instead of silently overwritten.
-- The CREATE statements are the originals with only those filters changed;
-- ATTRIBUTES below records the one attribute that had to move with them.
-- Rollback: supabase/rollback/958_revenue_view_commission_status_rollback.sql
-- restores all three byte for byte and postchecks their pins.
-- Test: supabase/tests/958_revenue_view_commission_status_test.sql.


-- ATTRIBUTES ARE PINNED TOO, NOT ONLY BODIES. A body pin cannot see an attribute
-- change, and the regression this migration exists to fix was exactly that: 550:88
-- altered platform_commission_summary's search_path with prosrc byte-identical. A
-- guard that watches only the body would wave through the one failure we already
-- suffered, which makes it evidence of safety rather than safety. So security
-- definer, volatility, search_path and the execute grants are checked here, before
-- any body is replaced.
DO $attrs$
DECLARE
  v_sig text;
  v_vol text;
  v_row record;
BEGIN
  FOR v_sig, v_vol IN
    SELECT t.sig, t.vol FROM (VALUES
      ('public.platform_revenue_breakdown(timestamp with time zone,timestamp with time zone,uuid)', 'v'),
      ('public.platform_revenue_overview(text,text,date,date)', 'v'),
      ('public.platform_commission_summary(timestamp with time zone,timestamp with time zone)', 'v')
    ) AS t(sig, vol)
  LOOP
    SELECT p.prosecdef, p.provolatile::text AS vol, p.proconfig, p.proacl INTO v_row
      FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
    IF NOT FOUND THEN
      RAISE EXCEPTION '958: % is missing', v_sig;
    END IF;
    IF NOT v_row.prosecdef THEN
      RAISE EXCEPTION '958: % is no longer SECURITY DEFINER', v_sig;
    END IF;
    IF v_row.vol <> v_vol THEN
      RAISE EXCEPTION '958: % volatility is %, expected %', v_sig, v_row.vol, v_vol;
    END IF;
    IF v_row.proconfig IS DISTINCT FROM ARRAY['search_path=public, pg_temp'] THEN
      RAISE EXCEPTION '958: % search_path is % - expected {search_path=public, pg_temp}; a later ALTER changes this without touching the body', v_sig, v_row.proconfig;
    END IF;
    IF v_row.proacl IS NULL THEN
      RAISE EXCEPTION '958: % has the default ACL, which grants EXECUTE to PUBLIC', v_sig;
    END IF;
    IF EXISTS (SELECT 1 FROM aclexplode(v_row.proacl) a WHERE a.grantee = 0) THEN
      RAISE EXCEPTION '958: % grants EXECUTE to PUBLIC', v_sig;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles r JOIN aclexplode(v_row.proacl) a ON a.grantee = r.oid WHERE r.rolname = 'anon') THEN
      RAISE EXCEPTION '958: % grants EXECUTE to anon', v_sig;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles r JOIN aclexplode(v_row.proacl) a ON a.grantee = r.oid WHERE r.rolname = 'authenticated') THEN
      RAISE EXCEPTION '958: % does not grant EXECUTE to authenticated', v_sig;
    END IF;
  END LOOP;
END
$attrs$;


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.platform_revenue_breakdown(timestamp with time zone, timestamp with time zone, uuid)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '958: public.platform_revenue_breakdown is missing';
  END IF;
  IF v_md5 NOT IN ('f073eea50d88b468daf5d3942ace1f17', '63def265f065e625458a497cd47a131c') THEN
    RAISE EXCEPTION '958: public.platform_revenue_breakdown body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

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


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.platform_revenue_overview(text, text, date, date)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '958: public.platform_revenue_overview is missing';
  END IF;
  IF v_md5 NOT IN ('546aca145d5edaf11382d9b337616d12', '19009eb55a99affc2c43b8460e44dfa3') THEN
    RAISE EXCEPTION '958: public.platform_revenue_overview body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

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
    'refund_count',    (SELECT count(*) FROM orders o WHERE o.status = 'cancelled' AND o.created_at >= v_from AND o.created_at <= v_to AND (v_regions IS NULL OR public._merchant_region_id(o.merchant_id) = ANY(v_regions))),
    'period',          p_period,
    'date_from',       v_from,
    'date_to',         v_to
  );
END;
$function$;


DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public.platform_commission_summary(timestamp with time zone, timestamp with time zone)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '958: public.platform_commission_summary is missing';
  END IF;
  IF v_md5 NOT IN ('cdad82bc7c985642742b7c6f538315e4', '7efdb32f2de687ac98ed37da8501f3ee') THEN
    RAISE EXCEPTION '958: public.platform_commission_summary body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.platform_commission_summary(p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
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
  v_regions := public._kpi_effective_regions(NULL);

  RETURN jsonb_build_object(
    'total_commission',     (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'fulfilled_commission', (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'settled' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'pending_commission',   (SELECT COALESCE(SUM(pc.commission_amount), 0) FROM platform_commissions pc WHERE pc.status = 'computed' AND pc.created_at >= v_from AND pc.created_at <= v_to AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))),
    'commission_by_rate', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object('rate', pc.commission_rate, 'amount', pc.commission_amount)), '[]'::jsonb)
      FROM platform_commissions pc WHERE pc.status <> 'reversed' AND pc.created_at >= v_from AND pc.created_at <= v_to
        AND (v_regions IS NULL OR public._user_in_regions(pc.member_id, v_regions))
    ),
    -- Platform commission rules are global config, not counters.
    'active_rules', (
      SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'entity_type', entity_type, 'entity_key', entity_key, 'rate', rate, 'currency', currency
      )), '[]'::jsonb)
      FROM commission_rules WHERE is_active = true
    ),
    'date_from', v_from,
    'date_to',   v_to
  );
END;
$function$;

-- ─── the rate buckets stop counting reversed commission ────────────────────
-- platform_revenue_breakdown's commission_7pct / commission_3pct come from
-- _commission_bucket_amount, which summed every platform_commissions row at the
-- bucket's rate with no status filter at all (000_baseline:1485). So the buckets
-- counted the reversed rows the total had just stopped counting, and the breakdown
-- disagreed with the number it is supposed to break down.
--
-- What the buckets are, stated because it matters: they match on commission_rate,
-- not on the row's kind. A row priced at an individual or service override sits in
-- the total and in neither bucket, so even after this filter the two buckets are
-- not a partition of total_commission. That is the helper's design and this
-- migration does not change it; it only stops it counting money that was undone.
DO $guard$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = 'public._commission_bucket_amount(timestamp with time zone, timestamp with time zone, text)'::regprocedure;
  IF v_md5 IS NULL THEN
    RAISE EXCEPTION '958: public._commission_bucket_amount is missing';
  END IF;
  IF v_md5 NOT IN ('2f9f0e05f21e6f397640486820deafe8', 'dd4b938c026ab32bf5c80c1816fe7f89') THEN
    RAISE EXCEPTION '958: public._commission_bucket_amount body is % - neither the pinned body nor this migration''s. Re-pin against the current body before replacing it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public._commission_bucket_amount(p_from timestamp with time zone, p_to timestamp with time zone, p_bucket text)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rate numeric;
  v_key text;
BEGIN
  IF p_bucket = 'merchant' THEN
    v_key := 'merchant';
  ELSE
    v_key := 'provider';
  END IF;
  SELECT c.rate INTO v_rate
    FROM public.commission_rules c
   WHERE c.entity_type = 'account_type'
     AND c.entity_key = v_key
     AND c.effective_from <= CURRENT_DATE
     AND (c.effective_to IS NULL OR c.effective_to >= CURRENT_DATE)
   ORDER BY c.effective_from DESC, c.created_at DESC
   LIMIT 1;
  v_rate := COALESCE(v_rate, CASE WHEN p_bucket = 'merchant' THEN 3 ELSE 7 END);
  RETURN (SELECT COALESCE(SUM(pc.commission_amount), 0)
            FROM public.platform_commissions pc
           WHERE pc.commission_rate = v_rate
             AND pc.status <> 'reversed'
             AND pc.created_at >= p_from
             AND pc.created_at <= p_to);
END;
$function$;


-- The status vocabulary, written where a reader will look for it: on the column
-- and on the CHECK. Idempotent, and the only part of this migration that changes
-- no function body.
COMMENT ON COLUMN public.platform_commissions.status IS
  'computed = accrued, not yet paid; settled = collected and paid out; reversed = the sale behind this row was voided at the till or returned in full, so the commission was never earned and never collected. A partial return does not reverse: the row stays computed at its reduced amount (_pos_return_commission, 856:218). A return after the row was settled leaves it settled (856:209). There is no status for earned-and-given-back-after-collection or for earned-and-never-received; add one only with the writer that produces it, and add the reason column at the same time.';

COMMENT ON CONSTRAINT platform_commissions_status_check ON public.platform_commissions IS
  'Admits computed, settled and reversed since 000_baseline:346. App readers call settled "fulfilled" and computed "pending" (488:29-31, 958): a reader filtering on either of those two strings matches nothing and reports zero.';
