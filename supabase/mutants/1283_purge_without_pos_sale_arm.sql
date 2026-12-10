-- MUTANT for 1283: put `admin_purge_demo_merchant` back to its two-armed commission delete.
--
-- Breaks: supabase/migrations/1283_pos_purge_clears_pos_sale_commissions.sql
-- Turns red: supabase/tests/1283_pos_purge_clears_pos_sale_commissions_test.sql, the final assertion,
--            with '1283: the POS sale is gone and its commission row is still here'.
-- It must NOT go red on 'the purge refused' or on 'pos_sales rows survived': those would mean the
-- fixture broke rather than the fix. Apply after 1283, before the test. The SQL below is the rollback
-- body unchanged: the mutant and the rollback are the same substitution, which is why the rollback's
-- own header says it restores the leak.
DO $pre$
DECLARE v_src text;
BEGIN
  IF to_regprocedure('public.admin_purge_demo_merchant(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1283 rollback: admin_purge_demo_merchant(uuid,text) is missing';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid='public.admin_purge_demo_merchant(uuid,text)'::regprocedure;
  IF position('reference_type = ''pos_sale''' in v_src) = 0 THEN
    RAISE EXCEPTION '1283 rollback: the installed body has no pos_sale arm, so 1283 is not applied here and this rollback has nothing to undo';
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.admin_purge_demo_merchant(
  p_merchant_id uuid, p_confirm_name text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant public.merchants%rowtype;
  v_n integer;
  v_counts jsonb := '{}'::jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO v_merchant FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_merchant.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF NOT coalesce(v_merchant.is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF p_confirm_name IS NULL OR btrim(p_confirm_name) IS DISTINCT FROM v_merchant.name THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CONFIRM_MISMATCH');
  END IF;
  IF EXISTS (SELECT 1 FROM public.orders
              WHERE merchant_id = p_merchant_id
                AND status IN ('pending','confirmed','preparing','ready','delivering')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'LIVE_ORDERS');
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_payout_requests
              WHERE merchant_id = p_merchant_id AND status = 'approved') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'APPROVED_PAYOUT');
  END IF;
  IF EXISTS (SELECT 1 FROM public.wallet_transactions wt
              WHERE wt.reference_id IN
                    (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
                 OR wt.reference_id IN
                    (SELECT id FROM public.refund_requests
                      WHERE order_id IN
                        (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'WALLET_MOVEMENT');
  END IF;

  -- Order-linked rows first (children before parents; no FKs exist, so this
  -- is logical order, not constraint order).
  DELETE FROM public.chat_messages
   WHERE room_id IN (SELECT id FROM public.chat_rooms
                      WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_messages', v_n);
  DELETE FROM public.chat_rooms
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('chat_rooms', v_n);
  DELETE FROM public.delivery_handoff_challenges
   WHERE ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('handoff_challenges', v_n);
  DELETE FROM public.delivery_incidents
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('incidents', v_n);
  DELETE FROM public.driver_delay_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('delay_events', v_n);
  DELETE FROM public.driver_earnings
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('driver_earnings', v_n);
  DELETE FROM public.order_edit_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('edit_events', v_n);
  DELETE FROM public.refusal_events
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refusal_events', v_n);
  DELETE FROM public.complaints
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('complaints', v_n);
  UPDATE public.drivers SET current_delivery_id = NULL
   WHERE current_delivery_id IN (SELECT id FROM public.rides
                                  WHERE merchant_id = p_merchant_id
                                     OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('drivers_cleared', v_n);
  DELETE FROM public.order_dispatch
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('dispatch', v_n);
  DELETE FROM public.order_tracking
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('tracking', v_n);
  DELETE FROM public.order_items
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('order_items', v_n);
  DELETE FROM public.refund_requests
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('refund_requests', v_n);
  DELETE FROM public.payment_transactions
   WHERE order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payment_transactions', v_n);
  DELETE FROM public.platform_commissions
   WHERE (reference_type = 'order'
          AND reference_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id))
      OR (reference_type = 'ride'
          AND reference_id IN (SELECT id FROM public.rides
                                WHERE merchant_id = p_merchant_id
                                   OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('commissions', v_n);
  DELETE FROM public.driver_obligations
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id)
      OR ride_id IN (SELECT id FROM public.rides
                      WHERE merchant_id = p_merchant_id
                         OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('obligations', v_n);
  DELETE FROM public.rides
   WHERE merchant_id = p_merchant_id
      OR order_id IN (SELECT id FROM public.orders WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('rides', v_n);
  DELETE FROM public.merchant_ledger WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('ledger', v_n);
  DELETE FROM public.merchant_payout_requests WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('payout_requests', v_n);
  DELETE FROM public.pos_sales WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('pos_sales', v_n);
  DELETE FROM public.favorites
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('favorites', v_n);
  DELETE FROM public.reviews
   WHERE merchant_id = p_merchant_id
      OR product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reviews', v_n);
  DELETE FROM public.product_modifier_options
   WHERE group_id IN (SELECT id FROM public.product_modifier_groups
                       WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id));
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_options', v_n);
  DELETE FROM public.product_modifier_groups
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifier_groups', v_n);
  DELETE FROM public.product_modifiers
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('modifiers', v_n);
  DELETE FROM public.pos_stock_moves WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('stock_moves', v_n);
  DELETE FROM public.pos_price_history WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('price_history', v_n);
  DELETE FROM public.products WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('products', v_n);
  DELETE FROM public.coupons WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('coupons', v_n);
  DELETE FROM public.offers WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('offers', v_n);
  DELETE FROM public.branches WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('branches', v_n);
  DELETE FROM public.catalog_categories WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('categories', v_n);
  DELETE FROM public.delivery_zones WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('zones', v_n);
  DELETE FROM public.working_hours WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('hours', v_n);
  DELETE FROM public.restaurant_settings WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('restaurant_settings', v_n);
  DELETE FROM public.merchant_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('profiles', v_n);
  DELETE FROM public.provider_business_profiles WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('business_profiles', v_n);
  DELETE FROM public.reservations WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('reservations', v_n);
  DELETE FROM public.orders WHERE merchant_id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('orders', v_n);
  DELETE FROM public.merchants WHERE id = p_merchant_id;
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('merchants', v_n);

  PERFORM public.write_audit('ADMIN_DEMO_MERCHANT_PURGED', 'merchants', p_merchant_id::text,
    jsonb_build_object('name', v_merchant.name, 'deleted', v_counts));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'deleted', v_counts);
END $$;

DO $post$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid='public.admin_purge_demo_merchant(uuid,text)'::regprocedure;
  IF position('reference_type = ''pos_sale''' in v_src) > 0 THEN
    RAISE EXCEPTION '1283 rollback postcheck failed: the body still carries the pos_sale commission arm';
  END IF;
END
$post$;

NOTIFY pgrst, 'reload schema';
