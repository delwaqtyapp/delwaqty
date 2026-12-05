-- Run after 638 and 852. Rolled back. DISPOSABLE-DATABASE-ONLY.
-- The 12-month plan is 840 EGP, the six-month plan is still 480, and the annual
-- plan is cheaper per month than the six-month plan (that is the reason it exists).
BEGIN;
DO $$
DECLARE
  v jsonb;
  v_annual numeric; v_semi numeric;
BEGIN
  v := public.cashier_plan_catalog();
  SELECT (p->>'price_egp')::numeric INTO v_annual FROM jsonb_array_elements(v->'plans') p WHERE p->>'plan' = 'core_annual';
  SELECT (p->>'price_egp')::numeric INTO v_semi   FROM jsonb_array_elements(v->'plans') p WHERE p->>'plan' = 'core_semiannual';
  ASSERT v_annual = 840, '852 a: the catalog must offer the annual plan at 840, got ' || coalesce(v_annual::text, 'null');
  ASSERT v_semi = 480, '852 b: the six-month plan must stay at 480, got ' || coalesce(v_semi::text, 'null');
  ASSERT v_annual / 12 < v_semi / 6, '852 c: the annual plan must cost less per month than the six-month plan';
  ASSERT jsonb_array_length(v->'plans') = 6, '852 d: the catalog must still offer six plans';
  ASSERT (SELECT price_egp = 840 AND months = 12 AND is_active
            FROM public.cashier_plans WHERE plan = 'core_annual'), '852 e: core_annual row';
END $$;
ROLLBACK;
