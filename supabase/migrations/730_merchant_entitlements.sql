-- 730: merchant entitlements / settlement screen (R4-M02).
--
-- The gap (verified live 2026-12-04): after a delivered, cash-collected order
-- the merchant commission IS recorded in platform_commissions (3%, e.g. 1.50
-- on a 50 EGP subtotal, net 48.50) but no merchant-visible balance ever
-- shows it:
--   * the platform-ledger credit (merchant_ledger) is written only when the
--     merchant's settlement_model is NOT 'direct' (533 accrual);
--   * the prepaid commission wallet (merchant_commission_wallet, 533) posts
--     commission only for orders with an order_direct_payments row, i.e.
--     direct-transfer orders, never cash orders.
-- So a direct-model merchant's net lives only as a driver obligation
-- (driver_obligations, owed_to='merchant') and in platform_commissions.
-- The merchant wallet page reads merchant_wallet_status, which shows
-- balance 0 and an empty ledger for such an order.
--
-- This migration adds ONE read-only aggregate RPC, my_merchant_entitlements,
-- for the caller's own merchant. It moves no money and writes nothing: it
-- joins the three places the money already is (prepaid wallet, platform
-- ledger, per-order commissions + driver obligations) and reports, per
-- order, what is due, from whom, and what is already credited/settled.
-- The merchant app shows it on a new entitlements screen linked from the
-- wallet page.
--
-- Due buckets, per order (net = gross - commission, from
-- platform_commissions reference_type='order'):
--   * 'drivers'  — direct model, an open obligation owed_to='merchant'
--                   (the driver collected the cash and owes the merchant);
--   * 'platform' — no open obligation and no platform-ledger credit yet
--                   (non-cash order, or platform model not yet credited);
--   * 'credited' — obligation settled, or a platform-ledger credit exists
--                   for the order (the net sits in the platform ledger
--                   balance, payable via a payout request).
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Rollback: supabase/rollback/730_merchant_entitlements_rollback.sql.

CREATE OR REPLACE FUNCTION public.my_merchant_entitlements(
  p_merchant_id uuid DEFAULT NULL
)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_m uuid;
  v_code text;
  v_owner uuid;
  v_name text;
  v_model text;
  v_prepaid_balance numeric;
  v_platform_balance numeric;
BEGIN
  SELECT m_id, m_code INTO v_m, v_code
    FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', v_code);
  END IF;

  SELECT owner_user_id, name, settlement_model
    INTO v_owner, v_name, v_model
    FROM public.merchants WHERE id = v_m;

  SELECT COALESCE(balance, 0) INTO v_prepaid_balance
    FROM public.merchant_commission_accounts WHERE merchant_id = v_m;
  v_prepaid_balance := COALESCE(v_prepaid_balance, 0);

  SELECT COALESCE(
           sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_platform_balance
    FROM public.merchant_ledger WHERE merchant_id = v_m;

  RETURN jsonb_build_object(
    'ok', true,
    'merchant_id', v_m,
    'merchant_name', v_name,
    'settlement_model', v_model,
    'currency', 'EGP',
    'prepaid', jsonb_build_object(
      'balance', v_prepaid_balance,
      'state', public._merchant_lock_state(v_m),
      'ledger', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
                 'kind', kind,
                 'order_ref', left(order_id::text, 8),
                 'amount', amount,
                 'balance_after', balance_after,
                 'created_at', created_at)
               ORDER BY id DESC)
          FROM (SELECT * FROM public.merchant_commission_ledger
                 WHERE merchant_id = v_m ORDER BY id DESC LIMIT 100) t),
        '[]'::jsonb)),
    'platform_ledger', jsonb_build_object(
      'balance', v_platform_balance,
      'entries', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
                 'entry_type', entry_type,
                 'order_ref', left(order_id::text, 8),
                 'amount', amount,
                 'description', description,
                 'created_at', created_at)
               ORDER BY created_at DESC)
          FROM (SELECT * FROM public.merchant_ledger
                 WHERE merchant_id = v_m ORDER BY created_at DESC LIMIT 100) t),
        '[]'::jsonb)),
    'orders', COALESCE((
      WITH pc AS (
        SELECT pc2.reference_id AS order_id,
               pc2.gross_amount, pc2.commission_rate,
               pc2.commission_amount, pc2.net_amount, pc2.currency
          FROM public.platform_commissions pc2
         WHERE pc2.member_id = v_owner
           AND pc2.reference_type = 'order'
      ),
      ob AS (
        SELECT DISTINCT ON (o2.order_id) o2.order_id, o2.status, o2.amount
          FROM public.driver_obligations o2
         WHERE o2.merchant_id = v_m AND o2.owed_to = 'merchant'
         ORDER BY o2.order_id, o2.created_at DESC
      ),
      rows AS (
        SELECT pc.order_id,
               o.status, o.payment_method, o.created_at,
               pc.gross_amount, pc.commission_rate,
               pc.commission_amount, pc.net_amount, pc.currency,
               ob.status AS obligation_status,
               ob.amount AS obligation_amount,
               EXISTS (SELECT 1 FROM public.merchant_ledger ml
                        WHERE ml.merchant_id = v_m
                          AND ml.order_id = pc.order_id
                          AND ml.entry_type = 'credit') AS ledger_credited
          FROM pc
          JOIN public.orders o ON o.id = pc.order_id
          LEFT JOIN ob ON ob.order_id = pc.order_id
      )
      SELECT jsonb_agg(jsonb_build_object(
               'order_id', order_id,
               'order_ref', left(order_id::text, 8),
               'status', status,
               'payment_method', payment_method,
               'gross', gross_amount,
               'rate', commission_rate,
               'commission', commission_amount,
               'net', net_amount,
               'currency', currency,
               'obligation_status', obligation_status,
               'obligation_amount', obligation_amount,
               'ledger_credited', ledger_credited,
               'due_bucket', CASE
                 WHEN obligation_status = 'settled' OR ledger_credited
                   THEN 'credited'
                 WHEN v_model = 'direct' AND obligation_status = 'open'
                   THEN 'drivers'
                 ELSE 'platform' END,
               'created_at', created_at)
             ORDER BY created_at DESC)
        FROM rows), '[]'::jsonb),
    'totals', (
      WITH pc AS (
        SELECT pc2.reference_id AS order_id,
               pc2.gross_amount, pc2.commission_amount, pc2.net_amount
          FROM public.platform_commissions pc2
         WHERE pc2.member_id = v_owner
           AND pc2.reference_type = 'order'
      ),
      rows AS (
        SELECT pc.*,
               EXISTS (SELECT 1 FROM public.driver_obligations o2
                        WHERE o2.order_id = pc.order_id
                          AND o2.merchant_id = v_m
                          AND o2.owed_to = 'merchant'
                          AND o2.status = 'open') AS obligation_open,
               EXISTS (SELECT 1 FROM public.driver_obligations o2
                        WHERE o2.order_id = pc.order_id
                          AND o2.merchant_id = v_m
                          AND o2.owed_to = 'merchant'
                          AND o2.status = 'settled') AS obligation_settled,
               EXISTS (SELECT 1 FROM public.merchant_ledger ml
                        WHERE ml.merchant_id = v_m
                          AND ml.order_id = pc.order_id
                          AND ml.entry_type = 'credit') AS ledger_credited
          FROM pc
      )
      SELECT jsonb_build_object(
        'orders_count', count(*),
        'gross_total', COALESCE(sum(gross_amount), 0),
        'commission_total', COALESCE(sum(commission_amount), 0),
        'net_total', COALESCE(sum(net_amount), 0),
        'due_drivers', COALESCE(sum(net_amount) FILTER (
          WHERE v_model = 'direct' AND obligation_open), 0),
        'due_platform', COALESCE(sum(net_amount) FILTER (
          WHERE NOT (obligation_settled OR ledger_credited)
            AND NOT (v_model = 'direct' AND obligation_open)), 0),
        'credited', COALESCE(sum(net_amount) FILTER (
          WHERE obligation_settled OR ledger_credited), 0),
        'net_due', COALESCE(sum(net_amount) FILTER (
          WHERE NOT (obligation_settled OR ledger_credited)), 0))
        FROM rows)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.my_merchant_entitlements(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_merchant_entitlements(uuid) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
