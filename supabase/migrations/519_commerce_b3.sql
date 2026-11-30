-- 519: Commerce B3 (additive). Invoice view, merchant lead time, per-order merchant chat, merchant sales report.
-- Read-only RPCs and chat plumbing only. No money moves, no balance changes, create_order / cancel_order /
-- _record_order_settlement and every wallet function are untouched. Idempotent. No BEGIN/COMMIT: the runner wraps the file.
-- Applies after 517 (hotels) and 518 (region types).
-- Apply notes: (a) rollback deletes only order rooms made by order_chat_open (reference_number 'ORD-%') and, by cascade, their messages;
-- (b) the unique index needs at most one order room per order: the file stops with DUPLICATE_ORDER_ROOMS otherwise;
-- (c) older apps never create room_type 'order' (no client code does), so the restrictive policies change nothing for them.

-- 1) Lead time lives in its own table so the pinned products policy set (cashier policy pins) is not disturbed.
--    NULL / no row = no estimate shown. Merchant default on merchants (not pinned).
ALTER TABLE public.merchants ADD COLUMN IF NOT EXISTS default_lead_time_days smallint
  CONSTRAINT merchants_default_lead_time_days_chk CHECK (default_lead_time_days BETWEEN 0 AND 60);

CREATE TABLE IF NOT EXISTS public.product_lead_times (
  product_id uuid PRIMARY KEY REFERENCES public.products(id) ON DELETE CASCADE,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  lead_time_days smallint NOT NULL CHECK (lead_time_days BETWEEN 0 AND 60),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_product_lead_times_merchant ON public.product_lead_times (merchant_id);
ALTER TABLE public.product_lead_times ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_lead_times FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_lead_times TO authenticated;
DROP POLICY IF EXISTS product_lead_times_select ON public.product_lead_times;
CREATE POLICY product_lead_times_select ON public.product_lead_times FOR SELECT TO authenticated
  USING (public._merchant_is_active(merchant_id) OR public.is_merchant_owner(merchant_id));
DROP POLICY IF EXISTS product_lead_times_owner_write ON public.product_lead_times;
CREATE POLICY product_lead_times_owner_write ON public.product_lead_times FOR ALL TO authenticated
  USING (public._owns_merchant_row(merchant_id))
  WITH CHECK (public._owns_merchant_row(merchant_id)
              AND EXISTS (SELECT 1 FROM public.products p WHERE p.id = product_id AND p.merchant_id = product_lead_times.merchant_id));

-- 2) Helpers (SECURITY DEFINER so the checks are not filtered by the chat RLS they protect).
CREATE OR REPLACE FUNCTION public._chat_room_is_order(p_room uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.chat_rooms r WHERE r.id = p_room AND r.room_type = 'order');
$function$;

CREATE OR REPLACE FUNCTION public._chat_order_room_ok(p_room uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT NOT EXISTS (SELECT 1 FROM public.chat_rooms r WHERE r.id = p_room AND r.room_type = 'order')
      OR EXISTS (SELECT 1 FROM public.chat_rooms r
                  WHERE r.id = p_room AND r.room_type = 'order' AND auth.uid() = ANY (r.participant_ids));
$function$;

CREATE OR REPLACE FUNCTION public._order_chat_expired(p_order_id uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.id = p_order_id AND o.status IN ('delivered', 'cancelled')
                    AND COALESCE(o.updated_at, o.created_at) < now() - interval '30 days');
$function$;
REVOKE ALL ON FUNCTION public._chat_room_is_order(uuid), public._chat_order_room_ok(uuid), public._order_chat_expired(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._chat_room_is_order(uuid), public._chat_order_room_ok(uuid), public._order_chat_expired(uuid) TO authenticated;

-- 3) One order room per order; order rooms only through the RPCs; only participants touch them.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.chat_rooms WHERE room_type = 'order' AND order_id IS NOT NULL
              GROUP BY order_id HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'DUPLICATE_ORDER_ROOMS';
  END IF;
END $$;
CREATE UNIQUE INDEX IF NOT EXISTS chat_rooms_one_order_room ON public.chat_rooms (order_id) WHERE room_type = 'order';

DROP POLICY IF EXISTS chat_rooms_no_direct_order_room ON public.chat_rooms;
CREATE POLICY chat_rooms_no_direct_order_room ON public.chat_rooms AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (room_type <> 'order' OR public.is_admin());

DROP POLICY IF EXISTS chat_rooms_no_retype_to_order ON public.chat_rooms;
CREATE POLICY chat_rooms_no_retype_to_order ON public.chat_rooms AS RESTRICTIVE FOR UPDATE TO authenticated
  WITH CHECK (
    public.is_admin()
    OR (room_type = (SELECT r.room_type FROM public.chat_rooms r WHERE r.id = chat_rooms.id)
        AND order_id IS NOT DISTINCT FROM (SELECT r.order_id FROM public.chat_rooms r WHERE r.id = chat_rooms.id)
        AND (room_type <> 'order'
             OR is_active = (SELECT r.is_active FROM public.chat_rooms r WHERE r.id = chat_rooms.id)))
  );

DROP POLICY IF EXISTS chat_rooms_order_participants ON public.chat_rooms;
CREATE POLICY chat_rooms_order_participants ON public.chat_rooms AS RESTRICTIVE FOR ALL TO authenticated
  USING (room_type <> 'order' OR auth.uid() = ANY (participant_ids))
  WITH CHECK (room_type <> 'order' OR auth.uid() = ANY (participant_ids));

DROP POLICY IF EXISTS chat_rooms_order_no_delete ON public.chat_rooms;
CREATE POLICY chat_rooms_order_no_delete ON public.chat_rooms AS RESTRICTIVE FOR DELETE TO authenticated
  USING (room_type <> 'order');

DROP POLICY IF EXISTS chat_messages_order_participants ON public.chat_messages;
CREATE POLICY chat_messages_order_participants ON public.chat_messages AS RESTRICTIVE FOR ALL TO authenticated
  USING (public._chat_order_room_ok(room_id))
  WITH CHECK (public._chat_order_room_ok(room_id));

DROP POLICY IF EXISTS chat_messages_order_no_delete ON public.chat_messages;
CREATE POLICY chat_messages_order_no_delete ON public.chat_messages AS RESTRICTIVE FOR DELETE TO authenticated
  USING (NOT public._chat_room_is_order(room_id));

-- Order rooms are not support tickets: no auto-assigned support admin.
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

-- Real 30-day close: an order room of an order that ended more than 30 days ago accepts no new message.
CREATE OR REPLACE FUNCTION public.chat_ensure_room_active()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_active boolean;
  v_type text;
  v_order uuid;
BEGIN
  SELECT is_active, room_type, order_id INTO v_active, v_type, v_order
    FROM public.chat_rooms
   WHERE id = NEW.room_id;
  IF v_active IS FALSE THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  IF v_type = 'order' AND public._order_chat_expired(v_order) THEN
    RAISE EXCEPTION 'chat room is closed';
  END IF;
  RETURN NEW;
END;
$function$;

-- 4) Per-order merchant chat. Participants: customer and merchant owner. Admin only through order_chat_join_admin.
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
  IF o.user_id IS NULL THEN RAISE EXCEPTION 'ORDER_CUSTOMER_MISSING'; END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = o.merchant_id;
  IF v_owner IS NULL THEN RAISE EXCEPTION 'MERCHANT_OWNER_MISSING'; END IF;
  IF NOT (v_uid = o.user_id OR v_uid = v_owner) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;

  SELECT id, participant_ids INTO v_room, v_parts
    FROM public.chat_rooms WHERE room_type = 'order' AND order_id = p_order_id;
  IF FOUND THEN
    IF NOT (v_uid = ANY (v_parts)) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
    IF public._order_chat_expired(p_order_id) THEN
      UPDATE public.chat_rooms SET is_active = false, status = 'closed', closed_at = COALESCE(closed_at, now())
       WHERE id = v_room AND is_active;
      RETURN NULL;  -- closed
    END IF;
    RETURN v_room;
  END IF;

  IF o.status = 'pending' THEN RAISE EXCEPTION 'ORDER_NOT_ACTIVE'; END IF;
  IF public._order_chat_expired(p_order_id) THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;

  BEGIN
    INSERT INTO public.chat_rooms (room_type, participant_ids, order_id, is_active, priority, status, region_id, reference_number)
    VALUES ('order', ARRAY[o.user_id, v_owner], p_order_id, true, 'low', 'open',
            public._merchant_region_id(o.merchant_id), 'ORD-' || nextval('public.chat_reference_seq')::text)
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
  IF public._order_chat_expired(p_order_id) THEN RAISE EXCEPTION 'ORDER_CHAT_CLOSED'; END IF;
  UPDATE public.chat_rooms
     SET participant_ids = array_append(participant_ids, v_uid), updated_at = now()
   WHERE id = v_room AND NOT (v_uid = ANY (participant_ids));
  PERFORM public.write_audit('ORDER_CHAT_ADMIN_JOIN', 'order_chat', p_order_id::text,
                             jsonb_build_object('room_id', v_room));
  RETURN v_room;
END;
$function$;

-- 5) Invoice (read only). Commission only for the merchant owner and for admins with FINANCIAL_VIEW in scope (owner included).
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
  v_can_commission boolean;
  v_lines jsonb;
  v_sum numeric;
  v_lead integer;
  v_unknown boolean;
  v_comm jsonb := NULL;
  v_default smallint;
  v_region uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  v_region := public._merchant_region_id(o.merchant_id);
  v_is_merchant := public._is_merchant_owner_only(o.merchant_id);
  v_is_admin := public.admin_has_permission('ORDER_VIEW') AND public._admin_write_scope(v_region);
  IF NOT (o.user_id = v_uid OR v_is_merchant OR v_is_admin) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  v_can_commission := v_is_merchant
                      OR (public.admin_has_permission('FINANCIAL_VIEW') AND public._admin_write_scope(v_region));

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'product_id', i.product_id, 'name', i.product_name, 'variant', i.variant_name,
           'quantity', i.quantity, 'unit_price', i.unit_price, 'line_total', i.total_price,
           'modifiers', i.modifiers) ORDER BY i.created_at, i.id), '[]'::jsonb),
         COALESCE(sum(i.total_price), 0)
    INTO v_lines, v_sum
    FROM public.order_items i WHERE i.order_id = p_order_id;

  SELECT m.default_lead_time_days INTO v_default FROM public.merchants m WHERE m.id = o.merchant_id;
  SELECT max(COALESCE(l.lead_time_days, v_default)), bool_or(COALESCE(l.lead_time_days, v_default) IS NULL)
    INTO v_lead, v_unknown
    FROM public.order_items i LEFT JOIN public.product_lead_times l ON l.product_id = i.product_id
   WHERE i.order_id = p_order_id;

  IF v_can_commission THEN
    SELECT jsonb_build_object('rate', c.commission_rate, 'amount', c.commission_amount,
                              'net_to_merchant', c.net_amount, 'status', c.status)
      INTO v_comm
      FROM public.platform_commissions c
     WHERE c.reference_type = 'order' AND c.reference_id = p_order_id AND c.status <> 'reversed'
     ORDER BY c.created_at DESC LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'order_id', o.id, 'status', o.status, 'payment_status', o.payment_status, 'currency', 'EGP', 'created_at', o.created_at,
    'lines', v_lines,
    'subtotal', o.subtotal, 'delivery_fee', o.delivery_fee, 'discount', o.discount, 'tax', o.tax,
    'platform_credit_applied', o.platform_credit_applied, 'total', o.total_amount,
    'lines_reconcile', (v_sum = COALESCE(o.subtotal, 0)), 'lines_sum', v_sum,
    'payment', public.order_payment_summary(p_order_id),
    'estimated_ready_days', CASE WHEN v_unknown IS TRUE THEN NULL ELSE v_lead END,
    'commission', v_comm);
END;
$function$;

-- 6) Merchant sales report (not a balance). Delivered orders by Cairo-time order date. Goods (subtotal, or the commission
--    row's gross when present) and delivery fee are shown apart; commission and net follow the settlement (goods only).
--    Refunded orders are listed with refunded = true and left out of the totals. Reversed commissions are ignored.
CREATE OR REPLACE FUNCTION public.merchant_statement(p_merchant_id uuid, p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_from timestamptz;
  v_to timestamptz;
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
          OR (public.admin_has_permission('FINANCIAL_VIEW')
              AND public._admin_write_scope(public._merchant_region_id(p_merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  v_from := p_from::timestamp AT TIME ZONE 'Africa/Cairo';
  v_to := (p_to + 1)::timestamp AT TIME ZONE 'Africa/Cairo';

  WITH base AS (
    SELECT o.id, o.created_at, o.payment_method, o.payment_status,
           COALESCE(c.gross_amount, o.subtotal, 0) AS goods, COALESCE(o.delivery_fee, 0) AS delivery_fee,
           c.commission_amount, c.net_amount, c.status AS commission_status,
           (o.payment_status = 'refunded') AS refunded
      FROM public.orders o
      LEFT JOIN LATERAL (SELECT pc.* FROM public.platform_commissions pc
                          WHERE pc.reference_type = 'order' AND pc.reference_id = o.id AND pc.status <> 'reversed'
                          ORDER BY pc.created_at DESC LIMIT 1) c ON true
     WHERE o.merchant_id = p_merchant_id AND o.status = 'delivered'
       AND o.created_at >= v_from AND o.created_at < v_to
  )
  SELECT COALESCE((SELECT jsonb_agg(jsonb_build_object(
                     'order_id', b.id, 'date', b.created_at, 'payment_method', b.payment_method,
                     'goods', b.goods, 'delivery_fee', b.delivery_fee,
                     'commission', b.commission_amount, 'net', b.net_amount,
                     'commission_status', COALESCE(b.commission_status, 'pending'),
                     'refunded', b.refunded) ORDER BY b.created_at, b.id)
                     FROM (SELECT * FROM base ORDER BY created_at, id LIMIT 2000) b), '[]'::jsonb),
         jsonb_build_object('orders', (SELECT count(*) FROM base WHERE NOT refunded),
                            'goods', (SELECT COALESCE(sum(goods), 0) FROM base WHERE NOT refunded),
                            'delivery_fee', (SELECT COALESCE(sum(delivery_fee), 0) FROM base WHERE NOT refunded),
                            'commission', (SELECT COALESCE(sum(commission_amount), 0) FROM base WHERE NOT refunded),
                            'net', (SELECT COALESCE(sum(net_amount), 0) FROM base WHERE NOT refunded),
                            'orders_without_commission', (SELECT count(*) FROM base WHERE NOT refunded AND commission_amount IS NULL),
                            'refunded_orders', (SELECT count(*) FROM base WHERE refunded),
                            'truncated', (SELECT count(*) > 2000 FROM base))
    INTO v_rows, v_tot;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', r.id, 'amount', r.amount, 'status', r.status, 'created_at', r.created_at)
                            ORDER BY r.created_at), '[]'::jsonb)
    INTO v_pay FROM public.merchant_payout_requests r
   WHERE r.merchant_id = p_merchant_id AND r.created_at >= v_from AND r.created_at < v_to;
  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'order_id', l.order_id, 'entry_type', l.entry_type,
                            'amount', l.amount, 'description', l.description, 'created_at', l.created_at)
                            ORDER BY l.created_at), '[]'::jsonb)
    INTO v_led FROM public.merchant_ledger l
   WHERE l.merchant_id = p_merchant_id AND l.created_at >= v_from AND l.created_at < v_to;

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'from', p_from, 'to', p_to, 'currency', 'EGP',
                            'kind', 'sales_report', 'orders', v_rows, 'totals', v_tot,
                            'payout_requests', v_pay, 'ledger_entries', v_led);
END;
$function$;

REVOKE ALL ON FUNCTION public.order_chat_open(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.order_chat_join_admin(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_order_invoice(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_statement(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.order_chat_open(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.order_chat_join_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_order_invoice(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_statement(uuid, date, date) TO authenticated;
