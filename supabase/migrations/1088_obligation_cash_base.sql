-- 1088: the captain remits the cash he is holding.
-- The 886: markers below are a sentinel agreed with the rollback file, not a copy of
-- this filename: the number in them is not a live migration and must not be renumbered.
--
-- THE BUG. 749 set the cash goods obligation to the order's list subtotal:
--
--     v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);
--
-- On an order with a merchant coupon that is more than the captain collected.
-- Order: subtotal 100, merchant coupon 10, delivery 15, platform gift 20. The
-- customer pays 85, the captain keeps his 15 delivery fee, so he is holding 70
-- of the customer's cash for goods. 749 made him remit 100 - 20 = 80: ten
-- pounds out of his own pocket for a coupon he never gave. The merchant, who
-- is entitled to 90 after his own coupon, received 80.
--
-- THE FIX. The base is the goods part of what the customer actually paid:
-- total_amount minus the delivery fee, with the 395 gift still netted below
-- (v_goods = v_goods_pre - v_credit). That reproduces every case:
--
--   plain      subtotal 100, coupon  0, delivery 15, gift  0, total 115 -> 100
--   couponed   subtotal 100, coupon 10, delivery 15, gift  0, total 105 ->  90
--   gifted     subtotal 100, coupon  0, delivery 15, gift 20, total  95 ->  80
--   both       subtotal 100, coupon 10, delivery 15, gift 20, total  85 ->  70
--
-- Each equals the cash the captain is holding: what the customer paid, less
-- his own delivery fee. This is also what 395 documented ("settlement uses the
-- pre-credit amount everywhere: total_amount + platform_credit_applied -
-- delivery_fee") before 749 replaced it, and what 528 uses for the direct
-- merchant amount.
--
-- WHAT 749 KEPT, AND THIS KEEPS: the delivery fee is not goods, and tips are
-- not in total_amount. The captain's own leg never enters the obligation.
--
-- THE SENTENCE, so nobody simplifies this back: the captain remits the cash he
-- holds, never the merchant's coupon and never the platform's gift.
--
-- Both writers are patched, the order path and the ride path, by anchor and
-- exactly-once guard, with a postcheck proving each patch landed.

DO $p_ord$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$        -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
        -- never the 15 EGP delivery fee, never tips. The 395 gift is
        -- still netted below (v_goods = v_goods_pre - v_credit).
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
  v_r1 constant text := $q$        -- 886: the captain remits the cash he is HOLDING - never the
        -- merchant's coupon, never the platform's gift. total_amount is what
        -- the customer actually paid; minus the delivery fee is the captain's
        -- own leg; the gift is netted just below. v_goods therefore lands on
        -- exactly the cash in his hand. 749's subtotal line made him fund a
        -- coupon he never gave, and the platform's gift twice.
        v_goods_pre := GREATEST(
          COALESCE(o.total_amount, 0) + COALESCE(o.platform_credit_applied, 0)
          - COALESCE(o.delivery_fee, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('886: the captain remits the cash he is HOLDING' in v_def) > 0 THEN
    RAISE NOTICE '886: _record_order_settlement already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '886: _record_order_settlement goods-base anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
  IF position('COALESCE(o.total_amount, 0) + COALESCE(o.platform_credit_applied, 0)' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886: _record_order_settlement patch did not land';
  END IF;
END $p_ord$;

DO $p_ride$
DECLARE
  v_def text; v_new text;
  v_a1 constant text := $q$          -- 749: goods obligation is the goods subtotal ONLY (§4b/§4n) —
          -- never the 15 EGP delivery fee, never tips. The 395 gift is
          -- still netted below (v_goods = v_goods_pre - v_credit).
          v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0);$q$;
  v_r1 constant text := $q$          -- 886: the captain remits the cash he is HOLDING - never the
          -- merchant's coupon, never the platform's gift. total_amount is what
          -- the customer actually paid; minus the delivery fee is the captain's
          -- own leg; the gift is netted just below. v_goods therefore lands on
          -- exactly the cash in his hand. 749's subtotal line made him fund a
          -- coupon he never gave, and the platform's gift twice.
          v_goods_pre := GREATEST(
            COALESCE(v_order.total_amount, 0) + COALESCE(v_order.platform_credit_applied, 0)
            - COALESCE(v_order.delivery_fee, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('886: the captain remits the cash he is HOLDING' in v_def) > 0 THEN
    RAISE NOTICE '886: _record_delivery_earnings already patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
    RAISE EXCEPTION '886: _record_delivery_earnings goods-base anchor not found exactly once (body drifted)';
  END IF;
  v_new := replace(v_def, v_a1, v_r1);
  EXECUTE v_new;
  IF position('COALESCE(v_order.total_amount, 0) + COALESCE(v_order.platform_credit_applied, 0)' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '886: _record_delivery_earnings patch did not land';
  END IF;
END $p_ride$;

-- ── Postcheck: no goods obligation is left reading the list price ──────────
DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
BEGIN
  IF position('v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0)' in
              pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, '_record_order_settlement still builds the goods obligation from the list subtotal');
  END IF;
  IF position('v_goods_pre := GREATEST(COALESCE(v_order.subtotal, 0), 0)' in
              pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) > 0 THEN
    v_bad := array_append(v_bad, '_record_delivery_earnings still builds the goods obligation from the list subtotal');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '886 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
