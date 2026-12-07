-- 1132_pos_stock_wrappers_and_board.sql
-- Previously 981_pos_stock_wrappers_and_board.sql; renumbered to 1132 so the series can land in order.
-- The two atomic stock RPCs become doors onto pos_stock_apply, and the board the
-- till and the phone both read gets built from the batches.
--
-- adjust_stock and set_stock_absolute were the only writers that also kept
-- product_inventory in step. product_inventory is going away in 969, so both now
-- go through pos_stock_apply like everything else and keep their old signatures and
-- return shape, because callers exist in the app and in admin_upsert_product's
-- neighbourhood.

CREATE OR REPLACE FUNCTION public.adjust_stock(
  p_product_id uuid, p_delta int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_low_stock_threshold IS NOT NULL THEN
    UPDATE public.products SET reorder_level = GREATEST(p_low_stock_threshold, 0)
     WHERE id = p_product_id;
  END IF;

  -- A delta is a restock when it is positive and a sale-shaped removal when it is
  -- negative. The ledger says which, and the batch is chosen by the same rule every
  -- other writer uses.
  v_res := public._pos_stock_apply_internal(
             p_merchant_id => v_merchant,
             p_product_id  => p_product_id,
             p_op          => CASE WHEN p_delta >= 0 THEN 'restock' ELSE 'sale' END,
             p_qty         => abs(p_delta),
             p_place       => 'shelf',
             p_reason      => 'adjust_stock');

  IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
    RETURN v_res;
  END IF;
  RETURN jsonb_build_object('ok', true,
    'stock_quantity', (v_res->>'stock_quantity')::int,
    'is_in_stock', (v_res->>'stock_quantity')::int > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.adjust_stock(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.adjust_stock(uuid, int, int) TO authenticated;

CREATE OR REPLACE FUNCTION public.set_stock_absolute(
  p_product_id uuid, p_quantity int, p_low_stock_threshold int DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant uuid;
  v_res jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT merchant_id INTO v_merchant FROM public.products WHERE id = p_product_id;
  IF v_merchant IS NULL OR NOT public._is_merchant_owner_only(v_merchant) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  IF p_low_stock_threshold IS NOT NULL THEN
    UPDATE public.products SET reorder_level = GREATEST(p_low_stock_threshold, 0)
     WHERE id = p_product_id;
  END IF;

  v_res := public._pos_stock_apply_internal(
             p_merchant_id => v_merchant,
             p_product_id  => p_product_id,
             p_op          => 'count',
             p_qty         => GREATEST(p_quantity, 0),
             p_place       => 'shelf',
             p_reason      => 'set_stock_absolute');

  IF NOT COALESCE((v_res->>'ok')::boolean, false) THEN
    RETURN v_res;
  END IF;
  RETURN jsonb_build_object('ok', true,
    'stock_quantity', (v_res->>'stock_quantity')::int,
    'is_in_stock', (v_res->>'stock_quantity')::int > 0);
END;
$function$;
REVOKE ALL ON FUNCTION public.set_stock_absolute(uuid, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_stock_absolute(uuid, int, int) TO authenticated;

-- ─────────────────────────── the board ───────────────────────────
-- One call serves the till and the phone: shelf, store room, total, the warning
-- level, how fast it sells, how long it lasts, and the nearest expiry. Both ends
-- compute their alerts from the same numbers, so an offline till shows exactly what
-- the phone shows when it reconnects.
CREATE OR REPLACE FUNCTION public.cashier_inventory_board(
  p_merchant_id uuid,
  p_default_level integer DEFAULT 3,
  p_sales_days integer DEFAULT 30
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_days integer := GREATEST(COALESCE(p_sales_days, 30), 1);
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public.is_merchant_owner(p_merchant_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  RETURN (
    WITH sold AS (
      SELECT m.product_id, SUM(-m.qty) AS units
        FROM public.pos_stock_moves m
       WHERE m.merchant_id = p_merchant_id
         AND m.kind = 'sale'
         AND m.qty < 0
         AND m.created_at >= now() - make_interval(days => v_days)
       GROUP BY m.product_id
    ), batch_tot AS (
      SELECT b.product_id, b.id AS batch_id, b.expiry_date, b.batch_no, SUM(l.qty) AS qty
        FROM public.pos_stock_batches b
        JOIN public.pos_stock_levels l ON l.batch_id = b.id
       WHERE b.merchant_id = p_merchant_id AND l.qty > 0
       GROUP BY b.product_id, b.id, b.expiry_date, b.batch_no
    ), nearest AS (
      SELECT DISTINCT ON (bt.product_id) bt.product_id, bt.expiry_date, bt.batch_no, bt.qty
        FROM batch_tot bt
       WHERE bt.expiry_date IS NOT NULL
       ORDER BY bt.product_id, bt.expiry_date, bt.batch_id
    ), rows AS (
      SELECT p.id, p.name, p.name_ar, p.barcode, p.image_url,
             p.shelf_qty, p.store_qty,
             COALESCE(p.stock_quantity, 0) AS total,
             COALESCE(p.reorder_level, p_default_level) AS reorder_level,
             p.lead_time_days, p.tracks_expiry,
             n.expiry_date, n.batch_no,
             (n.expiry_date - current_date) AS days_to_expiry,
             COALESCE(s.units, 0) AS units_sold,
             CASE WHEN COALESCE(s.units, 0) > 0
                  THEN floor(COALESCE(p.stock_quantity, 0) / (s.units::numeric / v_days))
             END AS days_left
        FROM public.products p
        LEFT JOIN sold s ON s.product_id = p.id
        LEFT JOIN nearest n ON n.product_id = p.id
       WHERE p.merchant_id = p_merchant_id
         AND p.stock_quantity IS NOT NULL
    )
    SELECT jsonb_build_object(
      'ok', true,
      'generated_at', now(),
      'counters', jsonb_build_object(
        'products',      (SELECT count(*) FROM rows),
        'out_of_stock',  (SELECT count(*) FROM rows WHERE total <= 0),
        'low',           (SELECT count(*) FROM rows WHERE total > 0 AND total <= reorder_level),
        'expiring_soon', (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL
                            AND days_to_expiry >= 0 AND days_to_expiry <= lead_time_days),
        'expired',       (SELECT count(*) FROM rows WHERE days_to_expiry IS NOT NULL AND days_to_expiry < 0)
      ),
      'items', (
        SELECT COALESCE(jsonb_agg(
          jsonb_build_object(
            'id', r.id, 'name', r.name, 'name_ar', r.name_ar,
            'barcode', r.barcode, 'image_url', r.image_url,
            'shelf', r.shelf_qty, 'store', r.store_qty, 'total', r.total,
            'reorder_level', r.reorder_level, 'lead_time_days', r.lead_time_days,
            'tracks_expiry', r.tracks_expiry,
            'nearest_expiry', r.expiry_date, 'nearest_batch_no', r.batch_no,
            'days_to_expiry', r.days_to_expiry,
            'units_sold', r.units_sold, 'days_left', r.days_left,
            'needs_order', (r.total <= r.reorder_level
                            OR (r.days_left IS NOT NULL AND r.days_left <= r.lead_time_days)),
            'expiry_alert', (r.days_to_expiry IS NOT NULL AND r.days_to_expiry <= r.lead_time_days),
            -- The window each alert belongs to. A dismissal is stored against these
            -- keys, so an alert that lapsed while the till was offline cannot come
            -- back and the phone hides exactly what the till hid.
            'low_stock_key', to_char(current_date, 'YYYY-MM-DD'),
            'expiry_key', CASE WHEN r.expiry_date IS NOT NULL
                               THEN to_char(r.expiry_date, 'YYYY-MM-DD') END
          ) ORDER BY r.total ASC, r.name), '[]'::jsonb)
        FROM rows r
      )
    )
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_inventory_board(uuid, integer, integer) TO authenticated;

-- Dismissing an alert. One row per (product, rule, window); the till queues this
-- offline and pushes it, and the phone reads the same rows.
CREATE OR REPLACE FUNCTION public.cashier_alert_dismiss(
  p_merchant_id uuid,
  p_product_id uuid,
  p_rule text,
  p_dedupe_key text,
  p_client_op_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public.is_merchant_owner(p_merchant_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_rule NOT IN ('low_stock','expiry') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BAD_RULE');
  END IF;
  IF p_dedupe_key IS NULL OR btrim(p_dedupe_key) = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BAD_KEY');
  END IF;

  INSERT INTO public.pos_alert_dismissals
    (merchant_id, product_id, rule, dedupe_key, dismissed_by, client_op_id)
  VALUES (p_merchant_id, p_product_id, p_rule, btrim(p_dedupe_key), v_uid, p_client_op_id)
  ON CONFLICT (merchant_id, product_id, rule, dedupe_key) DO NOTHING;

  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_alert_dismiss(uuid, uuid, text, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cashier_alert_dismiss(uuid, uuid, text, text, uuid) TO authenticated;

-- The shortage list keeps its shape and now reads the derived totals. It answers
-- "what do I order", which is the same question the board answers, so it must not
-- grow its own copy of the rule.
CREATE OR REPLACE FUNCTION public.cashier_shortage_list(p_merchant_id uuid, p_default_level integer DEFAULT 3)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT (public.is_admin() OR public._is_merchant_owner_only(p_merchant_id)) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'items', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
               'id', p.id, 'name', p.name, 'name_ar', p.name_ar, 'barcode', p.barcode,
               'stock', p.stock_quantity,
               'shelf', p.shelf_qty, 'store', p.store_qty,
               'reorder_level', COALESCE(p.reorder_level, p_default_level),
               'lead_time_days', p.lead_time_days)
               ORDER BY p.stock_quantity ASC, p.name), '[]'::jsonb)
             FROM public.products p
             WHERE p.merchant_id = p_merchant_id AND p.is_available
               AND p.stock_quantity IS NOT NULL
               AND p.stock_quantity <= COALESCE(p.reorder_level, p_default_level)));
END;
$function$;
GRANT EXECUTE ON FUNCTION public.cashier_shortage_list(uuid, integer) TO authenticated;

NOTIFY pgrst, 'reload schema';
