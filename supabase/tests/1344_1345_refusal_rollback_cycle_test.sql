-- Run the actual forward and rollback files inside a transaction on the CI chain.
-- The first test executes the exact forward file in a subtransaction so its expected
-- exception can be checked without suppressing errors from later statements.
BEGIN;
SELECT plan(10);
\set forward64 `base64 -w0 supabase/migrations/1344_refusal_debt_and_reversal.sql`
CREATE TEMP TABLE zz1344_forward AS SELECT convert_from(decode(:'forward64', 'base64'), 'UTF8') AS body;
SELECT throws_ok($test$
  DO $try$
  BEGIN
    DELETE FROM supabase_migrations.schema_migrations WHERE version = '1320';
    IF NOT FOUND THEN RAISE EXCEPTION '1344 cycle setup: CI did not register 1320'; END IF;
    EXECUTE (SELECT body FROM zz1344_forward);
  END;
  $try$;
$test$, 'P0001', '1344 A0: migration 1320 must already be applied (registry entry missing)',
  'forward refuses with the named prerequisite when 1320 is absent from the registry');

CREATE TEMP TABLE zz1344_ids AS
SELECT gen_random_uuid() AS cu, gen_random_uuid() AS shop_owner, gen_random_uuid() AS shop,
       gen_random_uuid() AS charge_order, gen_random_uuid() AS debt_order, gen_random_uuid() AS debt;
GRANT SELECT ON zz1344_ids TO authenticated;
INSERT INTO auth.users(id, email)
SELECT cu, cu::text || '@example.invalid' FROM zz1344_ids
UNION ALL SELECT shop_owner, shop_owner::text || '@example.invalid' FROM zz1344_ids;
INSERT INTO public.users(id, email, full_name, role)
SELECT cu, cu::text || '@example.invalid', 'Cycle Customer', 'customer' FROM zz1344_ids
UNION ALL SELECT shop_owner, shop_owner::text || '@example.invalid', 'Cycle Merchant', 'merchant' FROM zz1344_ids
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
SELECT shop, shop_owner, 'Cycle Shop', 15, 20, 'active', true FROM zz1344_ids;
INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT charge_order,cu,shop,'cancelled',10,15,25,'pending' FROM zz1344_ids
UNION ALL SELECT debt_order,cu,shop,'cancelled',10,15,25,'pending' FROM zz1344_ids;
INSERT INTO public.customer_delivery_debts(id,user_id,order_id,amount)
SELECT debt,cu,debt_order,15 FROM zz1344_ids;

-- Use the real ledger writers. A nonzero fee must cause compensating entries;
-- deleting it, or skipping either half of the cycle, makes the assertions fail.
SELECT public._mwallet_post(shop,'refusal_delivery_fee',-15,charge_order,'cycle fixture fee',NULL)
FROM zz1344_ids;
SELECT set_config('delwaqty.wallet_credit_internal','on',true);
SELECT public._ensure_wallet(cu) FROM zz1344_ids;
SELECT public._wallet_credit(cu,40,'cycle fixture credit','credit',gen_random_uuid()) FROM zz1344_ids;
SELECT set_config('request.jwt.claim.sub',cu::text,true) FROM zz1344_ids;
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE zz1344_payment AS SELECT public.pay_my_delivery_debt(debt) AS result FROM zz1344_ids;
RESET ROLE;
SELECT is((SELECT result->>'code' FROM zz1344_payment),'OK','fixture: the customer collected the debt through 1345');
SELECT is((SELECT balance FROM public.merchant_commission_accounts a,zz1344_ids k WHERE a.merchant_id=k.shop),
          -15::numeric,'fixture: the real merchant ledger charge landed');
SELECT is((SELECT count(*) FROM public.wallet_transactions w,zz1344_ids k
            WHERE w.reference_id=k.debt AND w.reference_type='customer_delivery_debt' AND w.type='debit' AND w.amount=15),
          1::bigint,'fixture: the real wallet contains exactly one 15 debit');
CREATE TEMP TABLE zz1344_before AS
SELECT s.signature, pg_get_functiondef(to_regprocedure(s.signature)) AS def
FROM (VALUES ('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'),
             ('public._merchant_lock_state(uuid)'),
             ('public.captain_report_customer_refused(uuid,text)'),
             ('public.captain_report_customer_refused(uuid,text,text)'),
             ('public.pay_my_delivery_debt(uuid)')) s(signature);

\i supabase/rollback/1345_pay_my_delivery_debt_rollback.sql
\i supabase/rollback/1344_refusal_debt_and_reversal_rollback.sql
SELECT ok(to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NULL
      AND to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NULL
      AND to_regprocedure('public.get_my_order_block()') IS NULL,
      'rollback ran: the collector, reason overload and debt block are gone');
SELECT is((SELECT md5(prosrc) FROM pg_proc WHERE oid='public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure),
          '896f0e21cc62314a4926da489d1f2915','rollback restored the one 1320 merchant body');
SELECT ok((SELECT balance=0 FROM public.merchant_commission_accounts a, zz1344_ids k WHERE a.merchant_id=k.shop)
      AND (SELECT count(*) FROM public._912_cancellation_rows r JOIN public.merchant_commission_ledger l ON l.id=r.ledger_id
           JOIN zz1344_ids k ON r.merchant_id=k.shop WHERE r.written_by='rollback' AND l.kind='adjust' AND l.amount=15)=1,
      'rollback reached the ledger: a registered +15 cancellation cleared the fee');

\i supabase/migrations/1344_refusal_debt_and_reversal.sql
\i supabase/migrations/1345_pay_my_delivery_debt.sql
SELECT is((SELECT count(*) FROM zz1344_before WHERE def IS NOT NULL
                                     AND def=pg_get_functiondef(to_regprocedure(signature))),
          5::bigint,'reapply returns all five function definitions to the bytes captured before rollback');
SELECT ok((SELECT balance=-15 FROM public.merchant_commission_accounts a,zz1344_ids k WHERE a.merchant_id=k.shop)
      AND (SELECT count(*) FROM public._912_cancellation_rows r JOIN public.merchant_commission_ledger l ON l.id=r.ledger_id
           JOIN zz1344_ids k ON r.merchant_id=k.shop WHERE r.written_by='reapply' AND l.kind='adjust' AND l.amount=-15)=1
      AND (SELECT count(*) FROM public.merchant_commission_ledger l,zz1344_ids k
            WHERE l.merchant_id=k.shop AND l.order_id=k.charge_order AND l.kind='refusal_delivery_fee' AND l.amount=-15)=1,
      'reapply adds one registered -15 reversal and preserves the original fee row');
SELECT ok((SELECT status='settled' FROM public.customer_delivery_debts d, zz1344_ids k WHERE d.id=k.debt)
      AND (SELECT balance=25 FROM public.wallets w, zz1344_ids k WHERE w.user_id=k.cu)
      AND (SELECT count(*) FROM public.wallet_transactions w,zz1344_ids k
           WHERE w.reference_id=k.debt AND w.reference_type='customer_delivery_debt' AND w.type='debit' AND w.amount=15)=1,
      'the paid debt and its one actual debit survive the cycle without another debit');
SELECT * FROM finish();
ROLLBACK;
