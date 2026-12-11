-- 1031: the commission buckets are a partition of the total, by reference_type. Run after 1031.
-- Rolled back.
--
-- The fixture is one day in 2001 so no other suite's rows are in range. Six commission rows, one for
-- each reference_type the CHECK admits plus a reversed one, and the first row is deliberately priced
-- at 7 while it is an 'order': under the old helper that row counted in commission_7pct because the
-- helper matched on rate. It is a merchant row, and after 1031 it counts in commission_3pct.
--
--   order            7.00  settled    -> merchant
--   order_driver    11.00  settled    -> provider
--   ride            13.00  settled    -> provider
--   pos_sale        17.00  settled    -> merchant
--   service_booking 19.00  settled    -> service
--   order           23.00  reversed   -> nowhere, and not in the total either
--
-- So provider 24, merchant 24, service 19, total 67. The old helper would have answered 31 and 17 and
-- nothing for service, which is 48 against a total of 67.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_b jsonb;
  v_o jsonb;
  v_k jsonb;
  v_p numeric;
  v_m numeric;
  v_s numeric;
  v_total numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=v_owner;

  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,created_at)
  VALUES
    (v_owner,'order',          gen_random_uuid(),100, 7, 7, 93,'EGP','settled', '2001-03-05 12:00:00+00'),
    (v_owner,'order_driver',   gen_random_uuid(),110, 7,11, 99,'EGP','settled', '2001-03-05 12:00:00+00'),
    (v_owner,'ride',           gen_random_uuid(),130, 7,13,117,'EGP','settled', '2001-03-05 12:00:00+00'),
    (v_owner,'pos_sale',       gen_random_uuid(),170, 3,17,153,'EGP','settled', '2001-03-05 12:00:00+00'),
    (v_owner,'service_booking',gen_random_uuid(),190,10,19,171,'EGP','settled', '2001-03-05 12:00:00+00'),
    (v_owner,'order',          gen_random_uuid(),230, 7,23,207,'EGP','reversed','2001-03-05 12:00:00+00');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  -- The helper itself: the three buckets, by type.
  v_p := public._commission_bucket_amount('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, 'provider');
  v_m := public._commission_bucket_amount('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, 'merchant');
  v_s := public._commission_bucket_amount('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, 'service');
  IF v_p IS DISTINCT FROM 24 THEN RAISE EXCEPTION '1031: provider bucket is %, expected 24 (order_driver 11 + ride 13)', v_p; END IF;
  IF v_m IS DISTINCT FROM 24 THEN RAISE EXCEPTION '1031: merchant bucket is %, expected 24 (order 7 at a provider rate + pos_sale 17)', v_m; END IF;
  IF v_s IS DISTINCT FROM 19 THEN RAISE EXCEPTION '1031: service bucket is %, expected 19', v_s; END IF;

  -- An unknown bucket is a mistake, not provider money.
  BEGIN
    PERFORM public._commission_bucket_amount('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, 'provder');
    RAISE EXCEPTION '1031: an unknown bucket name was accepted instead of raising';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE '1031:%' THEN RAISE; END IF;
  END;

  -- The screen: the three keys and the total, and the three must add up to the total exactly.
  v_b := public.platform_revenue_breakdown('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, NULL);
  v_total := (v_b->>'total_commission')::numeric;
  IF v_total IS DISTINCT FROM 67 THEN RAISE EXCEPTION '1031: total_commission is %, expected 67 with the reversed row excluded', v_total; END IF;
  IF (v_b->>'commission_7pct')::numeric IS DISTINCT FROM 24 THEN RAISE EXCEPTION '1031: commission_7pct is %, expected 24', v_b->>'commission_7pct'; END IF;
  IF (v_b->>'commission_3pct')::numeric IS DISTINCT FROM 24 THEN RAISE EXCEPTION '1031: commission_3pct is %, expected 24', v_b->>'commission_3pct'; END IF;
  IF (v_b->>'commission_service_booking')::numeric IS DISTINCT FROM 19 THEN RAISE EXCEPTION '1031: commission_service_booking is %, expected 19', v_b->>'commission_service_booking'; END IF;
  IF (v_b->>'commission_7pct')::numeric + (v_b->>'commission_3pct')::numeric + (v_b->>'commission_service_booking')::numeric IS DISTINCT FROM v_total THEN
    RAISE EXCEPTION '1031: the three buckets add to %, the total is %',
      (v_b->>'commission_7pct')::numeric + (v_b->>'commission_3pct')::numeric + (v_b->>'commission_service_booking')::numeric, v_total;
  END IF;

  -- The overview is the same screen by period, so it carries the same property.
  v_o := public.platform_revenue_overview('custom', NULL, '2001-03-05'::date, '2001-03-05'::date);
  IF (v_o->>'commission_service_booking') IS NULL THEN
    RAISE EXCEPTION '1031: platform_revenue_overview does not emit commission_service_booking';
  END IF;
  IF (v_o->>'commission_7pct')::numeric + (v_o->>'commission_3pct')::numeric + (v_o->>'commission_service_booking')::numeric
     IS DISTINCT FROM (v_o->>'total_commission')::numeric THEN
    RAISE EXCEPTION '1031: the overview buckets add to %, the total is %',
      (v_o->>'commission_7pct')::numeric + (v_o->>'commission_3pct')::numeric + (v_o->>'commission_service_booking')::numeric,
      v_o->>'total_commission';
  END IF;

  -- platform_kpi_summary carries the same three keys, and its own platform_commission. The buckets
  -- there sit behind v_has_revenue, which is has_permission('PLATFORM_REVENUE') and not a data test, so
  -- with the fixture user an owner - has_permission returns true for an owner - these are real numbers
  -- on a window that holds the six rows above and nothing else. The old body summed every row in the
  -- window with no status filter, so it reported 90 here against a breakdown total of 67; that is the
  -- second half of this migration and the assertion below is what holds it.
  v_k := public.platform_kpi_summary('2001-03-05 00:00+00'::timestamptz, '2001-03-06 00:00+00'::timestamptz, NULL);
  IF v_k IS NULL THEN
    RAISE EXCEPTION '1031: platform_kpi_summary returned NULL, so the fixture user is not being seen as an owner';
  END IF;
  IF (v_k->>'platform_commission')::numeric IS DISTINCT FROM 67 THEN
    RAISE EXCEPTION '1031: kpi platform_commission is %, expected 67 - the reversed row is not money', v_k->>'platform_commission';
  END IF;
  IF (v_k->>'commission_7pct')::numeric IS DISTINCT FROM 24 THEN
    RAISE EXCEPTION '1031: kpi provider bucket is %, expected 24', v_k->>'commission_7pct';
  END IF;
  IF (v_k->>'commission_3pct')::numeric IS DISTINCT FROM 24 THEN
    RAISE EXCEPTION '1031: kpi merchant bucket is %, expected 24', v_k->>'commission_3pct';
  END IF;
  IF (v_k->>'commission_service_booking')::numeric IS DISTINCT FROM 19 THEN
    RAISE EXCEPTION '1031: kpi service bucket is %, expected 19', v_k->>'commission_service_booking';
  END IF;
  IF (v_k->>'commission_7pct')::numeric + (v_k->>'commission_3pct')::numeric + (v_k->>'commission_service_booking')::numeric
     IS DISTINCT FROM (v_k->>'platform_commission')::numeric THEN
    RAISE EXCEPTION '1031: the kpi buckets add to %, its platform_commission is %',
      (v_k->>'commission_7pct')::numeric + (v_k->>'commission_3pct')::numeric + (v_k->>'commission_service_booking')::numeric,
      v_k->>'platform_commission';
  END IF;

  RAISE NOTICE '1031_commission_buckets_partition_test: all assertions passed';
END $$;

SELECT 'PASS: 1031_commission_buckets_partition_test.sql' AS result;
ROLLBACK;
