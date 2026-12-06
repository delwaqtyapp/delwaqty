-- 971: a commission belongs to the region the earning happened in, and the parts
-- add up to the whole. Run after 971. Every fixture and resulting row is rolled
-- back.
--
-- What is real here and what is not: the resolver, the aggregation, the column and
-- the two money surfaces are all real. The order and ride fallback is NOT exercised
-- here, because resolving a point to a region needs the boundary data that only a
-- database carrying the geo chain has; that is what 971_commission_region_geo_test
-- is for. Everything below is placed by the recorded column, which is the path a
-- writer takes from now on.
BEGIN;

DO $$
DECLARE
  v_country uuid := gen_random_uuid();
  v_g1 uuid := gen_random_uuid();
  v_g2 uuid := gen_random_uuid();
  v_m1 uuid := gen_random_uuid();
  v_before jsonb;
  v_after jsonb;
  v_g1_total numeric;
  v_g2_total numeric;
BEGIN
  INSERT INTO public.regions(id,code,parent_region_id,type,name_ar,name_en)
  VALUES (v_country,'971-C',NULL,'country','971 country','971 Country'),
         (v_g1,'971-G1',v_country,'governorate','971 g1','971 G1'),
         (v_g2,'971-G2',v_country,'governorate','971 g2','971 G2');

  INSERT INTO public.users(id,email,role,user_type)
  VALUES (v_m1, v_m1::text||'@example.invalid','driver','driver');

  -- Deltas, so whatever else the database already holds cannot make this pass.
  v_before := public._commission_region_totals(NULL);

  INSERT INTO public.platform_commissions
    (member_id,reference_type,reference_id,gross_amount,commission_rate,
     commission_amount,net_amount,currency,status,region_id)
  VALUES
    (v_m1,'order',    gen_random_uuid(),  100,10, 10, 90,'EGP','settled', v_g1),
    (v_m1,'order',    gen_random_uuid(),  200,10, 20,180,'EGP','computed',v_g1),
    (v_m1,'order',    gen_random_uuid(), 1000,10,100,900,'EGP','settled', v_g2),
    -- no recorded region and no order to resolve through: the unassigned bucket
    (v_m1,'pos_sale', gen_random_uuid(),  500,10, 50,450,'EGP','computed',NULL),
    -- reversed never was money and is in no bucket
    (v_m1,'pos_sale', gen_random_uuid(),  400,10, 40,360,'EGP','reversed',v_g1);

  v_after := public._commission_region_totals(NULL);

  IF (v_after->>'assigned')::numeric - (v_before->>'assigned')::numeric <> 130 THEN
    RAISE EXCEPTION '971: assigned grew by %, expected 130 (10 + 20 in g1, 100 in g2, reversed excluded)',
      (v_after->>'assigned')::numeric - (v_before->>'assigned')::numeric;
  END IF;
  IF (v_after->>'unassigned')::numeric - (v_before->>'unassigned')::numeric <> 50 THEN
    RAISE EXCEPTION '971: unassigned grew by %, expected 50',
      (v_after->>'unassigned')::numeric - (v_before->>'unassigned')::numeric;
  END IF;

  v_g1_total := (public._commission_region_totals(ARRAY[v_g1])->>'assigned')::numeric;
  v_g2_total := (public._commission_region_totals(ARRAY[v_g2])->>'assigned')::numeric;

  -- The sum property: every region plus what no region owns is the platform total.
  IF v_g1_total + v_g2_total + ((v_after->>'unassigned')::numeric - (v_before->>'unassigned')::numeric)
     <> (v_after->>'total')::numeric - (v_before->>'total')::numeric THEN
    RAISE EXCEPTION '971: the parts do not add to the whole: g1 % + g2 % + unassigned % <> total %',
      v_g1_total, v_g2_total,
      (v_after->>'unassigned')::numeric - (v_before->>'unassigned')::numeric,
      (v_after->>'total')::numeric - (v_before->>'total')::numeric;
  END IF;

  -- A scoped call reports no unassigned money: it belongs to no scoped admin.
  IF (public._commission_region_totals(ARRAY[v_g1])->>'unassigned')::numeric <> 0 THEN
    RAISE EXCEPTION '971: a scoped call reported unassigned %',
      public._commission_region_totals(ARRAY[v_g1])->>'unassigned';
  END IF;

  -- The recorded region wins over the reference: a reference that resolves to
  -- nothing must not pull a row out of the region it recorded.
  IF public._commission_region(v_g1, 'order', gen_random_uuid()) IS DISTINCT FROM v_g1 THEN
    RAISE EXCEPTION '971: the resolver ignored the recorded region';
  END IF;

  RAISE NOTICE '971_commission_region_at_earning_test: all assertions passed';
END $$;

SELECT 'PASS: 971_commission_region_at_earning_test.sql' AS result;
ROLLBACK;
