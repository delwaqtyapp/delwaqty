DO $p$ DECLARE r jsonb; n int; bal numeric; d1 uuid := '00000000-0000-0000-0000-0000000000d1'; u1 uuid := '00000000-0000-0000-0000-0000000000a1'; u2 uuid := '00000000-0000-0000-0000-0000000000a2'; BEGIN
 INSERT INTO customer_delivery_debts(id,user_id,order_id,amount) VALUES (d1,u1,'00000000-0000-0000-0000-0000000000c1',15);
 INSERT INTO wallets(user_id,balance) VALUES (u1,10),(u2,100);
 -- unauthenticated, wrong customer
 PERFORM set_config('t.uid','',false);
 IF public.pay_my_delivery_debt(d1)->>'code' <> 'UNAUTHENTICATED' THEN RAISE EXCEPTION 'unauthenticated not refused'; END IF;
 PERFORM set_config('t.uid',u2::text,false);
 IF public.pay_my_delivery_debt(d1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'another customer could reach the debt'; END IF;
 -- not enough money: nothing moves
 PERFORM set_config('t.uid',u1::text,false);
 r := public.pay_my_delivery_debt(d1);
 IF r->>'code' <> 'INSUFFICIENT_BALANCE' OR (r->>'ok')::boolean THEN RAISE EXCEPTION 'short balance not refused: %', r; END IF;
 SELECT balance INTO bal FROM wallets WHERE user_id=u1; SELECT count(*) INTO n FROM wallet_transactions;
 IF bal <> 10 OR n <> 0 OR (SELECT status FROM customer_delivery_debts WHERE id=d1) <> 'open' THEN RAISE EXCEPTION 'short balance changed something: bal=% rows=%', bal, n; END IF;
 -- the balance would cover it later: still no automatic debit
 UPDATE wallets SET balance = 40 WHERE user_id=u1;
 IF (SELECT status FROM customer_delivery_debts WHERE id=d1) <> 'open' OR (SELECT count(*) FROM wallet_transactions) <> 0 THEN RAISE EXCEPTION 'a covering balance cleared the debt'; END IF;
 -- pays
 r := public.pay_my_delivery_debt(d1);
 IF r->>'code' <> 'OK' OR (r->>'new_balance')::numeric <> 25 THEN RAISE EXCEPTION 'pay failed: %', r; END IF;
 SELECT balance INTO bal FROM wallets WHERE user_id=u1;
 IF bal <> 25 OR (SELECT count(*) FROM wallet_transactions WHERE type='debit' AND reference_type='customer_delivery_debt' AND reference_id=d1 AND amount=15) <> 1 THEN RAISE EXCEPTION 'debit wrong: bal=%', bal; END IF;
 IF (SELECT status FROM customer_delivery_debts WHERE id=d1) <> 'settled' OR (SELECT settled_by FROM customer_delivery_debts WHERE id=d1) <> u1 THEN RAISE EXCEPTION 'debt not settled by the payer'; END IF;
 -- a second call does not debit again
 r := public.pay_my_delivery_debt(d1);
 IF r->>'code' <> 'INVALID_STATUS' THEN RAISE EXCEPTION 'second call: %', r; END IF;
 -- crash recovery: the debit exists but the debt reads open again -> duplicate, no second debit
 UPDATE customer_delivery_debts SET status='open', settled_at=NULL, settled_by=NULL WHERE id=d1;
 r := public.pay_my_delivery_debt(d1);
 SELECT balance INTO bal FROM wallets WHERE user_id=u1;
 IF r->>'code' <> 'OK' OR bal <> 25 OR (SELECT count(*) FROM wallet_transactions WHERE reference_id=d1) <> 1 THEN RAISE EXCEPTION 'duplicate debited twice: bal=% r=%', bal, r; END IF;
 -- another customer's money is untouched
 IF (SELECT balance FROM wallets WHERE user_id=u2) <> 100 THEN RAISE EXCEPTION 'other wallet moved'; END IF;
 -- grants (superuser: grants are read, not enforced)
 IF has_function_privilege('anon','public.pay_my_delivery_debt(uuid)','EXECUTE') OR NOT has_function_privilege('authenticated','public.pay_my_delivery_debt(uuid)','EXECUTE') THEN RAISE EXCEPTION 'grants wrong'; END IF;
 RAISE NOTICE '970 pay_my_delivery_debt ok';
END $p$;
