-- 958: the revenue views count only non-reversed commission, and report settled
-- as fulfilled and computed as pending. Run after 958. Rolled back.
--
-- The fixture is isolated to one day in 2001 so no other suite's rows can be in
-- range: three commission rows, one per status, 10 settled, 20 computed and 40
-- reversed. Before 958 every view reported 70 as total, 0 as fulfilled and 0 as
-- pending; after it, 30 / 10 / 20, and the by-rate breakdown agrees with the
-- total.
BEGIN;

DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_b jsonb;
  v_o jsonb;
  v_s jsonb;
  v_sum numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid');
  INSERT INTO public.users(id,email) VALUES (v_owner, v_owner::text||'@example.invalid')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=v_owner;

  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,created_at)
  VALUES
    (v_owner,'order',       gen_random_uuid(),100,10,10, 90,'EGP','settled', '2001-02-03 12:00:00+00'),
    (v_owner,'order_driver',gen_random_uuid(),200,10,20,180,'EGP','computed','2001-02-03 12:00:00+00'),
    (v_owner,'pos_sale',    gen_random_uuid(),400,10,40,360,'EGP','reversed','2001-02-03 12:00:00+00');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);

  v_b := public.platform_revenue_breakdown('2001-02-03 00:00+00'::timestamptz,
                                           '2001-02-04 00:00+00'::timestamptz, NULL);
  IF (v_b->>'total_commission')::numeric IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '958: breakdown total_commission is %, expected 30 with reversed excluded', v_b->>'total_commission';
  END IF;
  IF (v_b->>'fulfilled_commission')::numeric IS DISTINCT FROM 10 THEN
    RAISE EXCEPTION '958: breakdown fulfilled_commission is %, expected 10 from the settled row', v_b->>'fulfilled_commission';
  END IF;
  IF (v_b->>'pending_commission')::numeric IS DISTINCT FROM 20 THEN
    RAISE EXCEPTION '958: breakdown pending_commission is %, expected 20 from the computed row', v_b->>'pending_commission';
  END IF;

  v_o := public.platform_revenue_overview('custom', NULL, '2001-02-03'::date, '2001-02-03'::date);
  IF (v_o->>'total_commission')::numeric IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '958: overview total_commission is %, expected 30 with reversed excluded', v_o->>'total_commission';
  END IF;

  v_s := public.platform_commission_summary('2001-02-03 00:00+00'::timestamptz,
                                            '2001-02-04 00:00+00'::timestamptz);
  IF (v_s->>'total_commission')::numeric IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '958: summary total_commission is %, expected 30', v_s->>'total_commission';
  END IF;
  IF (v_s->>'fulfilled_commission')::numeric IS DISTINCT FROM 10 THEN
    RAISE EXCEPTION '958: summary fulfilled_commission is %, expected 10', v_s->>'fulfilled_commission';
  END IF;
  IF (v_s->>'pending_commission')::numeric IS DISTINCT FROM 20 THEN
    RAISE EXCEPTION '958: summary pending_commission is %, expected 20', v_s->>'pending_commission';
  END IF;

  -- The by-rate breakdown must agree with the total on the same payload.
  SELECT COALESCE(SUM((e->>'amount')::numeric), 0) INTO v_sum
    FROM jsonb_array_elements(v_s->'commission_by_rate') e;
  IF v_sum IS DISTINCT FROM 30 THEN
    RAISE EXCEPTION '958: commission_by_rate sums to %, expected 30 with reversed excluded', v_sum;
  END IF;

  -- The rate buckets must not count reversed commission either. Same fixture
  -- family, different day: one settled driver-leg row at 7, one reversed at
  -- 7 and one reversed at the merchant rate 3, so the 7% bucket is 7 and the 3%
  -- bucket is 0 only if the reversal is out of both. (1352: buckets classify
  -- by leg -- reference_type -- not by the rate the row was priced at, so the
  -- settled row is an order_driver row; as an 'order' row it would be a
  -- merchant leg whatever its rate.)
  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,created_at)
  VALUES
    (v_owner,'order_driver', gen_random_uuid(),100,7, 7, 93,'EGP','settled', '2001-02-04 12:00:00+00'),
    (v_owner,'pos_sale', gen_random_uuid(),110,7,11, 99,'EGP','reversed','2001-02-04 12:00:00+00'),
    (v_owner,'pos_sale', gen_random_uuid(), 30,3, 3, 27,'EGP','reversed','2001-02-04 12:00:00+00');

  v_b := public.platform_revenue_breakdown('2001-02-04 00:00+00'::timestamptz,
                                           '2001-02-05 00:00+00'::timestamptz, NULL);
  -- 1031 moved the buckets from commission_rate to reference_type, so these rows land by type: the
  -- settled 'order' row priced at 7 is a merchant row and counts in commission_3pct, and the two
  -- reversed rows count in neither. Before 1031 this asserted 7 in the provider bucket and 0 in the
  -- merchant bucket, which was the rate semantics the buckets no longer use.
  IF (v_b->>'commission_7pct')::numeric IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION '958/1031: the provider bucket is %, expected 0 - the only non-reversed row here is an order', v_b->>'commission_7pct';
  END IF;
  IF (v_b->>'commission_3pct')::numeric IS DISTINCT FROM 7 THEN
    RAISE EXCEPTION '958/1031: the merchant bucket is %, expected 7 with the reversed rows excluded', v_b->>'commission_3pct';
  END IF;

  -- The status vocabulary is documented where a reader looks for it.
  IF col_description('public.platform_commissions'::regclass,
       (SELECT attnum FROM pg_attribute
         WHERE attrelid = 'public.platform_commissions'::regclass AND attname = 'status')) IS NULL THEN
    RAISE EXCEPTION '958: platform_commissions.status carries no comment';
  END IF;
  IF (SELECT obj_description(oid, 'pg_constraint') FROM pg_constraint
       WHERE conrelid = 'public.platform_commissions'::regclass
         AND conname = 'platform_commissions_status_check') IS NULL THEN
    RAISE EXCEPTION '958: platform_commissions_status_check carries no comment';
  END IF;

  RAISE NOTICE '958_revenue_view_commission_status_test: all assertions passed';
END $$;

SELECT 'PASS: 958_revenue_view_commission_status_test.sql' AS result;
ROLLBACK;
