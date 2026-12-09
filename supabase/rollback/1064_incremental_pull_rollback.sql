-- 865 rollback: back to the 858 pull, without the cursor and without tombstones.
--
-- Restores the body 858 installs, byte for byte: md5 7a4d017ea0b277bd78b5d700a4310e70, length 1361.
-- Refuses while the 865 body is not the one it expects, so a rollback never runs
-- against a function somebody else changed.
--
-- What is lost: the tombstone rows. A till that already received a tombstone keeps
-- the removal it applied; a till that had not pulled yet will not hear about those
-- deletions again unless the product is deleted once more. Say so when rolling back
-- in production, and prefer fixing forward.
--
-- No top-level BEGIN/COMMIT. Idempotent: a database already on the 858 body is left alone.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)');
  IF v_src IS NULL THEN
    -- Already rolled back. Accept that ONLY when what is installed is exactly the body
    -- 858 installs, and let the restore below run again as a no-op: a rollback that
    -- refuses its own completed work is a rollback nobody can re-run in an emergency.
    SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)');
    ASSERT v_src IS NOT NULL AND md5(v_src) = '7a4d017ea0b277bd78b5d700a4310e70' AND length(v_src) = 1361,
      '865 rollback A0: neither the 865 body nor the pinned 858 body is installed';
  ELSE
    ASSERT md5(v_src) = 'd1d3fa35b875ee1d861a1c91a9d5c6cc' AND length(v_src) = 7144,
      '865 rollback A0: the pull is not the body 865 installs (d1d3fa35 / 7144). If 865 '
      'changed on purpose, re-pin this guard to the body it now installs, and re-check '
      'that the restore below still returns the till to the 858 shape. Do not paste a new '
      'hash until you have read what changed.';
  END IF;
END
$guard$;

DROP FUNCTION IF EXISTS public.cashier_sync_pull(uuid, timestamptz, timestamptz, bigint);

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

DROP TRIGGER IF EXISTS products_record_tombstone ON public.products;
DROP FUNCTION IF EXISTS public._products_record_tombstone();
DROP TABLE IF EXISTS public.pos_product_tombstones;


DO $chk$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = to_regprocedure('public.cashier_sync_pull(uuid,timestamptz)');
  ASSERT v_src IS NOT NULL AND md5(v_src) = '7a4d017ea0b277bd78b5d700a4310e70' AND length(v_src) = 1361,
    '865 rollback post: cashier_sync_pull is not the 858 body';
  ASSERT to_regclass('public.pos_product_tombstones') IS NULL, '865 rollback post: the tombstone table is still there';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'products_record_tombstone'),
    '865 rollback post: the products delete trigger is still there';
END
$chk$;
