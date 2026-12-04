-- 726: demo-shop removal tool — BOTH hide and delete (owner decisions
-- 2026-12-04 08:01 "remove demo shops completely" + 2026-12-04 18:30:15 EET
-- D-84 «اعمل الاختيارين» — BOTH options; scope resolution 2026-12-05 01:31
-- EET: the hide option lives IN 726, not a separate follow-up migration).
-- The admin panel must be able to remove demo shops COMPLETELY; the owner
-- cleans them himself from the owner account when real operation starts.
-- The old admin_delete_merchant (523) only deletes a shop with no dependents:
-- it raises merchant_has_dependents for any shop with orders and only disables
-- ordered products. This adds:
--   merchants.is_demo  boolean, DEFAULT false.
--   admin_set_merchant_demo()  owner-only mark/unmark.
--   admin_purge_demo_merchant()  owner-only complete purge of a demo shop:
--     the merchant row, its products (+ modifiers, inventory, favorites,
--     POS stock moves and price history), offers, coupons, branches,
--     categories, zones, hours, settings, profiles, reservations, reviews,
--     POS sales, ledger, payout requests, and its orders (+ items, tracking,
--     dispatch, refunds, payments, commissions, chat, incidents, handoff
--     challenges, obligations, rides, delay events, earnings, edit/refusal
--     events, complaints). A driver whose current delivery is a shop ride
--     keeps their driver row — only the pointer is cleared.
--   merchants.is_demo_hidden  boolean NOT NULL DEFAULT false (no backfill:
--     every existing demo shop starts visible).
--   admin_hide_demo_merchant() / admin_restore_demo_merchant()  owner-only
--     reversible hide / restore of a demo shop. Hiding never purges: the row
--     survives and restore brings it back. A hidden shop is still a demo
--     shop, so the purge guards apply unchanged — purging a hidden shop is
--     allowed, and a purged shop can never be restored (restore of a missing
--     row answers NOT_DEMO).
--   merchants_public excludes hidden demo shops, so a hidden shop disappears
--     from browse/search/storefront exactly like a deleted one. The view
--     definition below is 673's pinned live shape (busy_until expression from
--     526 + fulfillment_type from 672/673) plus the hide WHERE term only;
--     the flag itself is NOT selected — customers never see it.
-- Guards (the purge refuses, it never half-deletes):
--   * the caller must be the owner (_is_owner_uid); anyone else gets FORBIDDEN.
--   * the shop must be flagged is_demo, else NOT_DEMO.
--   * p_confirm_name must equal the shop name exactly, else CONFIRM_MISMATCH.
--   * no live orders (pending/confirmed/preparing/ready/delivering), else LIVE_ORDERS.
--   * no approved payout requests, else APPROVED_PAYOUT.
--   * no wallet_transactions referencing a shop order or one of its refund
--     requests, else WALLET_MOVEMENT (money touched a wallet — finance must
--     review by hand; the purge never rewrites money history).
-- Guards (hide / restore refuse the same way):
--   * the caller must be the owner (_is_owner_uid); anyone else gets FORBIDDEN.
--   * the shop must be flagged is_demo, else NOT_DEMO (a missing row also
--     answers NOT_DEMO — there is nothing to hide or restore).
--   * hide of an already-hidden shop answers ALREADY_HIDDEN.
--   * restore of a visible shop answers NOT_HIDDEN.
--   Every hide/restore writes an audit row (DEMO_SHOP_HIDDEN / DEMO_SHOP_RESTORED).
-- Left alone on purpose: the merchant owner's user row (they may own other
-- shops); per-user notifications (jsonb order references, not shop data);
-- storage files (product images, logos) — a storage cleanup is a follow-up,
-- see ADR-143. admin_list_merchants returns SETOF merchants (m.*, 371), so the
-- new is_demo and is_demo_hidden columns flow to the admin list with no RPC
-- change (verified against 371 at build time).
-- Re-runnable. No top-level BEGIN/COMMIT.

ALTER TABLE public.merchants
  ADD COLUMN IF NOT EXISTS is_demo boolean NOT NULL DEFAULT false;

ALTER TABLE public.merchants
  ADD COLUMN IF NOT EXISTS is_demo_hidden boolean NOT NULL DEFAULT false;

-- merchants_public: hidden demo shops are invisible to customers.
-- Drift gate: the definition below is 673's pinned live shape (22 columns
-- incl. the 526 busy_until expression + fulfillment_type) plus the hide
-- WHERE term only. Abort unless the current view is that shape (or the
-- hide term is already in — re-run); re-pin with the migrations keeper
-- if prod drifted. Live prod viewdef could NOT be re-measured at build
-- time (no DB access); the shape is taken from 673 on the #571 branch.
DO $viewgate726$
BEGIN
  IF pg_get_viewdef('public.merchants_public'::regclass, true)
       NOT LIKE '%is_demo_hidden%'
     AND (pg_get_viewdef('public.merchants_public'::regclass, true)
            NOT LIKE '%fulfillment_type%'
          OR pg_get_viewdef('public.merchants_public'::regclass, true)
            NOT LIKE '%busy_until%') THEN
    RAISE EXCEPTION '726 abort: merchants_public drifted from the pinned 673 shape; re-pin with the migrations keeper';
  END IF;
END
$viewgate726$;
CREATE OR REPLACE VIEW public.merchants_public
WITH (security_barrier = true) AS
SELECT id, name, type, status, description, logo_url, cover_url, phone,
       address, latitude, longitude, rating, total_reviews, total_orders,
       delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active'
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

CREATE OR REPLACE FUNCTION public.admin_set_merchant_demo(
  p_merchant_id uuid, p_is_demo boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_is_demo IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  SELECT name INTO v_name FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF v_name IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  UPDATE public.merchants SET is_demo = p_is_demo, updated_at = now()
   WHERE id = p_merchant_id;
  PERFORM public.write_audit('ADMIN_MERCHANT_DEMO_SET', 'merchants', p_merchant_id::text,
    jsonb_build_object('is_demo', p_is_demo, 'name', v_name));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'is_demo', p_is_demo);
END $$;

CREATE OR REPLACE FUNCTION public.admin_hide_demo_merchant(
  p_merchant_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_is_demo boolean;
  v_hidden boolean;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT name, is_demo, is_demo_hidden INTO v_name, v_is_demo, v_hidden
    FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND OR NOT COALESCE(v_is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF COALESCE(v_hidden, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_HIDDEN');
  END IF;
  UPDATE public.merchants SET is_demo_hidden = true, updated_at = now()
   WHERE id = p_merchant_id;
  PERFORM public.write_audit('DEMO_SHOP_HIDDEN', 'merchants', p_merchant_id::text,
    jsonb_build_object('is_demo_hidden', true, 'name', v_name));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'is_demo_hidden', true);
END $$;

CREATE OR REPLACE FUNCTION public.admin_restore_demo_merchant(
  p_merchant_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_is_demo boolean;
  v_hidden boolean;
BEGIN
  IF v_uid IS NULL OR NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT name, is_demo, is_demo_hidden INTO v_name, v_is_demo, v_hidden
    FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND OR NOT COALESCE(v_is_demo, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_DEMO');
  END IF;
  IF NOT COALESCE(v_hidden, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_HIDDEN');
  END IF;
  UPDATE public.merchants SET is_demo_hidden = false, updated_at = now()
   WHERE id = p_merchant_id;
  PERFORM public.write_audit('DEMO_SHOP_RESTORED', 'merchants', p_merchant_id::text,
    jsonb_build_object('is_demo_hidden', false, 'name', v_name));
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'is_demo_hidden', false);
END $$;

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
  DELETE FROM public.product_inventory
   WHERE product_id IN (SELECT id FROM public.products WHERE merchant_id = p_merchant_id);
  GET DIAGNOSTICS v_n = ROW_COUNT; v_counts := v_counts || jsonb_build_object('inventory', v_n);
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

REVOKE ALL ON FUNCTION public.admin_set_merchant_demo(uuid, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_purge_demo_merchant(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_hide_demo_merchant(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_restore_demo_merchant(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_demo(uuid, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_purge_demo_merchant(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_hide_demo_merchant(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_restore_demo_merchant(uuid) TO authenticated;

DO $verify726$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name = 'is_demo') THEN
    RAISE EXCEPTION '726 verify: merchants.is_demo missing';
  END IF;
  IF to_regprocedure('public.admin_set_merchant_demo(uuid,boolean)') IS NULL THEN
    RAISE EXCEPTION '726 verify: admin_set_merchant_demo is missing';
  END IF;
  IF to_regprocedure('public.admin_purge_demo_merchant(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '726 verify: admin_purge_demo_merchant is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'merchants'
                    AND column_name = 'is_demo_hidden') THEN
    RAISE EXCEPTION '726 verify: merchants.is_demo_hidden missing';
  END IF;
  IF to_regprocedure('public.admin_hide_demo_merchant(uuid)') IS NULL THEN
    RAISE EXCEPTION '726 verify: admin_hide_demo_merchant is missing';
  END IF;
  IF to_regprocedure('public.admin_restore_demo_merchant(uuid)') IS NULL THEN
    RAISE EXCEPTION '726 verify: admin_restore_demo_merchant is missing';
  END IF;
  IF pg_get_viewdef('public.merchants_public'::regclass, true)
       NOT LIKE '%is_demo_hidden%' THEN
    RAISE EXCEPTION '726 verify: merchants_public does not exclude hidden demo shops';
  END IF;
END
$verify726$;
