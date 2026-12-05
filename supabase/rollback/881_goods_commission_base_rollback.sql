-- Rollback of 881: put the four commission writers back on their old bases and
-- rates, and drop the helper.
--
-- READ THIS FIRST: rolling 881 back restores the defect it fixed. After this
-- runs, the delivery-time platform_commissions row is written on orders.subtotal,
-- the direct model debits the merchant wallet on orders.subtotal, and the
-- remittance charges on the settled (gift-netted) obligation — three figures,
-- and on a gift order the wallet debit and the row disagree by the gift. The
-- rollback is written out in full rather than assembled from the live bodies
-- because the live bodies are the thing being replaced.
--
-- The rate half of 881 goes back too (get_commission_rate for the settlement
-- writers), because a rollback that leaves half a change behind is worse than
-- one that leaves none: the money paths would then disagree about the rate as
-- well as the base.
--
-- Postcheck at the end asserts the old text is back in all four functions.

DO $p_order$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  v_rate := public._resolve_commission_rate('driver', o.driver_id, public._driver_region(o.driver_id));$q$;
  v_r1 constant text := $q$  v_rate := public.get_commission_rate('driver', NULL, v_driver_uid);$q$;
  v_a2 constant text := $q$      v_gross := public._goods_commission_base(p_order_id);
      v_rate := public._resolve_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  v_r2 constant text := $q$      v_gross := COALESCE(o.subtotal, 0);
      v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) = 0 THEN
    RAISE NOTICE '881 rollback: _record_order_settlement is already unpatched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
    RAISE EXCEPTION '881 rollback: _record_order_settlement anchors not found exactly once (body drifted since 881)';
  END IF;
  v_new := replace(replace(v_def, v_a1, v_r1), v_a2, v_r2);
  EXECUTE v_new;
END $p_order$;

DO $p_ride$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$        v_gross := public._goods_commission_base(v_order.id);
        v_rate := public._resolve_commission_rate('merchant', v_order.merchant_id, public._merchant_region(v_order.merchant_id));$q$;
  v_r1 constant text := $q$        v_gross := COALESCE(v_order.subtotal, 0);
        v_rate := public.get_commission_rate('merchant', v_merchant_type, v_merchant_uid);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) = 0 THEN
    RAISE NOTICE '881 rollback: _record_delivery_earnings is already unpatched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '881 rollback: _record_delivery_earnings anchor not found exactly once (body drifted since 881)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
END $p_ride$;

DO $p_direct$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$  v_m := round(public._goods_commission_base(p_order_id) * v_m_rate / 100, 2);$q$;
  v_r1 constant text := $q$  v_m := round(COALESCE(o.subtotal, 0) * v_m_rate / 100, 2);$q$;
BEGIN
  v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) = 0 THEN
    RAISE NOTICE '881 rollback: _direct_commission_post is already unpatched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '881 rollback: _direct_commission_post anchor not found exactly once (body drifted since 881)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
END $p_direct$;

DO $p_remit$
DECLARE
  v_def text; v_new text;
  v_a0 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric; v_gross_goods numeric;$q$;
  v_r0 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;$q$;
  v_a1 constant text := $q$  -- 881: the base is the order's gross goods value, not the settled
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
  v_r1 constant text := $q$  IF p_order IS NULL OR p_goods_total IS NULL OR p_goods_total <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;$q$;
  v_a2 constant text := $q$  v_mc := round(v_gross_goods * v_mr / 100, 2);$q$;
  v_r2 constant text := $q$  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;
  v_a3 constant text := $q$          'order', p_order, v_gross_goods, v_mr,
          v_mc, v_gross_goods - v_mc, 'EGP', 'settled', now())$q$;
  v_r3 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('public._goods_commission_base' in v_def) = 0 THEN
    RAISE NOTICE '881 rollback: _749_post_remittance_commissions is already unpatched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a0, ''))) / length(v_a0) <> 1
     OR (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1
     OR (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1
     OR (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '881 rollback: _749_post_remittance_commissions anchors not found exactly once (body drifted since 881)';
  END IF;
  v_new := replace(replace(replace(replace(v_def, v_a0, v_r0), v_a1, v_r1), v_a2, v_r2), v_a3, v_r3);
  EXECUTE v_new;
END $p_remit$;

-- The helper is 881's, so it goes with it. Nothing else may reference it after
-- the four writers are unpatched; if something does, the DROP fails loudly and
-- that is the correct outcome.
DROP FUNCTION IF EXISTS public._goods_commission_base(uuid);

DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  IF position('public._goods_commission_base' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0
     OR position('public._goods_commission_base' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0
     OR position('public._goods_commission_base' in pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure)) > 0
     OR position('public._goods_commission_base' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, 'a writer still calls _goods_commission_base');
  END IF;
  IF to_regprocedure('public._goods_commission_base(uuid)') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'the helper still exists');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '881 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
