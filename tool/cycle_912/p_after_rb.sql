DO $p$ BEGIN
 IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN RAISE EXCEPTION '970 rollback left the function'; END IF;
 IF (SELECT count(*) FROM wallet_transactions WHERE reference_type='customer_delivery_debt') <> 1 THEN RAISE EXCEPTION '970 rollback touched the wallet ledger'; END IF;
 IF (SELECT status FROM customer_delivery_debts LIMIT 1) <> 'settled' AND (SELECT status FROM customer_delivery_debts LIMIT 1) <> 'open' THEN RAISE EXCEPTION 'debt row changed'; END IF;
 RAISE NOTICE '970 rollback ok';
END $p$;
