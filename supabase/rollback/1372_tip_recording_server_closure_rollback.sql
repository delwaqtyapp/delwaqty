-- 1372 rollback: restore the pre-1372 tip-recording behavior.
--
-- This undoes the server closure of tip recording: driver_record_tip
-- returns to its 749 body (the sole writer of driver_tips_ledger) with
-- EXECUTE granted to authenticated as 749's grants block left it, and
-- rate_ride returns to its 392/424b body (p_tip clamped to [0, fare]
-- and stored on rides.tip). Bodies below are verbatim from 749 and
-- 424b on master b4eb8fe6.
--
-- Rolling back reopens API tip recording, which the Founder correction
-- of 2026-12-12 16:38 EET forbids. Use only to undo 1372 itself, never
-- as a steady state.
--
-- 1372 created no table, trigger or cron job; the two functions it
-- replaced are the whole surface, and both are restored here.

-- ── driver_record_tip: 749 body verbatim ─────────────────────────────────
CREATE OR REPLACE FUNCTION public.driver_record_tip(p_order_id uuid, p_amount numeric, p_source text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_d uuid; v_bal numeric; v_cust uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_source NOT IN ('customer', 'merchant') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_SOURCE');
  END IF;
  -- The caller is the customer (p_source='customer') or the merchant
  -- (p_source='merchant'); the captain is resolved from the order.
  IF p_order_id IS NOT NULL THEN
    SELECT driver_id, user_id INTO v_d, v_cust FROM public.orders WHERE id = p_order_id;
    IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
    IF p_source = 'customer' THEN
      -- 749 fix round: the payer must be the order's customer. orders.user_id
      -- is the customer column (000_baseline orders DDL). The old body did
      -- nothing here, so any signed-in user could tip any order.
      IF v_cust IS DISTINCT FROM auth.uid() THEN
        RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
      END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = (SELECT merchant_id FROM public.orders WHERE id = p_order_id) AND m.owner_user_id = auth.uid()) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- Shop-to-captain tip with no order: the caller must be a merchant; the
    -- captain is the merchant's currently assigned driver — not resolvable
    -- here, so a shop tip always carries an order. Rejected without one.
    RETURN jsonb_build_object('ok', false, 'code', 'ORDER_REQUIRED');
  END IF;
  -- 749 fix round: one tip per (order, source). The unique index is the race
  -- guard; this pre-check (and the catch below) return a clean code instead of
  -- a raw 23505, so a double tap on the tip button is not an error screen.
  IF EXISTS (SELECT 1 FROM public.driver_tips_ledger
              WHERE order_id = p_order_id AND source = p_source) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_TIPPED');
  END IF;
  SELECT COALESCE(sum(amount), 0) INTO v_bal FROM public.driver_tips_ledger WHERE driver_id = v_d;
  BEGIN
    INSERT INTO public.driver_tips_ledger (driver_id, order_id, source, amount, balance_after, reason, actor_id)
    VALUES (v_d, p_order_id, p_source, round(p_amount, 2), v_bal + round(p_amount, 2), 'tip — no commission, ever', auth.uid());
  EXCEPTION WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_TIPPED');
  END;
  RETURN jsonb_build_object('ok', true, 'driver_id', v_d, 'tips_balance', v_bal + round(p_amount, 2));
END;
$function$;

-- ── rate_ride: 424b body verbatim ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.rate_ride(p_ride_id uuid, p_rating integer, p_feedback text DEFAULT NULL::text, p_tip numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_fare numeric;
  v_tip numeric;
  v_pay_method text;
  v_collected_at timestamptz;
  v_status text;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  IF p_rating < 1 OR p_rating > 5 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_RATING');
  END IF;
  SELECT fare, payment_method, cash_collected_at, status
    INTO v_fare, v_pay_method, v_collected_at, v_status
    FROM public.rides WHERE id = p_ride_id AND rider_id = v_uid FOR UPDATE;
  IF v_fare IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_YOUR_RIDE');
  END IF;
  -- Only a completed ride can be rated (matches the RLS predicate).
  IF v_status <> 'completed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'RIDE_NOT_COMPLETED');
  END IF;
  -- A cash ride is rateable only after the cash was collected.
  IF v_pay_method = 'cash' AND v_collected_at IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'CASH_NOT_COLLECTED');
  END IF;
  -- Clamp tip to [0, fare]
  v_tip := COALESCE(p_tip, 0);
  IF v_tip < 0 THEN v_tip := 0; END IF;
  IF v_tip > COALESCE(v_fare, 0) THEN v_tip := COALESCE(v_fare, 0); END IF;

  UPDATE public.rides
     SET rating = p_rating, feedback = p_feedback, tip = v_tip
   WHERE id = p_ride_id AND rider_id = v_uid;
  RETURN jsonb_build_object('ok', true, 'tip', v_tip);
END;
$function$;

-- ACLs as 749 / 424b left them.
REVOKE ALL ON FUNCTION public.driver_record_tip(uuid, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_record_tip(uuid, numeric, text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.rate_ride(uuid, integer, text, numeric) FROM PUBLIC, anon;

COMMENT ON FUNCTION public.driver_record_tip(uuid, numeric, text) IS NULL;
COMMENT ON FUNCTION public.rate_ride(uuid, integer, text, numeric) IS NULL;
