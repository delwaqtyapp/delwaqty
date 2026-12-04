-- 718: the captain's debts become visible and payable; an admin can see a
-- captain's earnings and debts (C2).
--
-- Live holes, proven in code:
--   1. Money disagrees by screen. The finance centre headline "wallet
--      balance" comes from get_my_financial_summary (065) -> wallets.balance
--      (probe: 0.0 EGP), while the dashboard / performance / earnings-summary
--      RPCs (225/231/617) read the driver_earnings ledger (27.90, later
--      41.85). Trip credits never write wallets — only request_withdrawal
--      debits counters (225 header). The finance-centre page ALREADY loads
--      the ledger and contradicts its own top card.
--   2. Debt invisible. 6 open rows / 153.15 EGP (probe) in no screen.
--      Settlement exists server-side only: admin_create_settlement_code
--      (161) + driver_confirm_settlement (161 + 570 lockout) +
--      merchant_confirm_obligation_paid (161). ZERO Dart callers.
--   3. Admin blind. admin_drivers_page.dart has no earnings/balance/
--      obligation/wallet/financial mention. get_driver_earnings_summary
--      (617) ALREADY allows country admin; the app just never calls it for
--      another captain.
--
-- Fix: a read-only RPC returning one captain's open-debt total/count/
-- earliest-due plus the open rows, gated self-or-country-admin (mirrors
-- 617). The finance centre reads the ledger for its balance card and
-- recent transactions, shows the debt card with a confirm-settlement dialog,
-- and the admin drivers page gains a per-captain earnings + obligations view
-- with an issue-settlement-code button. No change to
-- get_my_financial_summary itself: 607 pins its body and it is money-track
-- territory — the agreement is Dart-only (see ADR-150).
-- A reversal row corrects a debt, so it subtracts from the open total.
-- Relation to open PR #544 (r4-cap05, 678): its get_my_driver_obligations
-- serves the captain's OWN list only (caller-scoped) for its debts page;
-- this RPC is the admin-capable summary, and the finance-centre card reuses
-- it so this PR is self-contained and merge-order independent. If #544
-- merges first, a rebase can unify the row shape on its DriverObligation.
-- Rollback: supabase/rollback/718_driver_obligations_summary_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

CREATE OR REPLACE FUNCTION public.get_driver_obligations_summary(p_driver_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ok boolean;
  v_total numeric;
  v_count integer;
  v_earliest timestamptz;
  v_currency text;
  v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM public.drivers d
     WHERE d.id = p_driver_id
       AND (d.user_id = auth.uid() OR public._is_country_admin_uid(auth.uid()))
  ) INTO v_ok;
  IF NOT COALESCE(v_ok, false) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- A reversal row corrects a debt, so it subtracts; goods/commission add.
  -- Only open rows count: settled / disputed / waived rows are history.
  SELECT COALESCE(SUM(CASE WHEN kind = 'reversal' THEN -amount ELSE amount END), 0),
         COUNT(*),
         MIN(due_at),
         COALESCE(MAX(currency), 'EGP')
    INTO v_total, v_count, v_earliest, v_currency
    FROM public.driver_obligations
   WHERE driver_id = p_driver_id AND status = 'open';
  -- Ordered by due date: the aggregate ORDER BY must reference the built
  -- row itself (due_at is not a column of the subquery); ISO timestamps
  -- sort chronologically as text.
  SELECT COALESCE(jsonb_agg(ob ORDER BY (ob->>'due_at')), '[]'::jsonb) INTO v_rows
    FROM (SELECT jsonb_build_object(
      'id', id, 'kind', kind, 'amount', amount, 'currency', currency,
      'owed_to', owed_to, 'status', status, 'due_at', due_at,
      'merchant_id', merchant_id, 'ride_id', ride_id, 'order_id', order_id,
      'created_at', created_at) AS ob
      FROM public.driver_obligations
     WHERE driver_id = p_driver_id AND status = 'open') s;
  RETURN jsonb_build_object(
    'ok', true,
    'open_total', v_total,
    'open_count', v_count,
    'earliest_due_at', v_earliest,
    'currency', v_currency,
    'obligations', v_rows
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.get_driver_obligations_summary(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_driver_obligations_summary(uuid) TO authenticated;
