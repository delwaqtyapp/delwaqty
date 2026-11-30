-- 519: Commerce B3 (additive). Invoice view, merchant lead time, per-order merchant chat, merchant statement.
-- Read-only RPCs and chat plumbing only. No money moves, no balance changes, create_order / cancel_order /
-- _record_order_settlement and every wallet function are untouched. Idempotent. No BEGIN/COMMIT: the runner wraps the file.
-- Applies after 517 (hotels) and 518 (region types).

-- 1) Merchant lead time. NULL = no estimate shown. Writes stay with the existing owner-only product/merchant policies.
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS lead_time_days smallint
  CONSTRAINT products_lead_time_days_chk CHECK (lead_time_days BETWEEN 0 AND 60);
ALTER TABLE public.merchants ADD COLUMN IF NOT EXISTS default_lead_time_days smallint
  CONSTRAINT merchants_default_lead_time_days_chk CHECK (default_lead_time_days BETWEEN 0 AND 60);

-- 2) One order chat room per order, and order rooms exist only through the RPCs below.
CREATE UNIQUE INDEX IF NOT EXISTS chat_rooms_one_order_room ON public.chat_rooms (order_id) WHERE room_type = 'order';

DROP POLICY IF EXISTS chat_rooms_no_direct_order_room ON public.chat_rooms;
CREATE POLICY chat_rooms_no_direct_order_room ON public.chat_rooms AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (room_type <> 'order' OR public.is_admin());

DROP POLICY IF EXISTS chat_rooms_no_retype_to_order ON public.chat_rooms;
CREATE POLICY chat_rooms_no_retype_to_order ON public.chat_rooms AS RESTRICTIVE FOR UPDATE TO authenticated
  WITH CHECK (
    public.is_admin()
    OR (room_type = (SELECT r.room_type FROM public.chat_rooms r WHERE r.id = chat_rooms.id)
        AND order_id IS NOT DISTINCT FROM (SELECT r.order_id FROM public.chat_rooms r WHERE r.id = chat_rooms.id))
  );

-- Order rooms are not support tickets: do not auto-assign a support admin to them.
CREATE OR REPLACE FUNCTION public.chat_rooms_auto_route()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_admin_id uuid;
BEGIN
  IF NEW.room_type = 'order' THEN
    RETURN NEW;
  END IF;
  IF NEW.priority = 'emergency' OR NEW.status = 'closed' THEN
    RETURN NEW;
  END IF;
  IF NEW.assigned_admin_id IS NOT NULL THEN
    RETURN NEW;
  END IF;
  v_admin_id := public.resolve_support_admin(NEW.region_id, true);
  IF v_admin_id IS NOT NULL THEN
    PERFORM public._assign_chat_to_admin(NEW.id, v_admin_id, 'assigned');
  END IF;
  RETURN NEW;
END;
$function$;

-- 3) Per-order merchant chat. Participants: customer and merchant owner. Admin only through order_chat_join_admin.
CREATE OR REPLACE FUNCTION public.order_chat_open(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_owner uuid;
  v_room uuid;
  v_parts uuid[];
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = o.merchant_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'MERCHANT_OWNER_MISSING'; END IF;
  IF NOT (v_uid = o.user_id OR v_uid = v_owner) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT id, participant_ids INTO v_room, v_parts
    FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  IF FOUND THEN
    IF NOT (v_uid = ANY (v_parts)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
    RETURN v_room;
  END IF;

  IF o.status IN ('delivered', 'cancelled') AND COALESCE(o.updated_at, o.created_at) < now() - interval '30 days' THEN
    RAISE EXCEPTION 'ORDER_CHAT_CLOSED';
  END IF;

  BEGIN
    INSERT INTO public.chat_rooms (room_type, participant_ids, order_id, is_active, priority, status, region_id, reference_number)
    VALUES ('order', ARRAY[o.user_id, v_owner], p_order_id, true, 'low', 'open',
            public._merchant_region_id(o.merchant_id), public.next_chat_reference())
    RETURNING id INTO v_room;
  EXCEPTION WHEN unique_violation THEN
    SELECT id INTO v_room FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  END;
  RETURN v_room;
END;
$function$;

CREATE OR REPLACE FUNCTION public.order_chat_join_admin(p_order_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_room uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT (public.admin_has_permission('ORDER_MANAGE')
          AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  IF NOT (EXISTS (SELECT 1 FROM public.complaints c
                   WHERE c.order_id = p_order_id AND c.status IN ('pending', 'investigating', 'escalated', 'open'))
          OR EXISTS (SELECT 1 FROM public.refund_requests f
                      WHERE f.order_id = p_order_id AND f.status = 'pending')) THEN
    RAISE EXCEPTION 'NO_OPEN_DISPUTE';
  END IF;
  SELECT id INTO v_room FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_CHAT_NOT_FOUND'; END IF;
  UPDATE public.chat_rooms
     SET participant_ids = array_append(participant_ids, v_uid), updated_at = now()
   WHERE id = v_room AND NOT (v_uid = ANY (participant_ids));
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
END;
$function$;

-- 4) Invoice (read only). Customer never sees commission.
CREATE OR REPLACE FUNCTION public.get_order_invoice(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_is_merchant boolean;
  v_is_admin boolean;
  v_lines jsonb;
  v_sum numeric;
  v_lead integer;
  v_unknown boolean;
  v_comm jsonb := NULL;
  v_default smallint;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  v_is_merchant := public._is_merchant_owner_only(o.merchant_id);
  v_is_admin := public.admin_has_permission('ORDER_VIEW')
                AND public._admin_write_scope(public._merchant_region_id(o.merchant_id));
  IF NOT (o.user_id = v_uid OR v_is_merchant OR v_is_admin) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'product_id', i.product_id, 'name', i.product_name, 'variant', i.variant_name,
           'quantity', i.quantity, 'unit_price', i.unit_price, 'line_total', i.total_price,
           'modifiers', i.modifiers) ORDER BY i.created_at, i.id), '[]'::jsonb),
         COALESCE(sum(i.total_price), 0)
    INTO v_lines, v_sum
    FROM public.order_items i WHERE i.order_id = p_order_id;

  SELECT m.default_lead_time_days INTO v_default FROM public.merchants m WHERE m.id = o.merchant_id;
  SELECT max(COALESCE(p.lead_time_days, v_default)), bool_or(COALESCE(p.lead_time_days, v_default) IS NULL)
    INTO v_lead, v_unknown
    FROM public.order_items i LEFT JOIN public.products p ON p.id = i.product_id
   WHERE i.order_id = p_order_id;

  IF v_is_merchant OR v_is_admin THEN
    SELECT jsonb_build_object('rate', c.commission_rate, 'amount', c.commission_amount,
                              'net_to_merchant', c.net_amount, 'status', c.status)
      INTO v_comm
      FROM public.platform_commissions c
     WHERE c.reference_type = 'order' AND c.reference_id = p_order_id
     ORDER BY c.created_at DESC LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'order_id', o.id, 'status', o.status, 'currency', 'EGP', 'created_at', o.created_at,
    'lines', v_lines,
    'subtotal', o.subtotal, 'delivery_fee', o.delivery_fee, 'discount', o.discount, 'tax', o.tax,
    'platform_credit_applied', o.platform_credit_applied, 'total', o.total_amount,
    'lines_reconcile', (v_sum = COALESCE(o.subtotal, 0)), 'lines_sum', v_sum,
    'payment', public.order_payment_summary(p_order_id),
    'estimated_ready_days', CASE WHEN v_unknown IS TRUE THEN NULL ELSE v_lead END,
    'commission', v_comm);
END;
$function$;

-- 5) Merchant statement (read only, derived). By order date, delivered orders only.
CREATE OR REPLACE FUNCTION public.merchant_statement(p_merchant_id uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_rows jsonb;
  v_tot jsonb;
  v_pay jsonb;
  v_led jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 366 THEN
    RAISE EXCEPTION 'INVALID_RANGE';
  END IF;
  IF NOT (public._is_merchant_owner_only(p_merchant_id)
          OR (public.admin_has_permission('ORDER_VIEW')
              AND public._admin_write_scope(public._merchant_region_id(p_merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  WITH base AS (
    SELECT o.id, o.created_at, o.payment_method, o.total_amount, c.commission_amount, c.net_amount, c.status AS commission_status
      FROM public.orders o
      LEFT JOIN LATERAL (SELECT pc.* FROM public.platform_commissions pc
                          WHERE pc.reference_type = 'order' AND pc.reference_id = o.id
                          ORDER BY pc.created_at DESC LIMIT 1) c ON true
     WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
       AND o.created_at >= p_from::timestamptz AND o.created_at < (p_to + 1)::timestamptz
  )
  SELECT COALESCE((SELECT jsonb_agg(jsonb_build_object(
                     'order_id', b.id, 'date', b.created_at, 'payment_method', b.payment_method,
                     'gross', b.total_amount, 'commission', b.commission_amount, 'net', b.net_amount,
                     'commission_status', COALESCE(b.commission_status, 'pending')) ORDER BY b.created_at, b.id)
                     FROM (SELECT * FROM base ORDER BY created_at, id LIMIT 2000) b), '[]'::jsonb),
         jsonb_build_object('orders', (SELECT count(*) FROM base),
                            'gross', (SELECT COALESCE(sum(total_amount), 0) FROM base),
                            'commission', (SELECT COALESCE(sum(commission_amount), 0) FROM base),
                            'net', (SELECT COALESCE(sum(net_amount), 0) FROM base),
                            'orders_without_commission', (SELECT count(*) FROM base WHERE commission_amount IS NULL),
                            'truncated', (SELECT count(*) > 2000 FROM base))
    INTO v_rows, v_tot;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status, 'created_at', r.created_at)
                            ORDER BY r.created_at), '[]'::jsonb)
    INTO v_pay FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id AND r.created_at >= p_from::timestamptz AND r.created_at < (p_to + 1)::timestamptz;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'order_id', l.order_id, 'entry_type', l.entry_type,
                            'amount', l.amount, 'description', l.description, 'created_at', l.created_at)
                            ORDER BY l.created_at), '[]'::jsonb)
    INTO v_led FROM public.merchant_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.created_at >= p_from::timestamptz AND l.created_at < (p_to + 1)::timestamptz;

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'from', p_from, 'to', p_to, 'currency', 'EGP',
                            'orders', v_rows, 'totals', v_tot, 'payout_requests', v_pay, 'ledger', v_led);
END;
$function$;

-- Execute rights: signed-in users only (each function checks the caller itself).
REVOKE ALL ON FUNCTION public.order_chat_open(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.order_chat_join_admin(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_order_invoice(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_statement(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.order_chat_open(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.order_chat_join_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_order_invoice(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_statement(uuid, date, date) TO authenticated;
