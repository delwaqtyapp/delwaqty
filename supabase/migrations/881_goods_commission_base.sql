-- 881: the merchant commission base is the gross goods value, and every
--      commission rate comes from the one resolver.
--
-- WHAT WAS WRONG. The merchant leg charged commission on three different
-- figures depending on which writer ran:
--   * _record_order_settlement (595:367) and _record_delivery_earnings
--     (595:117) wrote the platform_commissions row on orders.subtotal — the
--     list price, before the merchant's own coupon;
--   * _direct_commission_post (749-patched; the base line is 616:211) debited
--     the merchant wallet on orders.subtotal too;
--   * _749_post_remittance_commissions (749:2002) charged on the settled goods
--     obligation, which is the gift-netted figure.
-- So on a cash order with a platform gift the wallet debit and the recorded
-- row disagreed by the gift, and on a couponed order by the coupon. Nobody
-- reconciles the two, which is why the disagreement stayed invisible.
--
-- THE BASE (owner decision 2026-12-05). Commission is charged on the goods the
-- merchant is paid for: after his own coupon, before the platform's gift
-- credit. The gift is the platform's money and cannot shrink what he pays
-- commission on; a coupon is his own price, so it does. That is the figure 395
-- documented and 533 computes inline as v_goods_pre:
--     GREATEST(total_amount + platform_credit_applied - delivery_fee, 0)
-- It lives in one helper, public._goods_commission_base, and all four writers
-- call it. Four copies would be four places to forget.
--
-- THE RATE. One resolver: _resolve_commission_rate (749), everywhere. The two
-- settlement writers still read get_commission_rate (commission_rules), which
-- carries per-account and service-category overrides the resolver cannot
-- express; those stop applying and the resolver's individual and governorate
-- overrides start. The values are identical today — platform merchant 3 and
-- driver 7 in both tables (commission_rates seeded at 749:4220-4223, the
-- commission_rules seed in ci.yml) — so no merchant is charged differently on
-- any path that exists now.
--
-- WHAT DOES CHANGE IN MONEY: a gift order now pays commission on the goods
-- value instead of on the gift-netted obligation, and a couponed order now pays
-- on subtotal minus discount instead of subtotal. Both are the point.
--
-- OUT OF SCOPE, ON PURPOSE: 749's `v_goods_pre := GREATEST(COALESCE(o.subtotal,
-- 0), 0)` in _record_order_settlement is the cash remittance obligation the
-- captain hands over, not a commission base. It still reads the list price on a
-- couponed order, and 881 leaves it exactly as it is - that figure decides what
-- captains pay over, so it is a money decision of its own. It is 886's (#752):
-- that migration moves the obligation to total_amount - delivery_fee, the cash
-- the captain actually holds.
--
-- The functions are patched, not rewritten: each anchor must appear exactly
-- once in the live body, and the postcheck at the end proves every patch
-- landed. 749's own A0 pins showed why — md5(prosrc) does not reproduce from
-- file text, so the guard is the anchor count, read live.

-- ── The one base ───────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._goods_commission_base(p_order uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- The goods value the merchant is paid for: after his own coupon, before the
  -- platform's gift credit. Same figure as 533's inline v_goods_pre and 395's
  -- pre-credit goods. 0 when the order has no pricing on it, so a caller can
  -- fall back to the settled amount it was handed.
  SELECT COALESCE((
    SELECT GREATEST(
             COALESCE(o.total_amount, 0)
           + COALESCE(o.platform_credit_applied, 0)
           - COALESCE(o.delivery_fee, 0), 0)
      FROM public.orders o
     WHERE o.id = p_order), 0);
$function$;
REVOKE ALL ON FUNCTION public._goods_commission_base(uuid) FROM PUBLIC, anon, authenticated;
COMMENT ON FUNCTION public._goods_commission_base(uuid) IS
  '881: merchant commission base = goods after the merchant''s coupon, before the platform gift credit';

-- ── The four writers ───────────────────────────────────────────────────────
DO $p_order$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);$q$;
  v_r1 constant text := $q$  v_rate := public._resolve_commission_rate('driver', o.driver_id, public._driver_region(o.driver_id));$q$;
  v_a2 constant text := $q$      v_gross := COALESCE(o.subtotal, 0);
      v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
  v_r2 constant text := $q$      v_gross := public._goods_commission_base(p_order_id);
      v_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) > 0 THEN
    RAISE NOTICE '881: _record_order_settlement already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '881: _record_order_settlement driver-rate anchor not found exactly once (body drifted)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '881: _record_order_settlement merchant-base anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_new;
  IF position('public._goods_commission_base(p_order_id)' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '881: _record_order_settlement patch did not land';
  END IF;
END $p_order$;

DO $p_ride$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$        v_gross := COALESCE(v_order.subtotal, 0);
        v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
  v_r1 constant text := $q$        v_gross := public._goods_commission_base(v_order.id);
        v_rate := public._resolve_commission_rate('merchant', v_order.merchant_id, public._merchant_region(v_order.merchant_id));$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) > 0 THEN
    RAISE NOTICE '881: _record_delivery_earnings already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '881: _record_delivery_earnings merchant-base anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
  IF position('public._goods_commission_base(v_order.id)' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '881: _record_delivery_earnings patch did not land';
  END IF;
END $p_ride$;

DO $p_direct$
DECLARE
  v_def text; v_new text; v_n int;
BEGIN
  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) > 0 THEN
    RAISE NOTICE '881: _direct_commission_post already patched';
    RETURN;
  END IF;
  -- Every use of COALESCE(o.subtotal, 0) in this function is the merchant
  -- goods base: the rate line that computes v_m, and the two figures on the
  -- platform_commissions row (gross and net). They have to move together - a
  -- row that records the list price while the wallet was debited on the base
  -- is the same disagreement this migration exists to end, one table over.
  -- Replaced by literal rather than by three separate anchors, so a body that
  -- grew a fourth use fails the count instead of being half-patched.
  v_n := (length(v_def) - length(replace(v_def, 'COALESCE(o.subtotal, 0)', '')))
         / length('COALESCE(o.subtotal, 0)');
  IF v_n <> 3 THEN
    RAISE EXCEPTION '881: _direct_commission_post has % uses of COALESCE(o.subtotal, 0), expected exactly 3 (body drifted)', v_n;
  END IF;
  v_new := replace(v_def, 'COALESCE(o.subtotal, 0)', 'public._goods_commission_base(p_order_id)');
  EXECUTE v_new;
  IF position('public._goods_commission_base(p_order_id)' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '881: _direct_commission_post patch did not land';
  END IF;
END $p_direct$;

DO $p_remit$
DECLARE
  v_def text; v_new text;
  v_a0 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;$q$;
  v_r0 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric; v_gross_goods numeric;$q$;
  v_a1 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  v_r1 constant text := $q$  -- 881: the base is the order's gross goods value, not the settled
  -- obligation. p_goods_total survives only as the fallback for an order row
  -- with no pricing on it; a settled shortfall is never the base, because the
  -- commission is on the sale, not on the part of it that was settled.
  IF p_order IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;
  v_gross_goods := public._goods_commission_base(p_order);
  IF v_gross_goods <= 0 THEN
    v_gross_goods := COALESCE(p_goods_total, 0);
  END IF;
  IF v_gross_goods <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  v_a2 constant text := $q$  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;
  v_r2 constant text := $q$  v_mc := round(v_gross_goods * v_mr / 100, 2);$q$;
  v_a4 constant text := $q$  UPDATE public.platform_commissions
     SET status = 'settled',
         fulfilled_at = COALESCE(fulfilled_at, now())
   WHERE reference_type = 'order' AND reference_id = p_order AND status = 'computed';$q$;
  v_r4 constant text := $q$  UPDATE public.platform_commissions
     SET status = 'settled',
         fulfilled_at = COALESCE(fulfilled_at, now())
   WHERE reference_type = 'order' AND reference_id = p_order AND status = 'computed';
  -- 881: the row wins. When this order already carries a commission row, the
  -- amount debited at remittance is that row's amount, not a fresh recompute:
  -- the base moved for orders priced after this migration, and a commission a
  -- merchant has already been shown is not rewritten under him. One order, one
  -- commission figure, the same in the ledger row and in the wallet debit.
  IF EXISTS (SELECT 1 FROM public.platform_commissions pc
              WHERE pc.reference_type = 'order' AND pc.reference_id = p_order) THEN
    SELECT pc.commission_amount, pc.commission_rate INTO v_mc, v_mr
      FROM public.platform_commissions pc
     WHERE pc.reference_type = 'order' AND pc.reference_id = p_order;
  END IF;$q$;
  v_a3 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;
  v_r3 constant text := $q$          'order', p_order, v_gross_goods, v_mr,
          v_mc, v_gross_goods - v_mc, 'EGP', 'settled', now())$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) > 0 THEN
    RAISE NOTICE '881: _749_post_remittance_commissions already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a0, ''))) / length(v_a0) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions guard anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions rate anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions row anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions settle anchor not found exactly once';
  END IF;
  v_new := replace(replace(replace(replace(replace(v_def, v_a0, v_r0), v_a1, v_r1), v_a2, v_r2), v_a3, v_r3), v_a4, v_r4);
  EXECUTE v_new;
  IF position('public._goods_commission_base(p_order)' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions patch did not land';
  END IF;
END $p_remit$;

-- ── Postchecks ─────────────────────────────────────────────────────────────
DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  -- Every writer that charges merchant commission reads the one base.
  IF position('public._goods_commission_base' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_record_order_settlement does not use _goods_commission_base');
  END IF;
  IF position('public._goods_commission_base' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_record_delivery_earnings does not use _goods_commission_base');
  END IF;
  IF position('public._goods_commission_base' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_direct_commission_post does not use _goods_commission_base');
  END IF;
  IF position('public._goods_commission_base' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_749_post_remittance_commissions does not use _goods_commission_base');
  END IF;
  -- and the debit follows the row that already exists for the order
  IF position('881: the row wins' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_749_post_remittance_commissions does not debit what the recorded row says');
  END IF;
  -- No commission BASE reads the list price any more. This checks the base
  -- assignments themselves rather than any mention of subtotal in the body:
  -- 749's `v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0)` in
  -- _record_order_settlement is the cash REMITTANCE OBLIGATION (what the
  -- captain hands over), not a commission base, and 881 deliberately does not
  -- move it - changing it would change what captains remit, which is a money
  -- decision this migration has no authority over.
  IF position('v_gross := COALESCE(o.subtotal, 0)' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0
     OR position('v_gross := COALESCE(v_order.subtotal, 0)' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0
     OR position('COALESCE(o.subtotal, 0)' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'a commission base still reads the list price (orders.subtotal)');
  END IF;
  -- One resolver: no commission path reads the 590 single source.
  IF position('get_commission_rate(' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0
     OR position('get_commission_rate(' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0
     OR position('get_commission_rate(' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'a commission path still reads get_commission_rate (commission_rules)');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '881 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
