-- 822: a coupon's funder decides who pays for it, and commission follows the money.
--
-- ONE DEBT PER ORDER, IN ONE PLACE. 816 records the platform's coupon debt to a shop in
-- platform_coupon_dues, for the cash and direct models where the shop's money arrives as the
-- driver's remittance of a discounted total. This file books the platform's coupon cost in
-- platform_subsidies for the platform model, where the shop is already whole because its credit
-- is computed on orders.subtotal (595:367, credit at 595:458). Neither may book on the other's
-- path: if 816's dues row ever appears on a platform-model order the shop is paid the discount
-- twice. Both files require 800.
--
-- THE RULE (owner decision, relayed by main 2026-12-05): commission is charged on what the
-- merchant actually receives.
--   * Platform-funded coupon: the customer pays less, the platform covers the difference, the
--     merchant receives the full subtotal. The merchant is whole, so the commission basis stays
--     the pre-discount subtotal, and the discount is recorded as a platform cost against the
--     order with no merchant movement at all.
--   * Merchant-funded coupon: the merchant gives the discount themselves, so they receive the
--     discounted amount and nobody reimburses them. The commission basis is therefore the
--     discounted amount, and there is no cost row, because the platform paid nothing.
-- A merchant-funded coupon must never produce a platform cost row, and a platform-funded coupon
-- must never reduce the commission basis. Both halves are asserted in the test file.
--
-- The basis is computed in one place, _merchant_commission_base, and all three merchant
-- commission writers read it: _direct_commission_post (direct-transfer orders), and the merchant
-- branch of _record_order_settlement and _record_delivery_earnings. The bodies are patched by
-- anchor with an exact hit count, never re-emitted.

-- ---------- 1. the funder comes from 800, not from here ----------
-- 800 (PR 659) already adds coupons.funded_by with DEFAULT 'merchant', backfills it from
-- merchant_id, and installs coupons_funded_by_check IN ('merchant','platform') plus
-- coupons_funded_by_matches_merchant, which ties 'platform' to merchant_id IS NULL. Defining the
-- column again here would default existing rows the other way and drop that constraint, so this
-- migration only refuses to run without it.
DO $requires$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'coupons' AND column_name = 'funded_by') THEN
    RAISE EXCEPTION '822 REQUIRES 800: coupons.funded_by is not present, so there is no authoritative funder to read';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.coupons'::regclass
                  AND conname = 'coupons_funded_by_matches_merchant') THEN
    RAISE EXCEPTION '822 REQUIRES 800: coupons_funded_by_matches_merchant is missing, so funder and merchant_id can disagree';
  END IF;
END $requires$;

-- ---------- 2. the platform's own payable model already exists ----------
-- 395 built platform_subsidies for exactly this shape: a platform-funded cost against one order,
-- with the split recorded rather than assumed. Its columns include merchant_payable, which stays
-- zero here because a platform-funded coupon leaves the merchant whole and a merchant-funded one
-- is not a platform cost at all. Nothing escalates this table: the escalation and overdue sweeps
-- read driver_obligations, so a coupon row can never be chased, and that is structural.
--
-- WHY A SIXTH STATUS. The status should answer one question: is anything still owed? For this row
-- the answer is no from the moment it exists. Each of the five existing values was considered and
-- rejected for asserting something that did not happen:
--   open           - asserts a debt; there is none.
--   netted         - asserts the cost was netted into a driver remittance; nothing is netted,
--                    every split column is zero.
--   netted_noncash - the closest fit, and rejected on reporting grounds: 395 uses it for delay
--                    credits whose gift did not touch a cash remittance, so counting coupons under
--                    it would mix two unrelated reasons into one status bucket and quietly distort
--                    any reconciliation grouped by status.
--   settled        - asserts a payable was paid out; no payable exists on this row.
--   void           - asserts the row was cancelled; the cost did happen.
-- 'recorded' therefore means closed on creation with nothing outstanding. What the row IS stays in
-- the kind column, where a coupon subsidy and a delay credit are already distinguishable.
ALTER TABLE public.platform_subsidies DROP CONSTRAINT IF EXISTS platform_subsidies_kind_check;
ALTER TABLE public.platform_subsidies
  ADD CONSTRAINT platform_subsidies_kind_check
  CHECK (kind IN ('delay_apology_credit', 'coupon_subsidy'));
ALTER TABLE public.platform_subsidies DROP CONSTRAINT IF EXISTS platform_subsidies_reimburses_check;
ALTER TABLE public.platform_subsidies
  ADD CONSTRAINT platform_subsidies_reimburses_check
  CHECK (reimburses IN ('driver', 'customer'));
ALTER TABLE public.platform_subsidies DROP CONSTRAINT IF EXISTS platform_subsidies_status_check;
ALTER TABLE public.platform_subsidies
  ADD CONSTRAINT platform_subsidies_status_check
  CHECK (status IN ('open', 'netted', 'netted_noncash', 'settled', 'void', 'recorded'));

-- ---------- 3. the funder and the basis, in one place ----------
CREATE OR REPLACE FUNCTION public._coupon_funder_for_order(p_order_id uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT c.funded_by
    FROM public.orders o
    JOIN public.coupons c ON c.id = o.coupon_id
   WHERE o.id = p_order_id;
$function$;
REVOKE ALL ON FUNCTION public._coupon_funder_for_order(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._merchant_commission_base(p_order_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_funder text;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN
    RETURN 0;
  END IF;
  v_funder := public._coupon_funder_for_order(p_order_id);
  -- merchant-funded: they receive less, so they are charged on less. Everything else, including
  -- no coupon at all, keeps the pre-discount subtotal, which is what the merchant receives.
  IF v_funder = 'merchant' THEN
    RETURN GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0);
  END IF;
  RETURN COALESCE(o.subtotal, 0);
END;
$function$;
REVOKE ALL ON FUNCTION public._merchant_commission_base(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._platform_coupon_cost(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  o public.orders%ROWTYPE;
  v_funder text;
  v_disc numeric;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND OR o.merchant_id IS NULL OR o.coupon_id IS NULL THEN
    RETURN;
  END IF;
  v_funder := public._coupon_funder_for_order(p_order_id);
  IF v_funder IS DISTINCT FROM 'platform' THEN
    RETURN;  -- merchant-funded: the platform paid nothing, so it books nothing
  END IF;
  v_disc := COALESCE(o.discount, 0);
  IF v_disc <= 0 THEN
    RETURN;
  END IF;
  -- The split is all zeros on purpose: the customer got the discount, the merchant is whole
  -- because the commission basis stayed pre-discount, and nobody is owed anything. The row exists
  -- so the platform's cost is on the books against the order instead of vanishing.
  INSERT INTO public.platform_subsidies
    (order_id, kind, amount, settlement_model, reimburses,
     remittance_reduction, driver_payable, merchant_payable, status)
  VALUES (p_order_id, 'coupon_subsidy', v_disc,
          CASE WHEN public._is_direct_order(p_order_id) THEN 'direct' ELSE 'platform' END,
          'customer', 0, 0, 0, 'recorded')
  ON CONFLICT (order_id, kind) DO NOTHING;
  IF FOUND THEN
    PERFORM public.write_audit('PLATFORM_COUPON_SUBSIDY', 'orders', p_order_id::text,
      jsonb_build_object('amount', v_disc, 'funded_by', v_funder));
  END IF;
END;
$function$;
REVOKE ALL ON FUNCTION public._platform_coupon_cost(uuid) FROM PUBLIC, anon, authenticated;

-- ---------- 4. the three merchant commission writers ----------
-- (a) _direct_commission_post (latest body 616): the direct-transfer order path.
DO $p1$
DECLARE
  v_def text; v_new text; v_hits int;
  v_a constant text := $q$  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);$q$;
  v_r constant text := $q$  -- 822: commission is charged on what the merchant actually receives. A platform-funded
  -- coupon leaves the merchant whole, so the basis is the pre-discount subtotal; a merchant-funded
  -- coupon means they receive less, so the basis is the discounted amount.
  PERFORM public._platform_coupon_cost(p_order_id);
  v_m := round(public._merchant_commission_base(p_order_id) * v_m_rate / 100, 2);$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_direct_commission_post';
  IF v_def IS NULL THEN RAISE EXCEPTION '822: _direct_commission_post not found'; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '822: expected exactly 1 commission basis anchor in _direct_commission_post, found %', v_hits;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
  SELECT pg_get_functiondef(p.oid) INTO v_new
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_direct_commission_post';
  IF v_new NOT LIKE '%_merchant_commission_base%' OR v_new LIKE '%COALESCE(o.subtotal, 0) * v_m_rate%' THEN
    RAISE EXCEPTION '822: _direct_commission_post patch did not take';
  END IF;
END $p1$;

-- (b) _record_delivery_earnings (latest body 595): the ride path's merchant branch.
DO $p2$
DECLARE
  v_def text; v_new text; v_hits int;
  v_a constant text := $q$        v_gross := COALESCE(v_order.subtotal, 0);$q$;
  v_r constant text := $q$        -- 822: the merchant is charged on what they actually receive.
        v_gross := public._merchant_commission_base(v_order.id);$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_delivery_earnings';
  IF v_def IS NULL THEN RAISE EXCEPTION '822: _record_delivery_earnings not found'; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '822: expected exactly 1 merchant basis anchor in _record_delivery_earnings, found %', v_hits;
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
  SELECT pg_get_functiondef(p.oid) INTO v_new
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_delivery_earnings';
  IF v_new NOT LIKE '%_merchant_commission_base(v_order.id)%' THEN
    RAISE EXCEPTION '822: _record_delivery_earnings patch did not take';
  END IF;
END $p2$;

-- (c) _record_order_settlement (latest body 595): the non-direct order path, which is also where
-- the platform coupon cost is booked for those orders. The direct path returns before this line,
-- so _direct_commission_post books its own cost row.
DO $p3$
DECLARE
  v_def text; v_new text; v_hits int;
  v_a constant text := $q$      v_gross := COALESCE(o.subtotal, 0);$q$;
  v_r constant text := $q$      -- 822: the merchant is charged on what they actually receive.
      v_gross := public._merchant_commission_base(p_order_id);$q$;
  v_h constant text := $q$  IF public._is_direct_order(p_order_id) THEN
    RETURN;
  END IF;$q$;
  v_hr constant text := $q$  IF public._is_direct_order(p_order_id) THEN
    RETURN;
  END IF;
  -- 822: a platform-funded coupon is a platform cost against this order, booked once.
  PERFORM public._platform_coupon_cost(p_order_id);$q$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_order_settlement';
  IF v_def IS NULL THEN RAISE EXCEPTION '822: _record_order_settlement not found'; END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '822: expected exactly 1 merchant basis anchor in _record_order_settlement, found %', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_h, ''))) / length(v_h);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '822: expected exactly 1 direct-order guard in _record_order_settlement, found %', v_hits;
  END IF;
  v_new := replace(replace(v_def, v_a, v_r), v_h, v_hr);
  EXECUTE v_new;
  SELECT pg_get_functiondef(p.oid) INTO v_new
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = '_record_order_settlement';
  IF v_new NOT LIKE '%_merchant_commission_base(p_order_id)%'
     OR v_new NOT LIKE '%PERFORM public._platform_coupon_cost(p_order_id)%' THEN
    RAISE EXCEPTION '822: _record_order_settlement patch did not take';
  END IF;
END $p3$;

-- ---------- 5. what the apply should say out loud ----------
DO $report$
DECLARE v_subs int;
BEGIN
  SELECT count(*) INTO v_subs FROM public.platform_subsidies WHERE kind = 'coupon_subsidy';
  RAISE NOTICE '822: % coupon subsidy row(s) already recorded; new ones are booked at settlement with merchant_payable 0', v_subs;
END $report$;

-- ---------- 6. the reclassification path ----------
-- The backfill above is a guess, so there has to be a way to correct it that is not a hand-written
-- UPDATE at midnight. Owner-only, audited, and it only affects orders settled after the change:
-- commissions and cost rows already booked are not rewritten, because rewriting a settled payout is
-- an adjustment, not a correction of a label.
CREATE OR REPLACE FUNCTION public.owner_set_coupon_funder(p_coupon_id uuid, p_funded_by text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old text;
  v_code text;
BEGIN
  IF NOT public.has_permission('PLATFORM_REVENUE', NULL) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_funded_by IS NULL OR p_funded_by NOT IN ('platform', 'merchant') THEN
    RAISE EXCEPTION 'INVALID_FUNDER: funder must be platform or merchant, got %', COALESCE(p_funded_by, 'null');
  END IF;
  IF p_reason IS NULL OR length(btrim(p_reason)) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: say why the funder is being changed';
  END IF;
  SELECT funded_by, code INTO v_old, v_code FROM public.coupons WHERE id = p_coupon_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'COUPON_NOT_FOUND: %', p_coupon_id;
  END IF;
  IF v_old = p_funded_by THEN
    RETURN jsonb_build_object('ok', true, 'already', true, 'funded_by', v_old);
  END IF;
  UPDATE public.coupons SET funded_by = p_funded_by WHERE id = p_coupon_id;
  PERFORM public.write_audit('COUPON_FUNDER_CHANGED', 'coupons', p_coupon_id::text,
    jsonb_build_object('code', v_code, 'from', v_old, 'to', p_funded_by, 'reason', p_reason));
  RETURN jsonb_build_object('ok', true, 'code', v_code, 'from', v_old, 'to', p_funded_by);
END;
$function$;
REVOKE ALL ON FUNCTION public.owner_set_coupon_funder(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_set_coupon_funder(uuid, text, text) TO authenticated;

-- what the apply should say about the correction path
DO $report2$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.coupons;
  RAISE NOTICE '822: % coupon(s) now carry a funder. Reclassify any wrong ones with owner_set_coupon_funder(coupon_id, funder, reason) before the first coupon is used.', v_n;
END $report2$;
