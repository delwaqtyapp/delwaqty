-- Rollback for 822. Order matters: the patched bodies reference the helpers, so they are restored
-- first; the coupon_subsidy rows are deleted before the constraint values they depend on are
-- narrowed back.
-- The funder column is dropped last. No coupon or order data is touched.

-- 1. reverse the three body patches
DO $r1$
DECLARE
  v_def text; v_hits int;
  v_a constant text := $q$  -- 822: commission is charged on what the merchant actually receives. A platform-funded
  -- coupon leaves the merchant whole, so the basis is the pre-discount subtotal; a merchant-funded
  -- coupon means they receive less, so the basis is the discounted amount.
  PERFORM public._platform_coupon_cost(p_order_id);
  v_m := round(public._merchant_commission_base(p_order_id) * v_m_rate / 100, 2);$q$;
  v_r constant text := $q$  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='_direct_commission_post';
  IF v_def IS NULL THEN RETURN; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN RAISE EXCEPTION '822 rollback: expected 1 patched basis in _direct_commission_post, found %', v_hits; END IF;
  EXECUTE replace(v_def, v_a, v_r);
END $r1$;

DO $r2$
DECLARE
  v_def text; v_hits int;
  v_a constant text := $q$        -- 822: the merchant is charged on what they actually receive.
        v_gross := public._merchant_commission_base(v_order.id);$q$;
  v_r constant text := $q$        v_gross := COALESCE(v_order.subtotal, 0);$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='_record_delivery_earnings';
  IF v_def IS NULL THEN RETURN; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN RAISE EXCEPTION '822 rollback: expected 1 patched basis in _record_delivery_earnings, found %', v_hits; END IF;
  EXECUTE replace(v_def, v_a, v_r);
END $r2$;

DO $r3$
DECLARE
  v_def text; v_new text; v_hits int;
  v_a constant text := $q$      -- 822: the merchant is charged on what they actually receive.
      v_gross := public._merchant_commission_base(p_order_id);$q$;
  v_r constant text := $q$      v_gross := COALESCE(o.subtotal, 0);$q$;
  v_h constant text := $q$  -- 822: a platform-funded coupon is a platform cost against this order, booked once.
  PERFORM public._platform_coupon_cost(p_order_id);
$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname='public' AND p.proname='_record_order_settlement';
  IF v_def IS NULL THEN RETURN; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN RAISE EXCEPTION '822 rollback: expected 1 patched basis in _record_order_settlement, found %', v_hits; END IF;
  v_new := replace(v_def, v_a, v_r);
  v_hits := (length(v_new) - length(replace(v_new, v_h, ''))) / length(v_h);
  IF v_hits <> 1 THEN RAISE EXCEPTION '822 rollback: expected 1 cost call in _record_order_settlement, found %', v_hits; END IF;
  EXECUTE replace(v_new, v_h, '');
END $r3$;

-- 2. helpers and the reclassification path
DROP FUNCTION IF EXISTS public.owner_set_coupon_funder(uuid, text, text);
DROP FUNCTION IF EXISTS public._platform_coupon_cost(uuid);
DROP FUNCTION IF EXISTS public._merchant_commission_base(uuid);
DROP FUNCTION IF EXISTS public._coupon_funder_for_order(uuid);

-- 3. the subsidy row kind, the reimburses value and the sixth status go back
DELETE FROM public.platform_subsidies WHERE kind = 'coupon_subsidy';
ALTER TABLE public.platform_subsidies DROP CONSTRAINT IF EXISTS platform_subsidies_status_check;
ALTER TABLE public.platform_subsidies
  ADD CONSTRAINT platform_subsidies_status_check
  CHECK (status IN ('open', 'netted', 'netted_noncash', 'settled', 'void'));
ALTER TABLE public.platform_subsidies DROP CONSTRAINT IF EXISTS platform_subsidies_reimburses_check;
ALTER TABLE public.platform_subsidies
  ADD CONSTRAINT platform_subsidies_reimburses_check
  CHECK (reimburses IN ('driver'));
ALTER TABLE public.platform_subsidies DROP CONSTRAINT IF EXISTS platform_subsidies_kind_check;
ALTER TABLE public.platform_subsidies
  ADD CONSTRAINT platform_subsidies_kind_check
  CHECK (kind IN ('delay_apology_credit'));

-- 4. the funder column
ALTER TABLE public.coupons DROP COLUMN IF EXISTS funded_by;
