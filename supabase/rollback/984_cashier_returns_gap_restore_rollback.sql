-- Rollback for 984: the returns feature is removed and cashier_daily_close goes back to 837's body.
--
-- 984 installs 856's content on databases where 856 never ran. This rollback pins the body 984
-- installs (md5 103f581a16fb5ae132d9fa9e38b5abda, length 6462) and restores 837's (md5
-- b5a02ce2d41829d4254e5bb5ffc9d3ac, length 5315) - the same pin 856's own rollback carries,
-- because it is the same body.
--
-- Returns are money history. This REFUSES, deliberately, while pos_returns holds any row:
-- dropping the ledger would make every shift's expected cash that included returns wrong, and
-- the cash already handed back would have no record. Reverse or export those rows by hand
-- first, then roll back.
--
-- On production this is a real reversal: 984 created those objects there, so this removes what
-- 984 added. On a database where 856 ran, it removes 856's objects, exactly as 856's own
-- rollback would.
--
-- No top-level BEGIN/COMMIT.
-- Rollback for 984: returns are removed and cashier_daily_close goes back to the 837 body.
--
-- A rollback pins the body the migration installs: the guard holds the 856 close body
-- (md5 103f581a16fb5ae132d9fa9e38b5abda, length 6462) and restores the 837 body (md5 b5a02ce2d41829d4254e5bb5ffc9d3ac, length 5315).
--
-- Returns are money history. This REFUSES, deliberately, while pos_returns holds any row: dropping
-- the ledger would make every shift's expected cash that included returns wrong, and
-- the cash already handed back would have no record. Reverse or export those rows by
-- hand first, then roll back. After it, the till has no return path and the shift
-- close ignores returns (the pre-856 behaviour, restored deliberately).
-- No top-level BEGIN/COMMIT.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  ASSERT v_src IS NOT NULL AND md5(v_src) = '103f581a16fb5ae132d9fa9e38b5abda' AND length(v_src) = 6462,
    '984 rollback: cashier_daily_close is not the 856 body';
  ASSERT to_regclass('public.pos_returns') IS NOT NULL, '984 rollback: pos_returns is missing';
  ASSERT (SELECT count(*) FROM public.pos_returns) = 0,
    '984 rollback: pos_returns holds rows; they are cash history and must be handled by hand first';
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_stock_moves WHERE kind = 'return_undo'),
    '984 rollback: return_undo stock moves exist';
END
$guard$;

CREATE OR REPLACE FUNCTION public.cashier_daily_close(p_merchant_id uuid, p_shift_id uuid, p_closing_cash numeric, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text, p_opening_float numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_shift record;
  v_cash numeric; v_sales numeric; v_count integer;
  v_q integer; v_q_list jsonb;   -- 631: quarantined ops in this shift
  a public.cashier_actor_t;   -- 631
  v_float_was numeric;   -- 837: the opening float the server held before this close corrected it
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 631: the owner path is untouched (419's hard license raise included).
  -- A staff actor closes the shift with can_close_shift, a live staff row,
  -- an entitled shop and a verified device; cashier_license_check refuses
  -- non-owners by design, so the entitlement rides on the actor instead.
  -- Quarantined (perm_violation) sales are ordinary completed sales here,
  -- so they count in the reconciliation and never block the close.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    -- 419: daily close is fully gated (not a recovery op).
    PERFORM public.cashier_license_gate(p_merchant_id);
  ELSE
    a := public._cashier_actor(p_merchant_id, 'can_close_shift', p_device_id, p_device_secret,
                               p_device_id IS NOT NULL);
    IF a.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
  END IF;
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE id = p_shift_id AND merchant_id = p_merchant_id AND closed_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_NOT_OPEN'); END IF;
  -- 837: the till sends the drawer's starting cash as it holds it. A correction
  -- made after the opening had already synced reaches the server only here, so
  -- expected cash is computed on the figure the cashier actually worked with.
  -- Negative or absent figures change nothing.
  IF p_opening_float IS NOT NULL AND p_opening_float >= 0
     AND round(p_opening_float, 2) IS DISTINCT FROM v_shift.opening_float THEN
    v_float_was := v_shift.opening_float;
    UPDATE public.pos_shifts SET opening_float = round(p_opening_float, 2) WHERE id = p_shift_id;
    v_shift.opening_float := round(p_opening_float, 2);
  END IF;
  SELECT COALESCE(sum(s.total_amount), 0), count(*) INTO v_sales, v_count
    FROM public.pos_sales s WHERE s.shift_id = p_shift_id AND s.status = 'completed';
  SELECT COALESCE(sum(p.amount), 0) INTO v_cash
    FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id = p.sale_id
   WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND p.method = 'cash';
  -- Sales synced from the web POS have no pos_sale_payments rows; count their
  -- cash through the single payment_method column.
  v_cash := v_cash + COALESCE((SELECT sum(s.total_amount) FROM public.pos_sales s
    WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND s.payment_method = 'cash'
      AND NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id)), 0);
  -- 631: the quarantined line. A shift that accepted work the actor was not
  -- permitted to do must say so on the close, not only in the audit log.
  -- #1339: every quarantined op type that belongs to this shift counts, and the
  -- count is the TRUE total - the 20-row detail list is only a sample.
  WITH q AS (
    SELECT 'shift_open'::text AS kind, p_shift_id::text AS id, s.opened_at AS at, s.perm_violation AS flags
      FROM public.pos_shifts s
     WHERE s.id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'sale', s.id::text, s.created_at, s.perm_violation
      FROM public.pos_sales s
     WHERE s.shift_id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'debt_payment', d.id::text, d.created_at, d.perm_violation
      FROM public.pos_debt_ledger d
     WHERE d.merchant_id = p_merchant_id AND d.perm_violation IS NOT NULL
       AND d.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'insurance_sale', i.id::text, i.created_at, i.perm_violation
      FROM public.pos_insurance_sales i
     WHERE i.merchant_id = p_merchant_id AND i.perm_violation IS NOT NULL
       AND i.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'customer', l.entity_id, l.created_at, l.details->'perm_violation'
      FROM public.cashier_audit_log l
     WHERE l.merchant_id = p_merchant_id AND l.action = 'sync.customer_quarantined'
       AND l.created_at >= v_shift.opened_at
  )
  SELECT (SELECT count(*) FROM q),
         COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC)
                     FROM (SELECT * FROM q ORDER BY at DESC LIMIT 20) x), '[]'::jsonb)
    INTO v_q, v_q_list;
  UPDATE public.pos_shifts
     SET closed_at = now(), closing_cash = p_closing_cash,
         expected_cash = v_shift.opening_float + v_cash,
         totals = jsonb_build_object('sales_total', v_sales, 'sale_count', v_count,
                                     'cash_in', v_cash, 'opening_float', v_shift.opening_float,
                                     'opening_float_corrected_from', v_float_was,
                                     'quarantined_count', v_q, 'quarantined', v_q_list)
   WHERE id = p_shift_id;
  RETURN jsonb_build_object('ok', true, 'expected_cash', v_shift.opening_float + v_cash,
                            'sales_total', v_sales, 'sale_count', v_count,
                            'quarantined_count', v_q, 'quarantined', v_q_list);
END;
$function$;

DROP TRIGGER pos_sales_block_void_returned ON public.pos_sales;
DROP FUNCTION public._pos_block_void_returned();
DROP FUNCTION public.cashier_returns_list(uuid, int);
DROP FUNCTION public.cashier_return_undo(uuid, uuid, uuid);
DROP FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid);
DROP FUNCTION public.cashier_sale_returnable(uuid, text);
DROP FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric);
DROP FUNCTION public._pos_line_net(jsonb, numeric, int);
DROP FUNCTION public._pos_line_value(jsonb);
DROP TABLE public.pos_return_flags;
DROP TABLE public.pos_return_lines;
DROP TABLE public.pos_returns;
ALTER TABLE public.pos_stock_moves DROP CONSTRAINT pos_stock_moves_kind_check;
ALTER TABLE public.pos_stock_moves ADD CONSTRAINT pos_stock_moves_kind_check
  CHECK (kind IN ('sale','restock','count_adjustment','return','dispense','void_restore'));

REVOKE ALL ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric) TO authenticated;

DO $post$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  ASSERT md5(v_src) = 'b5a02ce2d41829d4254e5bb5ffc9d3ac' AND length(v_src) = 5315, '856 rollback post: cashier_daily_close body';
  ASSERT to_regclass('public.pos_returns') IS NULL, '856 rollback post: pos_returns survived';
END
$post$;
