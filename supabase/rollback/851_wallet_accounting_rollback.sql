-- Rollback for 851_wallet_accounting.sql.
-- Removes the core hook line, the helper, the RPCs and views, and the bucket columns, and
-- restores the merchant_cash_ledger kind CHECK without 'gift_cover'.
-- Compensation rows already written (type 'cancellation_compensation') are real money
-- movements and are NOT deleted.

DO $r$
DECLARE d text; call constant text := E'  PERFORM public._pay_shop_cancel_compensation(p_order_id);\n\n';
BEGIN
  IF EXISTS (SELECT 1 FROM public.merchant_cash_ledger WHERE kind = 'gift_cover') THEN
    RAISE EXCEPTION '851 rollback refused: gift_cover rows exist in merchant_cash_ledger';
  END IF;
  d := pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure);
  IF position('_pay_shop_cancel_compensation' IN d) > 0 THEN
    IF (length(d) - length(replace(d, call, ''))) / length(call) <> 1 THEN
      RAISE EXCEPTION '851 rollback: hook line not found exactly once in the core';
    END IF;
    EXECUTE replace(d, call, '');
  END IF;
END
$r$;

DROP FUNCTION IF EXISTS public._pay_shop_cancel_compensation(uuid);
DROP FUNCTION IF EXISTS public.my_wallet_summary(text, uuid);
DROP FUNCTION IF EXISTS public.my_day_movement(text, uuid, date);
DROP FUNCTION IF EXISTS public._wallet_resolve_account(text, uuid);
DROP VIEW IF EXISTS public.account_wallet_balances;
DROP VIEW IF EXISTS public.account_day_totals;

ALTER TABLE public.merchant_ledger            DROP CONSTRAINT IF EXISTS merchant_ledger_bucket_known;
ALTER TABLE public.merchant_cash_ledger       DROP CONSTRAINT IF EXISTS merchant_cash_ledger_bucket_known;
ALTER TABLE public.merchant_commission_ledger DROP CONSTRAINT IF EXISTS merchant_commission_ledger_bucket_known;
ALTER TABLE public.driver_earnings            DROP CONSTRAINT IF EXISTS driver_earnings_bucket_known;
ALTER TABLE public.driver_commission_ledger   DROP CONSTRAINT IF EXISTS driver_commission_ledger_bucket_known;
ALTER TABLE public.merchant_ledger            DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.merchant_cash_ledger       DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.merchant_commission_ledger DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.driver_earnings            DROP COLUMN IF EXISTS bucket;
ALTER TABLE public.driver_commission_ledger   DROP COLUMN IF EXISTS bucket;

ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT IF EXISTS merchant_cash_ledger_kind_check;
ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
  CHECK (kind IN ('stop_remittance_shortfall','guarantee_payout','customer_refusal',
                  'merchant_borne_excess','adjust'));

DO $post$
BEGIN
  IF to_regprocedure('public._pay_shop_cancel_compensation(uuid)') IS NOT NULL
     OR position('_pay_shop_cancel_compensation' IN
          pg_get_functiondef('public._cashier_cancel_delivery_core(uuid,text)'::regprocedure)) > 0
     OR EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema='public' AND column_name='bucket'
                   AND table_name IN ('merchant_ledger','merchant_cash_ledger','merchant_commission_ledger','driver_earnings','driver_commission_ledger')) THEN
    RAISE EXCEPTION '851 rollback postcheck: something was left behind';
  END IF;
END
$post$;
