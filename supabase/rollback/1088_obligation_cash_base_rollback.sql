-- 1088 rollback: restore 749's list-subtotal goods obligation.
-- The 886: markers below are a sentinel agreed with the migration file, not a copy of
-- this filename: the number in them is not a live migration and must not be renumbered.
--
-- This puts the bug back. It exists so the change can be undone in one
-- statement, and it is the reason 886's tests name what the captain remits
-- rather than only that a number changed.
--
-- What it does NOT do: it does not touch the merchant commission base (881) or
-- the platform_commissions rows. 886 changed the obligation only.

DO $p_ord$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$        -- 886: the captain remits the cash he is HOLDING - never the
        -- merchant's coupon, never the platform's gift. total_amount is what
        -- the customer actually paid; minus the delivery fee is the captain's
        -- own leg; the gift is netted just below. v_goods therefore lands on
        -- exactly the cash in his hand. 749's subtotal line made him fund a
        -- coupon he never gave, and the platform's gift twice.
        v_goods_pre := GREATEST(
          COALESCE(o.total_amount, 0) + COALESCE(o.platform_credit_applied, 0)
          - COALESCE(o.delivery_fee, 0), 0);$q$;
  v_r1 constant text := $q$        -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
        -- never the 15 EGP delivery fee, never tips. The 395 gift is
        -- still netted below (v_goods = v_goods_pre - v_credit).
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('886: the captain remits the cash he is HOLDING' in v_def) = 0 THEN
    RAISE NOTICE '886 rollback: _record_order_settlement is already unpatched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '886 rollback: _record_order_settlement anchor not found exactly once (body drifted since 886)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
END $p_ord$;

DO $p_ride$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$          -- 886: the captain remits the cash he is HOLDING - never the
          -- merchant's coupon, never the platform's gift. total_amount is what
          -- the customer actually paid; minus the delivery fee is the captain's
          -- own leg; the gift is netted just below. v_goods therefore lands on
          -- exactly the cash in his hand. 749's subtotal line made him fund a
          -- coupon he never gave, and the platform's gift twice.
          v_goods_pre := GREATEST(
            COALESCE(v_order.total_amount, 0) + COALESCE(v_order.platform_credit_applied, 0)
            - COALESCE(v_order.delivery_fee, 0), 0);$q$;
  v_r1 constant text := $q$          -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
          -- never the 15 EGP delivery fee, never tips. The 395 gift is
          -- still netted below (v_goods = v_goods_pre - v_credit).
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('886: the captain remits the cash he is HOLDING' in v_def) = 0 THEN
    RAISE NOTICE '886 rollback: _record_delivery_earnings is already unpatched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '886 rollback: _record_delivery_earnings anchor not found exactly once (body drifted since 886)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
END $p_ride$;

DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  IF position('886: the captain remits the cash he is HOLDING' in
              pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, '_record_order_settlement is still patched');
  END IF;
  IF position('886: the captain remits the cash he is HOLDING' in
              pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, '_record_delivery_earnings is still patched');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '886 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
