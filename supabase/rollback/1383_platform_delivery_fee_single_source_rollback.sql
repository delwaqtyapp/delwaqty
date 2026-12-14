-- Rollback for 1383_platform_delivery_fee_single_source.sql.
-- Restores the pre-1383 bodies by reversing each anchored surgery (the
-- 706 2-arg delivery_price_propose is recreated verbatim), the 726
-- merchants_public shape, and drops the pricing rules, the resolver,
-- the food_delivery write guard, the mirror and the reader last (the
-- view and bodies stop calling them first).
--
-- What rollback does NOT restore:
--   * merchants.delivery_fee values. 1383 backfilled every row to its
--     resolved base price, so the per-merchant values that existed
--     before are gone from the column. An old value is recoverable only
--     where an audit_log MERCHANT_DELIVERY_POLICY_UPDATE before-image
--     exists; a merchant whose fee was never set through the policy
--     RPCs has no before-image. After this rollback every merchant
--     prices at the value the column holds until an admin sets
--     per-merchant fees again.
--   * The direct-payment limits the owner had set before 1383. They are
--     reset to NULL here, so direct quotes refuse FEE_LIMITS_NOT_SET
--     until the owner sets limits again - safe while direct payment is
--     OFF platform-wide.
--   * Scoped pricing rules written while 1383 was live (the table is
--     dropped). Orders written while 1383 was live keep their stored
--     delivery_fee; nothing here reprices history.
-- Rolling back also restores the 941 referral free-delivery waiver in
-- create_order: that is the pre-1383 body, and the waiver stays live
-- until 1383 (or its successor) is applied again.
-- The server-distance machinery (delivery_distance_cache,
-- delivery_distance_failures, _google_road_km, _delivery_auto_final_fee,
-- _delivery_distance_log_failure) and the checkout quotes
-- (delivery_fee_quotes, quote_delivery_fee, _delivery_charge_fee)
-- are dropped with the resolver. The
-- pg_net extension is dropped only when 1383 created it (its extension
-- comment carries the 1383 flag); a pg_net that pre-existed 1383 is
-- left installed. Cached distances and failure rows are dropped with
-- their tables - they are operational data, not order history.
-- No top-level BEGIN/COMMIT (applier wraps). Re-runnable.

-- ─── 13'. merchants_public back to the 726+1355 shape ─────────────────────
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
   AND type <> 'pharmacy'
   AND NOT (COALESCE(is_demo, false) AND COALESCE(is_demo_hidden, false));
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

-- ─── 5'. create_order: merchant fee + 941 waiver restored ────────────────
DO $rb1383co$
DECLARE
  v_oid oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def text;
  v_new text;
  v_fee_new text := E'  v_delivery_fee := public._delivery_charge_fee(p_merchant_id, p_delivery_latitude::double precision, p_delivery_longitude::double precision); -- 1383: the admin-priced fee, capped at the customer''s confirmed quote; the customer pays it and the captain takes it\n';
  v_fee_old text := E'  v_delivery_fee := coalesce(v_merchant.delivery_fee, 0);\n';
  v_waiver_new text := $w1383$  -- 1383: the 941 referral free-delivery waiver is retired with the
  -- referral feature (owner decision 2026-12-09; client removed in #1889).
  -- The delivery fee is the admin-priced resolved fee on every order: a
  -- waived fee pays the captain nothing for the trip.
$w1383$;
  v_waiver_old text := $w941$  -- 941: referral free weekly delivery — one order per ISO week, first 50
  -- inviters, every invitee ordered within their first month, 30-day window.
  -- Checked twice (once before the lock, once under it) so two concurrent
  -- checkouts cannot both spend the same week. Silent: the inviter is never
  -- told why the benefit is off.
  if v_delivery_fee > 0 and public.referral_weekly_free_available(v_uid) then
    perform pg_advisory_xact_lock(hashtext('referral_free:' || v_uid::text));
    if public.referral_weekly_free_available(v_uid) then
      v_delivery_fee := 0;
      v_referral_free := true;
    end if;
  end if;

$w941$;
  v_usage_old text := $u941$    if v_referral_free then
      insert into public.referral_free_deliveries (inviter_id, order_id, week_start)
      values (v_uid, v_order_id, date_trunc('week', now())::date);
    end if;
$u941$;
  v_ret_anchor text := E'    returning id into v_order_id;\n';
  v_decl_anchor text := E'  v_delivery_fee numeric := 0;\n';
  v_decl_old text := E'  v_referral_free boolean := false;\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: the 12-arg create_order is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: create_order is not patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_fee_new, ''))) / length(v_fee_new) <> 1 THEN
    RAISE EXCEPTION '1383 rollback: create_order fee anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_waiver_new, ''))) / length(v_waiver_new) <> 1 THEN
    RAISE EXCEPTION '1383 rollback: create_order waiver anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_ret_anchor, ''))) / length(v_ret_anchor) <> 1 THEN
    RAISE EXCEPTION '1383 rollback: create_order returning anchor not found exactly once - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_decl_anchor, ''))) / length(v_decl_anchor) <> 1 THEN
    RAISE EXCEPTION '1383 rollback: create_order declare anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_fee_new, v_fee_old);
  v_new := replace(v_new, v_waiver_new, v_waiver_old);
  v_new := replace(v_new, v_ret_anchor, v_ret_anchor || v_usage_old);
  v_new := replace(v_new, v_decl_anchor, v_decl_anchor || v_decl_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('v_merchant.delivery_fee' in v_def) = 0
     OR position('referral_weekly_free_available' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: create_order was not restored';
  END IF;
  IF position('v_referral_free boolean := false' in v_def) = 0
     OR position('insert into public.referral_free_deliveries' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: create_order waiver declaration or usage insert was not restored';
  END IF;
END
$rb1383co$;

-- ─── 6'. dispatch fare floor restored ────────────────────────────────────
DO $rb1383dc$
DECLARE
  v_oid oid := to_regprocedure('public._cashier_order_dispatch_core(uuid)');
  v_def text;
  v_src text;
  v_fare_new text := '      COALESCE(NULLIF(v_order.delivery_fee, 0), public.resolve_delivery_fee(v_order.merchant_id, v_order.delivery_latitude::double precision, v_order.delivery_longitude::double precision)), -- 1383: the fare is the fee the customer paid (F2: a stored fee stands); the resolver only when a pre-1383 order stored no fee';
  v_fare_old text := '      GREATEST(COALESCE(v_order.delivery_fee, v_merchant.delivery_fee, 20), 15),';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: _cashier_order_dispatch_core(uuid) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: dispatch core is not patched';
    RETURN;
  END IF;
  v_src := pg_get_functiondef(v_oid);
  v_src := replace(v_src, v_fare_new, v_fare_old);
  EXECUTE v_src;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('v_merchant.delivery_fee, 20' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: dispatch fare was not restored';
  END IF;
END
$rb1383dc$;

-- ─── 7'. delivery_price_accept surcharge and cap restored ────────────────
DO $rb1383pa$
DECLARE
  v_oid oid := to_regprocedure('public.delivery_price_accept(uuid)');
  v_def text;
  v_new text;
  v_new_anchor text := E'  -- 1383: the preserved surcharge is what the order carries above the\n  -- admin-priced resolved fee (the 673 multi-store +5), not above a\n  -- per-merchant fee.\n  v_surcharge := GREATEST(COALESCE(o.delivery_fee, 0) - public.resolve_delivery_fee(o.merchant_id, o.delivery_latitude::double precision, o.delivery_longitude::double precision), 0);';
  v_old text := E'  SELECT m.delivery_fee INTO v_merchant_fee FROM public.merchants m WHERE m.id = o.merchant_id;\n  v_surcharge := GREATEST(COALESCE(o.delivery_fee, 0) - COALESCE(v_merchant_fee, 0), 0);';
  v_fee_new text := E'  v_fee := round(o.delivery_price_proposed + v_surcharge, 2);\n  -- 1383: the checkout fee is final. The agreement confirms it and\n  -- never raises the order total above the checkout total: for every\n  -- order stored at 15 or more (every post-1383 order) the agreed fee\n  -- is capped at the stored checkout fee. Pre-1383 orders stored\n  -- under 15 keep the legacy agreement path (F2).\n  IF COALESCE(o.delivery_fee, 0) >= 15 THEN\n    v_fee := LEAST(v_fee, o.delivery_fee);\n  END IF;\n';
  v_fee_old text := E'  v_fee := round(o.delivery_price_proposed + v_surcharge, 2);\n';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: delivery_price_accept(uuid) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: delivery_price_accept is not patched';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_fee_new, ''))) / length(v_fee_new) <> 1 THEN
    RAISE EXCEPTION '1383 rollback: delivery_price_accept cap anchor not found exactly once - body drifted, re-pin';
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_new_anchor, v_old);
  v_new := replace(v_new, v_fee_new, v_fee_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('COALESCE(v_merchant_fee' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: delivery_price_accept was not restored';
  END IF;
  IF position('LEAST(v_fee, o.delivery_fee)' in v_def) > 0 THEN
    RAISE EXCEPTION '1383 rollback: the checkout-fee cap survived in delivery_price_accept';
  END IF;
END
$rb1383pa$;

-- ─── 8'. delivery_price_propose back to the 706 2-arg body ───────────────
DROP FUNCTION IF EXISTS public.delivery_price_propose(uuid, numeric, numeric);
CREATE OR REPLACE FUNCTION public.delivery_price_propose(p_order_id uuid, p_price numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_mode text;
  v_manual numeric;
  v_price numeric;
  v_km numeric;
  v_quote jsonb;
  v_est numeric;
  v_mlat numeric;
  v_mlng numeric;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'UNAUTHENTICATED');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NOT_FOUND');
  END IF;
  IF NOT (public.is_merchant_owner(o.merchant_id) OR public._is_owner_uid(v_uid)) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORBIDDEN');
  END IF;
  IF o.status IN ('pending', 'cancelled', 'delivered') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'INVALID_STATE');
  END IF;
  IF o.delivery_price_status = 'agreed' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_AGREED');
  END IF;
  IF o.status IN ('picked_up', 'in_transit') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_TOO_LATE');
  END IF;
  IF o.driver_id IS NULL AND NOT EXISTS (
       SELECT 1 FROM public.rides r
        WHERE r.order_id = p_order_id AND r.driver_id IS NOT NULL
          AND r.status IN ('matched', 'arrived')) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'DELIVERY_NOT_ASSIGNED');
  END IF;

  SELECT s.delivery_pricing_mode, s.manual_delivery_price_egp
    INTO v_mode, v_manual
    FROM public.platform_settings s WHERE s.id = 'default';
  IF v_mode = 'manual' THEN
    v_price := v_manual;
  ELSE
    IF p_price IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_REQUIRED');
    END IF;
    SELECT m.latitude, m.longitude INTO v_mlat, v_mlng
      FROM public.merchants m WHERE m.id = o.merchant_id;
    IF v_mlat IS NULL OR v_mlng IS NULL
       OR o.delivery_latitude IS NULL OR o.delivery_longitude IS NULL THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
    END IF;
    v_km := public.haversine_km(
      v_mlat::float8, v_mlng::float8,
      o.delivery_latitude::float8, o.delivery_longitude::float8)::numeric;
    v_quote := public.estimate_delivery_fee('food_delivery', v_km, 1.0, 'standard');
    IF NOT COALESCE((v_quote ->> 'success')::boolean, false) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICING_UNAVAILABLE');
    END IF;
    v_est := (v_quote ->> 'fee')::numeric;
    IF p_price < v_est OR p_price > 3 * v_est OR p_price <= 0 OR p_price > 500 THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'PRICE_OUT_OF_RANGE');
    END IF;
    v_price := round(p_price, 2);
  END IF;

  UPDATE public.orders
     SET delivery_price_status = 'proposed',
         delivery_price_proposed = v_price,
         delivery_price_proposed_at = now(),
         delivery_price_proposed_by = v_uid,
         updated_at = now()
   WHERE id = p_order_id;
  PERFORM public.write_audit('DELIVERY_PRICE_PROPOSED', 'order', p_order_id::text,
                             jsonb_build_object('price', v_price, 'mode', v_mode));
  RETURN jsonb_build_object('ok', true, 'price', v_price, 'mode', v_mode, 'status', 'proposed');
END;
$function$;
REVOKE ALL ON FUNCTION public.delivery_price_propose(uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_price_propose(uuid, numeric) TO authenticated;

-- ─── 9'. admin_save bounds restored ──────────────────────────────────────
DO $rb1383as$
DECLARE
  v_oid oid := to_regprocedure('public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])');
  v_def text;
  v_new text;
  v_bounds_new text := $b$  -- 1383: the per-merchant fee bounds are gone with the fee itself;
  -- setting or clearing a fee is refused above, before the
  -- nothing-to-change check (a fee-only call is a refusal, not an
  -- empty change).$b$;
  v_bounds_old text := $b$  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;$b$;
  v_policy_new text := $b$  -- 1383: the type refusal keeps its precedence over the fee refusal
  -- below (the original check further down stays as the same guard).
  IF p_fulfillment_type IS NOT NULL AND p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;
  -- 1383: the delivery fee is admin-priced (scoped rules / automatic
  -- rate / default), never per-merchant. Setting one here is refused
  -- instead of stored-and-ignored; passing the resolved base price
  -- itself changes nothing (a stale client sending it alongside real
  -- fields still lands those fields).
  IF p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(p_merchant_id) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced (% EGP for this shop) and cannot be set per merchant', public.resolve_base_delivery_fee(p_merchant_id);
  END IF;
  IF 'delivery_fee' = ANY(v_clear) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced and cannot be cleared per merchant';
  END IF;
  -- 1383: a delivery-fee parameter no longer counts as a policy change.
  v_has_policy := p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;$b$;
  v_policy_old text := $b$  v_has_policy := p_delivery_fee IS NOT NULL
                  OR p_min_order IS NOT NULL
                  OR p_delivery_time_min IS NOT NULL
                  OR cardinality(v_clear) > 0;$b$;
  v_write_new text := '         delivery_fee      = public.resolve_base_delivery_fee(p_merchant_id),';
  v_write_old text := $b$         delivery_fee      = CASE WHEN 'delivery_fee' = ANY(v_clear) THEN NULL
                                  ELSE COALESCE(p_delivery_fee, delivery_fee) END,$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: the 7-arg admin_save_merchant_delivery_policy is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: admin_save is not patched';
    RETURN;
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_bounds_new, v_bounds_old);
  v_new := replace(v_new, v_policy_new, v_policy_old);
  v_new := replace(v_new, v_write_new, v_write_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('Delivery fee must be between 0 and 500' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: admin_save was not restored';
  END IF;
  IF position('v_has_policy := p_delivery_fee IS NOT NULL' in v_def) = 0
     OR position('COALESCE(p_delivery_fee, delivery_fee)' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: admin_save policy or write arm was not restored';
  END IF;
END
$rb1383as$;

-- ─── 10'. admin_update bounds restored ───────────────────────────────────
DO $rb1383au$
DECLARE
  v_oid oid := to_regprocedure('public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)');
  v_def text;
  v_new text;
  v_bounds_new text := $b$  -- 1383: the delivery fee is admin-priced (see the admin_save arm);
  -- a per-merchant fee is refused, not stored.
  IF p_delivery_fee IS NOT NULL AND p_delivery_fee IS DISTINCT FROM public.resolve_base_delivery_fee(p_merchant_id) THEN
    RAISE EXCEPTION 'DELIVERY_FEE_FIXED: the delivery fee is admin-priced (% EGP for this shop) and cannot be set per merchant', public.resolve_base_delivery_fee(p_merchant_id);
  END IF;$b$;
  v_bounds_old text := $b$  IF p_delivery_fee IS NOT NULL AND (p_delivery_fee < 0 OR p_delivery_fee > 500) THEN
    RAISE EXCEPTION 'Delivery fee must be between 0 and 500';
  END IF;$b$;
  v_write_new text := '     SET delivery_fee      = public.resolve_base_delivery_fee(p_merchant_id),';
  v_write_old text := '     SET delivery_fee      = COALESCE(p_delivery_fee, delivery_fee),';
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1383 rollback: admin_update_merchant_delivery_policy is absent';
    RETURN;
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: admin_update is not patched';
    RETURN;
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_bounds_new, v_bounds_old);
  v_new := replace(v_new, v_write_new, v_write_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('Delivery fee must be between 0 and 500' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: admin_update was not restored';
  END IF;
  IF position('COALESCE(p_delivery_fee, delivery_fee)' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: admin_update write arm was not restored';
  END IF;
END
$rb1383au$;

-- ─── 11'. update_my_storefront restored ──────────────────────────────────
DO $rb1383sf$
DECLARE
  v_sig text;
  v_oid oid;
  v_def text;
  v_new text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer,boolean,text)',
    'public.update_my_storefront(text,text,text,text,text,text,double precision,double precision,numeric,numeric,integer)'
  ] LOOP
    v_oid := to_regprocedure(v_sig);
    IF v_oid IS NULL THEN
      CONTINUE;
    END IF;
    SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
    IF position('1383:' in v_def) = 0 THEN
      CONTINUE;
    END IF;
    v_new := pg_get_functiondef(v_oid);
    v_new := replace(v_new, 'p_delivery_fee IS DISTINCT FROM public._delivery_fee_display(m.id)',
                     'p_delivery_fee IS DISTINCT FROM m.delivery_fee');
    v_new := replace(v_new, 'public._delivery_fee_display(id) /* 1383: mirror, never a merchant-set price */',
                     'COALESCE(p_delivery_fee, delivery_fee)');
    EXECUTE v_new;
    SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
    IF position('IS DISTINCT FROM m.delivery_fee' in v_def) = 0 THEN
      RAISE EXCEPTION '1383 rollback: % was not restored', v_sig;
    END IF;
    IF position('COALESCE(p_delivery_fee, delivery_fee)' in v_def) = 0 THEN
      RAISE EXCEPTION '1383 rollback: % write arm was not restored', v_sig;
    END IF;
  END LOOP;
END
$rb1383sf$;

-- ─── 12'. direct payment unbound; limits back to unset ───────────────────
DO $rb1383dp$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_propose_delivery_fee(uuid,numeric)');
  v_def text;
  v_new text;
  v_new_anchor text := $b$  -- 1383: a direct quote is the admin-priced resolved fee or it is
  -- refused. The 15 minimum binds here too (owner 2026-12-12); the
  -- stored limits remain a legacy guardrail, the resolver governs.
  -- A NULL p_fee proposes the resolved fee itself: the merchant
  -- confirms the admin price, he does not set one.
  v_resolved := public.resolve_delivery_fee(
    o.merchant_id, o.delivery_latitude::double precision,
    o.delivery_longitude::double precision);
  v_fee := COALESCE(round(p_fee, 2), v_resolved);
  IF v_fee IS DISTINCT FROM v_resolved THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_OUT_OF_RANGE', 'min', v_resolved, 'max', v_resolved);
  END IF;$b$;
  v_old text := $b$  IF p_fee IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_FEE'); END IF;
  v_fee := round(p_fee, 2);
  IF v_fee < s.direct_fee_min OR v_fee > s.direct_fee_max THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FEE_OUT_OF_RANGE', 'min', s.direct_fee_min, 'max', s.direct_fee_max);
  END IF;$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: merchant_propose_delivery_fee(uuid,numeric) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: merchant_propose_delivery_fee is not patched';
    RETURN;
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_new_anchor, v_old);
  v_new := replace(v_new, E'  v_resolved numeric;\n', '');
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('v_fee < s.direct_fee_min' in v_def) = 0 THEN
    RAISE EXCEPTION '1383 rollback: direct quotes were not restored to the stored limits';
  END IF;
END
$rb1383dp$;

DO $rb1383ctx$
DECLARE
  v_oid oid := to_regprocedure('public.direct_payment_context(uuid)');
  v_def text;
  v_new text;
  v_new_anchor text := $b$   'resolved_delivery_fee',public._delivery_fee_resolved_or_null(o.merchant_id, o.delivery_latitude::double precision, o.delivery_longitude::double precision),
   'quote_total',CASE WHEN q.id IS NOT NULL THEN GREATEST(COALESCE(o.total_amount,0)-COALESCE(o.delivery_fee,0)+q.fee,0) ELSE NULL END,$b$;
  v_old text := $b$   'quote_total',CASE WHEN q.id IS NOT NULL THEN GREATEST(COALESCE(o.total_amount,0)-COALESCE(o.delivery_fee,0)+q.fee,0) ELSE NULL END,$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: direct_payment_context(uuid) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('resolved_delivery_fee' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: direct_payment_context is not patched';
    RETURN;
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_new_anchor, v_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('resolved_delivery_fee' in v_def) > 0 THEN
    RAISE EXCEPTION '1383 rollback: direct_payment_context still exposes the resolved fee';
  END IF;
END
$rb1383ctx$;

DROP FUNCTION IF EXISTS public._delivery_fee_resolved_or_null(uuid, double precision, double precision);

DO $rb1383dl$
DECLARE
  v_oid oid := to_regprocedure('public.owner_set_direct_payment_limits(numeric,numeric,integer,integer)');
  v_def text;
  v_new text;
  v_new_anchor text := $b$  IF p_fee_min IS NULL OR p_fee_max IS NULL OR p_fee_min < 0 OR p_fee_max < p_fee_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LIMITS');
  END IF;
  -- 1383: the 15 minimum binds in every offer, direct payment included.
  IF p_fee_min < 15 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DELIVERY_FEE_FIXED', 'min', 15);
  END IF;$b$;
  v_old text := $b$  IF p_fee_min IS NULL OR p_fee_max IS NULL OR p_fee_min < 0 OR p_fee_max < p_fee_min THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_LIMITS');
  END IF;$b$;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: owner_set_direct_payment_limits is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: owner_set_direct_payment_limits is not patched';
    RETURN;
  END IF;
  v_new := pg_get_functiondef(v_oid);
  v_new := replace(v_new, v_new_anchor, v_old);
  EXECUTE v_new;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('DELIVERY_FEE_FIXED' in v_def) > 0 THEN
    RAISE EXCEPTION '1383 rollback: the direct-limits floor survived';
  END IF;
END
$rb1383dl$;

UPDATE public.platform_settings
   SET direct_fee_min = NULL, direct_fee_max = NULL, updated_at = now()
 WHERE id = (SELECT id FROM public.platform_settings ORDER BY id LIMIT 1);

-- ─── 1''. admin_set_delivery_pricing bound restored ──────────────────────
DO $rb1383setter$
DECLARE
  v_oid oid := to_regprocedure('public.admin_set_delivery_pricing(text,numeric)');
  v_def text;
  v_src text;
  v_new text := E'    -- 1383: 15 EGP is the binding minimum in every offer (owner 2026-12-12).\n    IF p_price IS NULL OR p_price < 15 OR p_price > 500 THEN\n      RAISE EXCEPTION \'invalid_price: must be between 15 and 500 EGP\';';
  v_old text := E'    IF p_price IS NULL OR p_price < 0 OR p_price > 500 THEN\n      RAISE EXCEPTION \'invalid_price: must be between 0 and 500 EGP\';';
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1383 rollback: admin_set_delivery_pricing(text,numeric) is missing';
  END IF;
  SELECT p.prosrc INTO v_def FROM pg_proc p WHERE p.oid = v_oid;
  IF position('1383:' in v_def) = 0 THEN
    RAISE NOTICE '1383 rollback: admin_set_delivery_pricing is not patched';
    RETURN;
  END IF;
  v_src := pg_get_functiondef(v_oid);
  v_src := replace(v_src, v_new, v_old);
  EXECUTE v_src;
END
$rb1383setter$;

-- ─── 2'/3'/4'. drop rules, resolver, mirror, reader ──────────────────────
DROP TRIGGER IF EXISTS trg_guard_delivery_pricing_food_row ON public.delivery_pricing;
DROP FUNCTION IF EXISTS public.guard_delivery_pricing_food_row();
DROP TRIGGER IF EXISTS trg_delivery_pricing_rules_mirror ON public.delivery_pricing_rules;
DROP TRIGGER IF EXISTS trg_platform_settings_pricing_mirror ON public.platform_settings;
DROP TRIGGER IF EXISTS trg_delivery_pricing_mirror ON public.delivery_pricing;
DROP TRIGGER IF EXISTS trg_merchants_delivery_fee_mirror ON public.merchants;
DROP FUNCTION IF EXISTS public._refresh_delivery_fee_mirrors();
DROP FUNCTION IF EXISTS public.merchants_mirror_delivery_fee();
DROP FUNCTION IF EXISTS public.admin_get_delivery_pricing_config();
DROP FUNCTION IF EXISTS public.admin_can_edit_delivery_pricing();
DROP FUNCTION IF EXISTS public.admin_set_delivery_auto_rate(numeric, numeric);
DROP FUNCTION IF EXISTS public.admin_search_pricing_merchants(text);
DROP FUNCTION IF EXISTS public.admin_search_pricing_regions(text);
DROP FUNCTION IF EXISTS public.admin_list_delivery_pricing_rules();
DROP FUNCTION IF EXISTS public.admin_delete_delivery_pricing_rule(uuid);
DROP FUNCTION IF EXISTS public.admin_upsert_delivery_pricing_rule(text, uuid, uuid, numeric);
DROP FUNCTION IF EXISTS public._delivery_pricing_admin_gate();
DROP TABLE IF EXISTS public.delivery_pricing_rules;
DROP FUNCTION IF EXISTS public._delivery_fee_display(uuid);
DROP FUNCTION IF EXISTS public.resolve_base_delivery_fee(uuid);
DROP FUNCTION IF EXISTS public._delivery_charge_fee(uuid, double precision, double precision);
DROP FUNCTION IF EXISTS public.quote_delivery_fee(uuid, double precision, double precision);
DROP TABLE IF EXISTS public.delivery_fee_quotes;
DROP FUNCTION IF EXISTS public.resolve_delivery_fee(uuid, double precision, double precision);
DROP FUNCTION IF EXISTS public._resolve_delivery_fee_state(uuid, double precision, double precision, boolean, boolean);
DROP FUNCTION IF EXISTS public._delivery_auto_final_fee(uuid, double precision, double precision);
DROP FUNCTION IF EXISTS public._delivery_auto_fee_state(uuid, double precision, double precision, boolean, boolean);
DROP FUNCTION IF EXISTS public._google_road_km(double precision, double precision, double precision, double precision);
DROP FUNCTION IF EXISTS public._google_road_km_state(double precision, double precision, double precision, double precision, boolean, boolean);
DROP FUNCTION IF EXISTS public._delivery_distance_log_failure(double precision, double precision, double precision, double precision, numeric, numeric, text, text);
DROP TABLE IF EXISTS public.delivery_distance_cache;
DROP TABLE IF EXISTS public.delivery_distance_failures;
DROP FUNCTION IF EXISTS public._delivery_auto_fee(numeric);
DROP FUNCTION IF EXISTS public._delivery_scoped_fee(uuid, double precision, double precision);
DROP FUNCTION IF EXISTS public.platform_delivery_fee();
COMMENT ON COLUMN public.merchants.delivery_fee IS NULL;

-- pg_net goes only if 1383 created it (extension comment flag); a
-- pg_net that pre-existed 1383 stays installed.
DO $rbpgnet1383$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension e
              WHERE e.extname = 'pg_net'
                AND obj_description(e.oid, 'pg_extension')
                    = '1383: created by migration 1383; rollback may drop it') THEN
    DROP EXTENSION pg_net;
  END IF;
END
$rbpgnet1383$;

DO $post1383rb$
BEGIN
  IF to_regprocedure('public.platform_delivery_fee()') IS NOT NULL THEN
    RAISE EXCEPTION '1383 rollback: platform_delivery_fee() survived';
  END IF;
  IF to_regprocedure('public.resolve_delivery_fee(uuid,double precision,double precision)') IS NOT NULL THEN
    RAISE EXCEPTION '1383 rollback: resolve_delivery_fee survived';
  END IF;
  IF to_regclass('public.delivery_pricing_rules') IS NOT NULL THEN
    RAISE EXCEPTION '1383 rollback: delivery_pricing_rules survived';
  END IF;
  IF to_regprocedure('public.delivery_price_propose(uuid,numeric)') IS NULL THEN
    RAISE EXCEPTION '1383 rollback: the 706 2-arg delivery_price_propose was not restored';
  END IF;
  IF position('_delivery_fee_display' in pg_get_viewdef('public.merchants_public'::regclass, true)) > 0 THEN
    RAISE EXCEPTION '1383 rollback: merchants_public still calls the dropped display wrapper';
  END IF;
  IF position('pharmacy' in pg_get_viewdef('public.merchants_public'::regclass, true)) = 0 THEN
    RAISE EXCEPTION '1383 rollback: merchants_public lost the 1355 pharmacy exclusion';
  END IF;
  IF to_regprocedure('public._google_road_km(double precision,double precision,double precision,double precision)') IS NOT NULL THEN
    RAISE EXCEPTION '1383 rollback: _google_road_km survived';
  END IF;
  IF to_regclass('public.delivery_distance_cache') IS NOT NULL
     OR to_regclass('public.delivery_distance_failures') IS NOT NULL THEN
    RAISE EXCEPTION '1383 rollback: the distance cache or failure log survived';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_extension e
              WHERE e.extname = 'pg_net'
                AND obj_description(e.oid, 'pg_extension')
                    = '1383: created by migration 1383; rollback may drop it') THEN
    RAISE EXCEPTION '1383 rollback: pg_net created by 1383 survived';
  END IF;
END
$post1383rb$;
