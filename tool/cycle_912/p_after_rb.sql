DO $p$ BEGIN
 IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN RAISE EXCEPTION '970 rollback left the function'; END IF;
 IF (SELECT count(*) FROM wallet_transactions WHERE reference_type='customer_delivery_debt') <> 1 THEN RAISE EXCEPTION '970 rollback touched the wallet ledger'; END IF;
 -- the debt that was PAID must still read settled after the 970 rollback; a
 -- missing row must fail too, so this is null-safe and names one row
 IF (SELECT status FROM customer_delivery_debts ORDER BY created_at LIMIT 1) IS DISTINCT FROM 'settled' THEN RAISE EXCEPTION 'the paid debt did not stay settled across the 970 rollback'; END IF;
 RAISE NOTICE '970 rollback ok';
END $p$;
