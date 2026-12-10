-- 978_delete_attribution_rollback.sql
-- reverse
--
-- WHAT THIS UNDOES
--   Every trigger 978 installed, the two functions, the admin read RPC and the table.
--
-- WHAT IT CANNOT UNDO
--   The attribution rows already written are a record of deletions that really happened.
--   Dropping the table destroys that record, so this rollback prints the row count and the
--   oldest and newest timestamps BEFORE it drops anything. Read that notice: if the count is
--   not zero, the thing you are about to delete is the only evidence of who removed money
--   rows, and there is no copy anywhere else.
--
-- ORDER
--   Triggers first (on the 38 money tables and the registry), then the RPC, then the writer
--   and the append-only guard, then the table. Dropping the table first would leave triggers
--   pointing at a missing function for as long as the rest of the file takes to run.

DO $$
DECLARE
  v_tables text[] := ARRAY[
    'orders','order_items','order_payments','order_direct_payments','order_deposit_terms',
    'order_delivery_quotes','payment_transactions','wallets','wallet_transactions',
    'wallet_funding_requests','platform_commissions','platform_settlements','settlement_requests',
    'merchant_ledger','merchant_cash_ledger','merchant_cash_balances',
    'merchant_commission_accounts','merchant_commission_ledger','merchant_commission_topups',
    'merchant_payout_requests','merchant_cash_payout_requests','driver_earnings',
    'driver_commission_accounts','driver_commission_ledger','driver_commission_topups',
    'driver_tips_ledger','refund_requests','topup_requests','pos_sale_payments','pos_debt_ledger',
    'merchant_insurance_ledger','driver_insurance_ledger','insurance_adjustments','pos_sales',
    'regional_collections','pharmacy_transfer_ledger','merchant_insurance_withdrawals',
    'driver_insurance_withdrawals'
  ];
  v_t text; v_n bigint; v_oldest timestamptz; v_newest timestamptz;
BEGIN
  IF to_regclass('public.delete_attribution') IS NOT NULL THEN
    SELECT count(*), min(occurred_at), max(occurred_at) INTO v_n, v_oldest, v_newest
      FROM public.delete_attribution;
    RAISE NOTICE '978 rollback: dropping % attribution row(s), oldest %, newest % - this record exists nowhere else',
      v_n, coalesce(v_oldest::text, '(none)'), coalesce(v_newest::text, '(none)');
  END IF;

  FOREACH v_t IN ARRAY v_tables LOOP
    IF to_regclass('public.' || v_t) IS NOT NULL THEN
      EXECUTE format('DROP TRIGGER IF EXISTS trg_delete_attribution ON public.%I', v_t);
    END IF;
  END LOOP;

  IF to_regclass('supabase_migrations.schema_migrations') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS trg_delete_attribution ON supabase_migrations.schema_migrations;
  END IF;
END $$;

DROP FUNCTION IF EXISTS public.admin_delete_attribution(text, integer);
DROP FUNCTION IF EXISTS public._delete_attribution_writer();
DROP FUNCTION IF EXISTS public._delete_attribution_append_only();
DROP TABLE IF EXISTS public.delete_attribution;
