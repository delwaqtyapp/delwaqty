-- 813: admin order recovery. Workstream E (791) from the admin audit: an admin
-- could not list or open an order, could not force-cancel one with a recorded
-- reason, could not reassign a stuck delivery, and could not see the offers on
-- a delivery (three live 'offered' rows read as 0 for an admin).
--
-- Numbered 813, not 791. The highest migration on master is 757; across all
-- open PR branches the highest was 812 (origin/r4-m08), with 811
-- (r4-cap14), 809 (w771-order-branch-default), 808 (r4-adm07), 807
-- (w807-notification-failure-record), 806 (feat/806-cancel-refusal) and 805
-- (w805-withdrawal-region-gate, feat/captain-carry-cap) also checked. 790/791
-- are claimed by the keeper's staging chain and 792 by the notifications stack.
-- The workstream is E (791).
--
-- What already exists and is deliberately reused, not rebuilt:
--   * cancel_order (503_admin_order_hardening.sql:95) already authorizes an
--     admin holding ORDER_CANCEL in write scope and hands stock, coupon, refund
--     and order+ride cancellation to _finalize_order_cancel (baseline:1957).
--     admin_force_cancel_order is a thin wrapper: it adds the admin-supplied
--     reason and the audit row and never touches money itself.
--   * 602's LINKED_TO_ORDER refusal stays exactly as it is: an order ride is
--     still cancelled through the order, which is what that refusal documents.
--   * assign_order_manual (baseline:5268) only accepts PENDING_DISPATCH with no
--     driver, so it cannot move a live delivery. admin_reassign_order_delivery
--     is new, and lets sync_linked_delivery_order (baseline:17937) mirror the
--     new captain onto the order.
--
-- Reads are SECURITY INVOKER and gated on is_admin(), so RLS does the scoping:
-- "Admins can view all orders" is admin_has_permission('ORDER_VIEW',
-- _merchant_region_id(merchant_id)) (652:124), the same reasoning 502 records.
-- The offers read is SECURITY DEFINER because ride_requests has no admin policy
-- - that is why an admin reads 0 rows while offers are live - and it returns
-- the captain's name and the offer fields only, nothing about the customer.
--
-- Every check also lets the owner through explicitly: the owner account must
-- hold every permission by standing requirement, so it must never be refused
-- by a permission grant that happens to be missing.
--
-- Grants: execute revoked from PUBLIC and anon, granted to authenticated.

-- ---------------------------------------------------------------------------
-- admin_order_list: status / date range / merchant / customer / village(region)
-- filters plus paging. INVOKER on purpose (see the header).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_order_list(
  p_status text DEFAULT NULL,
  p_from timestamptz DEFAULT NULL,
  p_to timestamptz DEFAULT NULL,
  p_merchant_id uuid DEFAULT NULL,
  p_customer_id uuid DEFAULT NULL,
  p_region_id uuid DEFAULT NULL,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
) RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
  v_search text := nullif(btrim(coalesce(p_search, '')), '');
  v_total bigint;
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT count(*) INTO v_total
    FROM public.orders o
   WHERE (p_status IS NULL OR o.status = p_status)
     AND (p_from IS NULL OR o.created_at >= p_from)
     AND (p_to IS NULL OR o.created_at < p_to)
     AND (p_merchant_id IS NULL OR o.merchant_id = p_merchant_id)
     AND (p_customer_id IS NULL OR o.user_id = p_customer_id)
     AND (p_region_id IS NULL OR (
              o.delivery_latitude IS NOT NULL AND o.delivery_longitude IS NOT NULL
              AND public._point_region_id(
                    o.delivery_latitude::double precision,
                    o.delivery_longitude::double precision) = p_region_id))
     AND (v_search IS NULL OR o.id::text = v_search OR o.delivery_address ILIKE '%' || v_search || '%');

  SELECT coalesce(jsonb_agg(row_to_json(t)::jsonb ORDER BY t.created_at DESC), '[]'::jsonb)
    INTO v_rows
    FROM (
      SELECT o.id, o.status, o.dispatch_status, o.payment_status, o.total_amount,
             o.created_at, o.updated_at, o.merchant_id, o.merchant_name,
             o.user_id AS customer_id, o.driver_id, o.delivery_address,
             r.id AS ride_id, r.status AS ride_status, r.delivery_status
        FROM public.orders o
        LEFT JOIN public.rides r ON r.order_id = o.id
       WHERE (p_status IS NULL OR o.status = p_status)
         AND (p_from IS NULL OR o.created_at >= p_from)
         AND (p_to IS NULL OR o.created_at < p_to)
         AND (p_merchant_id IS NULL OR o.merchant_id = p_merchant_id)
         AND (p_customer_id IS NULL OR o.user_id = p_customer_id)
         AND (p_region_id IS NULL OR (
                  o.delivery_latitude IS NOT NULL AND o.delivery_longitude IS NOT NULL
                  AND public._point_region_id(
                        o.delivery_latitude::double precision,
                        o.delivery_longitude::double precision) = p_region_id))
         AND (v_search IS NULL OR o.id::text = v_search OR o.delivery_address ILIKE '%' || v_search || '%')
       ORDER BY o.created_at DESC
       LIMIT v_limit OFFSET v_offset
    ) t;

  RETURN jsonb_build_object('ok', true, 'total', v_total, 'limit', v_limit,
                            'offset', v_offset, 'rows', v_rows);
END
$function$;

-- ---------------------------------------------------------------------------
-- admin_order_detail: the order, its linked delivery, its offers and the last
-- audit rows for it. INVOKER, so an order outside the caller's scope is simply
-- not found.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_order_detail(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_order jsonb;
  v_ride jsonb;
  v_offers jsonb;
  v_audit jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT to_jsonb(o) INTO v_order FROM public.orders o WHERE o.id = p_order_id;
  IF v_order IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  SELECT to_jsonb(r) INTO v_ride
    FROM public.rides r WHERE r.order_id = p_order_id
   ORDER BY r.created_at DESC LIMIT 1;

  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.offered_at DESC), '[]'::jsonb)
    INTO v_offers
    FROM public.admin_order_delivery_offers(p_order_id) x;

  SELECT coalesce(jsonb_agg(to_jsonb(a) ORDER BY a.created_at DESC), '[]'::jsonb)
    INTO v_audit
    FROM (SELECT id, actor, actor_role, scope, action, resource, resource_id,
                 before, after, reason, created_at
            FROM public.audit_log
           WHERE resource = 'order' AND resource_id = p_order_id::text
           ORDER BY created_at DESC
           LIMIT 20) a;

  RETURN jsonb_build_object('ok', true, 'order', v_order, 'ride', v_ride,
                            'offers', v_offers, 'audit', v_audit);
END
$function$;

-- ---------------------------------------------------------------------------
-- admin_force_cancel_order: a reason is mandatory, the money path is
-- cancel_order, and the audit row records what the finalizer actually did.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_force_cancel_order(p_order_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_ride public.rides;
  v_before jsonb;
  v_after jsonb;
  v_res jsonb;
  v_allowed boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MISSING_REASON');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  v_allowed := public._is_owner_uid(v_uid)
    OR (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
        AND public.admin_has_permission('ORDER_CANCEL'));
  IF NOT v_allowed THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TERMINAL_STATE', 'status', v_order.status);
  END IF;

  SELECT * INTO v_ride FROM public.rides WHERE order_id = p_order_id
   ORDER BY created_at DESC LIMIT 1;

  v_before := jsonb_build_object(
    'status', v_order.status,
    'payment_status', v_order.payment_status,
    'total_amount', v_order.total_amount,
    'stock_decremented', v_order.stock_decremented,
    'coupon_id', v_order.coupon_id,
    'driver_id', v_order.driver_id,
    'ride_id', v_ride.id,
    'ride_status', v_ride.status,
    'ride_driver_id', v_ride.driver_id);

  v_res := public.cancel_order(p_order_id, btrim(p_reason));
  IF coalesce((v_res ->> 'ok')::boolean, false) IS NOT TRUE THEN
    RETURN v_res;
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  SELECT * INTO v_ride FROM public.rides WHERE order_id = p_order_id
   ORDER BY created_at DESC LIMIT 1;

  v_after := jsonb_build_object(
    'status', v_order.status,
    'cancelled_by', v_order.cancelled_by,
    'cancelled_reason', v_order.cancelled_reason,
    'refunded', coalesce((v_res ->> 'refunded')::boolean, false),
    'restocked', coalesce((v_before ->> 'stock_decremented')::boolean, false),
    'coupon_released', (v_before ->> 'coupon_id') IS NOT NULL,
    'ride_id', v_ride.id,
    'ride_status', v_ride.status);

  PERFORM public.log_admin_action(
    'ORDER_FORCE_CANCEL', 'order', p_order_id::text,
    v_before, v_after, btrim(p_reason), 'GLOBAL');

  RETURN v_res || jsonb_build_object('audit', true);
END
$function$;

-- ---------------------------------------------------------------------------
-- admin_reassign_order_delivery: move a live order delivery to another captain,
-- refuse a terminal ride, and tell both captains. sync_linked_delivery_order
-- mirrors driver_id and dispatch_status onto the order.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_reassign_order_delivery(
  p_order_id uuid,
  p_driver_id uuid,
  p_reason text
) RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders;
  v_ride public.rides;
  v_old_driver uuid;
  v_old_user uuid;
  v_new_user uuid;
  v_new_name text;
  v_allowed boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'MISSING_REASON');
  END IF;
  IF p_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_REQUIRED');
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  v_allowed := public._is_owner_uid(v_uid)
    OR (public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_order.merchant_id)))
        AND public.admin_has_permission('ORDER_DISPATCH'));  -- must be in _valid_permission(); the legacy DISPATCH_MANUAL code is not, so has_permission() is always false for it
  IF NOT v_allowed THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF v_order.status IN ('delivered', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TERMINAL_STATE', 'status', v_order.status);
  END IF;

  SELECT * INTO v_ride FROM public.rides WHERE order_id = p_order_id
   ORDER BY created_at DESC LIMIT 1 FOR UPDATE;
  IF v_ride.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_LINKED_DELIVERY');
  END IF;
  IF v_ride.status IN ('completed', 'cancelled') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'RIDE_TERMINAL', 'status', v_ride.status);
  END IF;
  IF v_ride.driver_id IS NOT DISTINCT FROM p_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SAME_DRIVER');
  END IF;

  SELECT d.user_id, d.full_name INTO v_new_user, v_new_name
    FROM public.drivers d WHERE d.id = p_driver_id;
  IF v_new_name IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_NOT_FOUND');
  END IF;

  v_old_driver := v_ride.driver_id;
  IF v_old_driver IS NOT NULL THEN
    SELECT d.user_id INTO v_old_user FROM public.drivers d WHERE d.id = v_old_driver;
  END IF;

  UPDATE public.rides
     SET driver_id = p_driver_id,
         driver_name = v_new_name,
         status = 'matched',
         matched_at = now(),
         reassign_count = coalesce(reassign_count, 0) + 1,
         updated_at = now()
   WHERE id = v_ride.id;

  -- A silent reassign leaves a man driving to a shop for an order he no longer
  -- has, so both captains hear about it.
  IF v_old_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, send_push)
    VALUES (v_old_user,
            'تم سحب التوصيل منك',
            'الأوردر رقم ' || left(p_order_id::text, 8) || ' اتحول لكابتن تاني. السبب: ' || btrim(p_reason),
            'order',
            jsonb_build_object('event', 'order_reassigned_away', 'order_id', p_order_id),
            '/captain/orders/' || p_order_id::text, true);
  END IF;
  IF v_new_user IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, title, body, type, data, deep_link, send_push)
    VALUES (v_new_user,
            'توصيل جديد متحوّل لك',
            'الأوردر رقم ' || left(p_order_id::text, 8) || ' اتحول لك. افتح الأوردر وشوف التفاصيل.',
            'order',
            jsonb_build_object('event', 'order_reassigned_to', 'order_id', p_order_id),
            '/captain/orders/' || p_order_id::text, true);
  END IF;

  PERFORM public.log_admin_action(
    'ORDER_REASSIGN', 'order', p_order_id::text,
    jsonb_build_object('driver_id', v_old_driver, 'ride_status', v_ride.status),
    jsonb_build_object('driver_id', p_driver_id, 'driver_name', v_new_name, 'ride_status', 'matched'),
    btrim(p_reason), 'GLOBAL');

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'ride_id', v_ride.id,
                            'driver_id', p_driver_id, 'driver_name', v_new_name);
END
$function$;

-- ---------------------------------------------------------------------------
-- admin_order_delivery_offers: the offers on an order's delivery, with the
-- captain's name. DEFINER because ride_requests has no admin read policy.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_order_delivery_offers(p_order_id uuid)
 RETURNS TABLE(
   offer_id uuid,
   driver_id uuid,
   captain_name text,
   status text,
   offered_at timestamptz,
   responded_at timestamptz,
   expires_at timestamptz,
   eta_minutes integer
 )
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_merchant uuid;
  v_exists boolean;
  v_allowed boolean;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT true, o.merchant_id INTO v_exists, v_merchant
    FROM public.orders o WHERE o.id = p_order_id;
  IF coalesce(v_exists, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'order not found' USING ERRCODE = 'P0002';
  END IF;

  v_allowed := public._is_owner_uid(v_uid)
    OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(v_merchant)));
  IF NOT v_allowed THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
    SELECT rr.id, rr.driver_id, d.full_name, rr.status, rr.offered_at,
           rr.responded_at, rr.expires_at, rr.eta_minutes
      FROM public.ride_requests rr
      JOIN public.rides r ON r.id = rr.ride_id
      LEFT JOIN public.drivers d ON d.id = rr.driver_id
     WHERE r.order_id = p_order_id
     ORDER BY rr.offered_at DESC;
END
$function$;

REVOKE ALL ON FUNCTION public.admin_order_list(text, timestamptz, timestamptz, uuid, uuid, uuid, text, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_order_detail(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_force_cancel_order(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_reassign_order_delivery(uuid, uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_order_delivery_offers(uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.admin_order_list(text, timestamptz, timestamptz, uuid, uuid, uuid, text, integer, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_order_detail(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_force_cancel_order(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_reassign_order_delivery(uuid, uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_order_delivery_offers(uuid) TO authenticated;
