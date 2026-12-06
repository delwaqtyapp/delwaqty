-- 777 — the merchant statement can be paged.
--
-- merchant_statement took the first 2000 orders and set a `truncated` flag
-- with no way to fetch the rest, so a busy shop got a partial statement and no
-- route to the remainder. It now takes a page:
--
--   merchant_statement(merchant, from, to, limit, offset)
--
-- Both new arguments are defaulted, so a three-argument call still works.
-- The response gains a `page` object (limit, offset, returned, total,
-- has_more, next_offset); `truncated` stays for compatibility and is now
-- exactly "there is another page". Totals are still computed over the whole
-- range, never over the page, so a paged read cannot change a total.
--
-- The 3-argument signature is dropped on purpose: with a defaulted
-- 5-argument version in place, keeping both would make a 3-argument call
-- ambiguous. No top-level BEGIN/COMMIT.

-- ─── ORDERING, ENFORCED ───────────────────────────────────────────────────
-- 778 re-emits this function with the cash-refund line and the reversed
-- commission, and it re-emits the paging too, so 777 before 778 leaves both.
-- The other order is silent: 778 lands, then this file replaces its body with a
-- paging-only version, and the merchant's statement quietly loses the refund line
-- and the reversed commission while every test that ran before stays green.
--
-- So this refuses by name rather than trusting the order to be remembered. It
-- only fires when a five-argument merchant_statement already carries 778's
-- markers; a clean database, and a re-run of this file over its own body, both
-- pass through.
DO $guard_777$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public.merchant_statement(uuid,date,date,integer,integer)') IS NULL THEN
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public.merchant_statement(uuid,date,date,integer,integer)'::regprocedure);
  IF position('cash_owed' in v_def) > 0 OR position('commission_reversed' in v_def) > 0 THEN
    RAISE EXCEPTION '777: merchant_statement already carries the cash-refund line, which means 778 landed first. 777 must land before 778; 778 re-emits this function, so this order would silently drop the refund line and the reversed commission from the merchant statement. Nothing was changed.';
  END IF;
END
$guard_777$;

DROP FUNCTION IF EXISTS public.merchant_statement(uuid, date, date);

CREATE OR REPLACE FUNCTION public.merchant_statement(
  p_merchant_id uuid, p_from date, p_to date, p_limit integer DEFAULT 200, p_offset integer DEFAULT 0)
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
  v_limit integer;
  v_offset integer;
  v_total integer;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_to < p_from OR p_to - p_from > 366 THEN
    RAISE EXCEPTION 'INVALID_RANGE';
  END IF;
  IF NOT (public._is_merchant_owner_only(p_merchant_id)
          -- 652's guard, kept: the permission is checked against the
          -- merchant's own region, so a grant scoped to another region cannot
          -- read this merchant's money. The write-scope check stays as the
          -- second half of the gate.
          OR (public.admin_has_row_permission('FINANCIAL_VIEW',
                                             public._merchant_region_id(p_merchant_id)) /* 652 */
              AND public._admin_write_scope(public._merchant_region_id(p_merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  v_limit := least(greatest(COALESCE(p_limit, 200), 1), 500);
  v_offset := greatest(COALESCE(p_offset, 0), 0);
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
                     FROM (SELECT * FROM base ORDER BY created_at, id LIMIT v_limit OFFSET v_offset) b), '[]'::jsonb),
         jsonb_build_object('orders', (SELECT count(*) FROM base WHERE NOT refunded),
                            'goods', (SELECT COALESCE(sum(goods), 0) FROM base WHERE NOT refunded),
                            'delivery_fee', (SELECT COALESCE(sum(delivery_fee), 0) FROM base WHERE NOT refunded),
                            'commission', (SELECT COALESCE(sum(commission_amount), 0) FROM base WHERE NOT refunded),
                            'net', (SELECT COALESCE(sum(net_amount), 0) FROM base WHERE NOT refunded),
                            'orders_without_commission', (SELECT count(*) FROM base WHERE NOT refunded AND commission_amount IS NULL),
                            'refunded_orders', (SELECT count(*) FROM base WHERE refunded),
                            'truncated', (SELECT count(*)::bigint > v_offset::bigint + v_limit::bigint FROM base)),
         (SELECT count(*) FROM base)
    INTO v_rows, v_tot, v_total;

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
                            'page', jsonb_build_object(
                              'limit', v_limit, 'offset', v_offset,
                              'returned', COALESCE(jsonb_array_length(v_rows), 0),
                              'total', COALESCE(v_total, 0),
                              'has_more', COALESCE(v_total, 0)::bigint > v_offset::bigint + v_limit::bigint,
                              -- bigint on purpose: p_offset may be up to 2^31-1,
                              -- and integer addition of it plus a limit overflows.
                              'next_offset', CASE WHEN COALESCE(v_total, 0)::bigint > v_offset::bigint + v_limit::bigint
                                                  THEN (v_offset::bigint + v_limit::bigint)::integer ELSE NULL END),
                            'payout_requests', v_pay, 'ledger_entries', v_led);
END;
$function$;
REVOKE ALL ON FUNCTION public.merchant_statement(uuid, date, date, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_statement(uuid, date, date, integer, integer) TO authenticated;

DO $post$
BEGIN
  IF position('next_offset' in pg_get_functiondef('public.merchant_statement(uuid,date,date,integer,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '777 postcheck: the statement has no page object';
  END IF;
  IF to_regprocedure('public.merchant_statement(uuid,date,date)') IS NOT NULL THEN
    RAISE EXCEPTION '777 postcheck: the 3-argument statement still exists and would make calls ambiguous';
  END IF;
END
$post$;
