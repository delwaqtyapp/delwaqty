-- Rollback of 1399. No BEGIN/COMMIT.
-- Debts already settled by it stay settled, and the wallet debits it made stay in
-- wallet_transactions (append-only, reference_type 'customer_delivery_debt'): both
-- are facts about money that moved. Only the function goes.
DO $rb1399$
DECLARE
  v_n bigint;
BEGIN
  SELECT count(*) INTO v_n FROM public.wallet_transactions WHERE reference_type = 'customer_delivery_debt';
  DROP FUNCTION IF EXISTS public.pay_my_delivery_debt(uuid);
  IF v_n > 0 THEN
    RAISE NOTICE '1399 rollback: % wallet debit(s) for delivery debts stay in wallet_transactions', v_n;
  END IF;
END
$rb1399$;
