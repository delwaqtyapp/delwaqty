-- Rollback for 777: the merchant statement goes back to one page of 2000 orders
-- with a `truncated` flag.
--
-- WARNING - read before running. This restores the state 777 fixed: a shop with
-- more than 2000 delivered orders in the range gets a partial statement and no
-- way to fetch the rest, and `truncated` tells the reader there is more without
-- saying how to get it. Roll back only to undo a deploy.
--
-- The restored function is the pre-777 body with both permission guards intact:
-- the 652 region-scoped check and the 655 row-permission check, so an admin
-- grant scoped to another region still cannot read this merchant's money. A
-- rollback that dropped those guards would quietly widen access, which is the
-- one thing a rollback must never do. The postcheck below fails if either guard
-- is missing from the restored body.
--
-- Drops the 5-argument signature and recreates the 3-argument one, because a
-- defaulted 5-argument version alongside it would make a 3-argument call
-- ambiguous.
-- No top-level BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.merchant_statement(uuid, date, date, integer, integer);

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
          OR (public.admin_has_row_permission('FINANCIAL_VIEW', public._merchant_region_id(p_merchant_id)) /* 652 */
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

REVOKE ALL ON FUNCTION public.merchant_statement(uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_statement(uuid, date, date) TO authenticated;

DO $rb_final$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.merchant_statement(uuid,date,date)') IS NULL THEN
    RAISE EXCEPTION '777 rollback postcheck: the 3-argument merchant_statement is missing';
  END IF;
  IF to_regprocedure('public.merchant_statement(uuid,date,date,integer,integer)') IS NOT NULL THEN
    RAISE EXCEPTION '777 rollback postcheck: the 5-argument merchant_statement survived';
  END IF;
  v_def := pg_get_functiondef('public.merchant_statement(uuid,date,date)'::regprocedure);
  IF position('admin_has_row_permission(''FINANCIAL_VIEW''' in v_def) = 0 THEN
    RAISE EXCEPTION '777 rollback postcheck: the 655 row-permission guard is missing from the restored statement';
  END IF;
  IF position('_merchant_region_id(p_merchant_id)' in v_def) = 0 THEN
    RAISE EXCEPTION '777 rollback postcheck: the region scoping is missing from the restored statement';
  END IF;
  IF position('next_offset' in v_def) > 0 THEN
    RAISE EXCEPTION '777 rollback postcheck: the restored statement still carries the paging object';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.merchant_statement(uuid,date,date)', 'EXECUTE') THEN
    RAISE EXCEPTION '777 rollback postcheck: the API cannot call merchant_statement';
  END IF;
END
$rb_final$;
