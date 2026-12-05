-- 858: the till no longer sells a product the owner made unavailable.
--
-- cashier_sync_pull returned every product of the shop, including the ones with
-- is_available = false, so a hidden product stayed in the till's catalogue and
-- stayed sellable. The pull now returns only available products
-- (COALESCE(is_available, true): the column is nullable and NULL has always meant
-- available). That is the whole change to the function.
--
-- The filter alone is not enough: the till only upserts, so a product the server
-- stops returning would stay in its local cache. The client change in this PR
-- (PullApplier, full pull) removes cached server products the pull no longer
-- returns, with guards for an empty or failed pull. Customers are not touched.
--
-- Pre-image, pinned: md5 9eaddd7d9a51a42db2d6af522c54ee0c, length 1318 (the live body, read from prod).
-- No top-level BEGIN/COMMIT. Idempotent: a database already on the 858 body is left alone.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)');
  ASSERT v_src IS NOT NULL, '858 A0: cashier_sync_pull is missing';
  ASSERT (md5(v_src) = '9eaddd7d9a51a42db2d6af522c54ee0c' AND length(v_src) = 1318) OR (md5(v_src) = '7a4d017ea0b277bd78b5d700a4310e70' AND length(v_src) = 1361),
    '858 A0: cashier_sync_pull is not the body this migration was written against';
END
$guard$;

CREATE OR REPLACE FUNCTION public.cashier_sync_pull(p_merchant_id uuid, p_since timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR NOT public._is_merchant_owner_only(p_merchant_id) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  RETURN jsonb_build_object(
    'ok', true,
    'server_time', now(),
    'products', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', p.id, 'name', p.name, 'name_ar', p.name_ar, 'price', p.price,
        'stock', p.stock_quantity, 'reorder_level', p.reorder_level, 'barcode', p.barcode, 'updated_at', p.updated_at)), '[]'::jsonb)
       FROM public.products p
      WHERE p.merchant_id = p_merchant_id
        AND COALESCE(p.is_available, true)
        AND (p_since IS NULL OR p.updated_at > p_since)),
    'customers', (SELECT COALESCE(jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'phone', c.phone,
        'balance', COALESCE((SELECT sum(CASE WHEN l.kind='charge' THEN l.amount ELSE -l.amount END)
                              FROM public.pos_debt_ledger l WHERE l.customer_id = c.id), 0))), '[]'::jsonb)
       FROM public.pos_customers c WHERE c.merchant_id = p_merchant_id AND c.is_active),
    'open_shift', (SELECT jsonb_build_object('id', s.id, 'opened_at', s.opened_at, 'opening_float', s.opening_float)
       FROM public.pos_shifts s WHERE s.merchant_id = p_merchant_id AND s.closed_at IS NULL
       ORDER BY s.opened_at DESC LIMIT 1)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_sync_pull(uuid, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_sync_pull(uuid, timestamptz) TO authenticated;

DO $chk$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)');
  ASSERT v_src IS NOT NULL AND md5(v_src) = '7a4d017ea0b277bd78b5d700a4310e70' AND length(v_src) = 1361, '858 post: cashier_sync_pull body';
END
$chk$;
