-- Run the actual forward and rollback files inside a transaction on the CI chain.
-- The first test executes the exact forward file in a subtransaction so its expected
-- exception can be checked without suppressing errors from later statements.
--
-- THE CYCLE RUNS IN REVERSE CHAIN ORDER: 1401, 1400, 1399, then 1398 - and
-- reapplies 1398, 1399, 1400, 1401. It has to. 1400 installs
-- captain_report_customer_refused(uuid, text, text), the refusing route,
-- 1401 widens the refund helper 1398 spliced, and 1399's collector writes
-- against 1398's debts table; 1398's rollback refuses to run while any of
-- the three is installed, which is the right refusal: rolling a migration
-- back while a later dependent is applied is not a supported operation.
-- The fix is the order rather than a relaxation of 1398's rollback checks.
--
-- Re-cut of #1814's 1344_1345 cycle test. The intermediate pins moved with
-- the ground: after the reverse run, _mwallet_post stands on the composed
-- pre-1398 body (533 + 749 + 1320 + 1354), the captain routes stand on
-- their 1338+1339+1386 bodies, and _order_refund_credited stands on the
-- body 1398's remainder branch leaves behind (1398's rollback keeps the
-- branch and its receipt ledger by design).
BEGIN;
SELECT plan(19);
\set forward64 `base64 -w0 supabase/migrations/1398_refusal_debt_and_reversal.sql`
CREATE TEMP TABLE zz1398_forward AS SELECT convert_from(decode(:'forward64', 'base64'), 'UTF8') AS body;
SELECT throws_ok($test$
  DO $try$
  BEGIN
    DELETE FROM supabase_migrations.schema_migrations WHERE version = '1320';
    IF NOT FOUND THEN RAISE EXCEPTION '1398 cycle setup: CI did not register 1320'; END IF;
    EXECUTE (SELECT body FROM zz1398_forward);
  END;
  $try$;
$test$, 'P0001', '1398 A0: migration 1320 must already be applied (registry entry missing)',
  'forward refuses with the named prerequisite when 1320 is absent from the registry');

CREATE TEMP TABLE zz1398_ids AS
SELECT gen_random_uuid() AS cu, gen_random_uuid() AS shop_owner, gen_random_uuid() AS shop,
       gen_random_uuid() AS charge_order, gen_random_uuid() AS debt_order, gen_random_uuid() AS debt;
GRANT SELECT ON zz1398_ids TO authenticated;
INSERT INTO auth.users(id, email)
SELECT cu, cu::text || '@example.invalid' FROM zz1398_ids
UNION ALL SELECT shop_owner, shop_owner::text || '@example.invalid' FROM zz1398_ids;
INSERT INTO public.users(id, email, full_name, role)
SELECT cu, cu::text || '@example.invalid', 'Cycle Customer', 'customer' FROM zz1398_ids
UNION ALL SELECT shop_owner, shop_owner::text || '@example.invalid', 'Cycle Merchant', 'merchant' FROM zz1398_ids
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
SELECT shop, shop_owner, 'Cycle Shop', 15, 20, 'active', true FROM zz1398_ids;
INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT charge_order,cu,shop,'cancelled',10,15,25,'pending' FROM zz1398_ids
UNION ALL SELECT debt_order,cu,shop,'cancelled',10,15,25,'pending' FROM zz1398_ids;
INSERT INTO public.customer_delivery_debts(id,user_id,order_id,amount)
SELECT debt,cu,debt_order,15 FROM zz1398_ids;

-- Use the real ledger writers. A nonzero fee must cause compensating entries;
-- deleting it, or skipping either half of the cycle, makes the assertions fail.
SELECT public._mwallet_post(shop,'refusal_delivery_fee',-15,charge_order,'cycle fixture fee',NULL)
FROM zz1398_ids;
SELECT set_config('delwaqty.wallet_credit_internal','on',true);
SELECT public._ensure_wallet(cu) FROM zz1398_ids;
SELECT public._wallet_credit(cu,40,'cycle fixture credit','credit',gen_random_uuid()) FROM zz1398_ids;
SELECT set_config('request.jwt.claim.sub',cu::text,true) FROM zz1398_ids;
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE zz1398_payment AS SELECT public.pay_my_delivery_debt(debt) AS result FROM zz1398_ids;
RESET ROLE;
SELECT is((SELECT result->>'code' FROM zz1398_payment),'OK','fixture: the customer collected the debt through 1399');
SELECT is((SELECT balance FROM public.merchant_commission_accounts a,zz1398_ids k WHERE a.merchant_id=k.shop),
          -15::numeric,'fixture: the real merchant ledger charge landed');
SELECT is((SELECT count(*) FROM public.wallet_transactions w,zz1398_ids k
            WHERE w.reference_id=k.debt AND w.reference_type='customer_delivery_debt' AND w.type='debit' AND w.amount=15),
          1::bigint,'fixture: the real wallet contains exactly one 15 debit');
-- Retained state is distinct from the business APIs that the rollback removes.
CREATE TEMP TABLE zz1398_receipts AS SELECT * FROM (VALUES
  ('insert_open',gen_random_uuid(),gen_random_uuid()),
  ('update_open',gen_random_uuid(),gen_random_uuid()),
  ('duplicate',gen_random_uuid(),gen_random_uuid()),
  ('old_gap',gen_random_uuid(),gen_random_uuid())
) AS cases(kind,oid,did);
INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,delivery_fee,total_amount,payment_status)
SELECT r.oid, k.cu, k.shop, 'cancelled', 10, 15, 25, 'pending'
FROM zz1398_receipts r CROSS JOIN zz1398_ids k;
INSERT INTO public.customer_delivery_debts(id,user_id,order_id,amount,status,settled_at,settled_by)
SELECT r.did,k.cu,r.oid,15,CASE WHEN r.kind='duplicate' THEN 'settled' ELSE 'open' END,
       CASE WHEN r.kind='duplicate' THEN now() END,
       CASE WHEN r.kind='duplicate' THEN k.cu END
FROM zz1398_receipts r CROSS JOIN zz1398_ids k;
INSERT INTO public.order_direct_payments(order_id,merchant_id,method_kind,payee_snapshot,state,agreed_fee,agreed_total)
SELECT r.oid,k.shop,'instapay','cycle fixture','paid_marked',15,25
FROM zz1398_receipts r CROSS JOIN zz1398_ids k WHERE r.kind='update_open';
-- Owner-only authorization is covered separately in 1398's behavior suite.
UPDATE public._1398_refusal_rollout SET arrival_gate_enabled=true WHERE id=1;
CREATE TEMP TABLE zz1398_owner_before AS
SELECT id, arrival_gate_enabled FROM public._1398_refusal_rollout WHERE id=1;
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d JOIN zz1398_receipts r ON r.did=d.id
          WHERE r.kind IN ('insert_open','update_open','old_gap') AND d.status='open'), 3::bigint,
  'fixture: all three reconciliation debts are open before the rollback');

CREATE TEMP TABLE zz1398_before AS
SELECT s.signature, pg_get_functiondef(to_regprocedure(s.signature)) AS def
FROM (VALUES ('public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'),
             ('public._merchant_lock_state(uuid)'),
             ('public._order_refund_credited(uuid)'),
             ('public.captain_report_customer_refused(uuid,text)'),
             ('public.captain_report_customer_refused(uuid,text,boolean)'),
             ('public.captain_report_customer_refused(uuid,text,text)'),
             ('public.captain_report_customer_refused(uuid,text,text,boolean)'),
             ('public.pay_my_delivery_debt(uuid)')) s(signature);

-- Reverse chain order. 1401 first: it widens the helper 1398 spliced, and
-- 1398's rollback refuses to guess under it. 1400 next: its refusing
-- three-argument route and hold trigger sit on the incident rows 1398's
-- rollback reasons about. Then 1399's collector, then 1398 itself.
\i supabase/rollback/1401_order_refund_credited_counts_remainders_rollback.sql
\i supabase/rollback/1400_refusal_collection_required_and_fee_held_rollback.sql
\i supabase/rollback/1399_pay_my_delivery_debt_rollback.sql
\i supabase/rollback/1398_refusal_debt_and_reversal_rollback.sql
SELECT ok(to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NULL
      AND to_regprocedure('public.captain_report_customer_refused(uuid,text,text)') IS NULL
      AND to_regprocedure('public.captain_report_customer_refused(uuid,text,text,boolean)') IS NULL
      AND to_regprocedure('public.get_my_order_block()') IS NULL,
      'rollback ran: the collector, reason overload, four-argument door and debt block are gone');
SELECT is((SELECT md5(prosrc) FROM pg_proc WHERE oid='public._mwallet_post(uuid,text,numeric,uuid,text,uuid)'::regprocedure),
          'bd8d9c2213db7cd370d56ee176abb94a','rollback restored the composed pre-1398 merchant body (533+749+1320+1354)');
SELECT is((SELECT md5(prosrc) FROM pg_proc WHERE oid='public.captain_report_customer_refused(uuid,text)'::regprocedure),
          '281d6f97924099d10585448cc4670242','rollback restored the 1386 two-argument captain body');
SELECT is((SELECT md5(prosrc) FROM pg_proc WHERE oid='public._order_refund_credited(uuid)'::regprocedure),
          '0e1f0038c5d7df8b5906c9f172418c9e','the refund helper stands where 1398 left it: its remainder branch survives rollback by design');
SELECT ok((SELECT balance=0 FROM public.merchant_commission_accounts a, zz1398_ids k WHERE a.merchant_id=k.shop)
      AND (SELECT count(*) FROM public._1398_cancellation_rows r JOIN public.merchant_commission_ledger l ON l.id=r.ledger_id
           JOIN zz1398_ids k ON r.merchant_id=k.shop WHERE r.written_by='rollback' AND l.kind='adjust' AND l.amount=15)=1,
      'rollback reached the ledger: a registered +15 cancellation cleared the fee');

SELECT ok(to_regclass('public._1398_refusal_rollout') IS NOT NULL,
  'rollback retains the private owner setting table');
INSERT INTO public.order_direct_payments(order_id,merchant_id,method_kind,payee_snapshot,state,agreed_fee,agreed_total,confirmed_at)
SELECT r.oid,k.shop,'instapay','cycle fixture','confirmed',15,25,now()
FROM zz1398_receipts r CROSS JOIN zz1398_ids k WHERE r.kind='insert_open';
UPDATE public.order_direct_payments p SET state='confirmed',confirmed_at=now()
FROM zz1398_receipts r WHERE p.order_id=r.oid AND r.kind='update_open';
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d JOIN zz1398_receipts r ON r.did=d.id
           WHERE r.kind IN ('insert_open','update_open') AND d.status='void'), 2::bigint,
  'both receipt paths close open debts while rollback is installed');
SELECT throws_like($duplicate$
  INSERT INTO public.order_direct_payments(order_id,merchant_id,method_kind,payee_snapshot,state,agreed_fee,agreed_total,confirmed_at)
  SELECT r.oid,k.shop,'instapay','cycle fixture','confirmed',15,25,now()
  FROM zz1398_receipts r CROSS JOIN zz1398_ids k WHERE r.kind='duplicate';
$duplicate$, 'DEBT_ALREADY_SETTLED:%', 'a second collection still refuses while rollback is installed');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.order_direct_payments p JOIN zz1398_receipts r ON p.order_id=r.oid
  WHERE r.kind='duplicate'), 'the refused duplicate did not commit a receipt');

-- Reproduce a receipt that already passed through the previous rollback gap.
ALTER TABLE public.order_direct_payments DISABLE TRIGGER trg_void_debt_on_direct_confirm_insert;
INSERT INTO public.order_direct_payments(order_id,merchant_id,method_kind,payee_snapshot,state,agreed_fee,agreed_total,confirmed_at)
SELECT r.oid,k.shop,'instapay','cycle fixture','confirmed',15,25,now()
FROM zz1398_receipts r CROSS JOIN zz1398_ids k WHERE r.kind='old_gap';
ALTER TABLE public.order_direct_payments ENABLE TRIGGER trg_void_debt_on_direct_confirm_insert;

\i supabase/migrations/1398_refusal_debt_and_reversal.sql
\i supabase/migrations/1399_pay_my_delivery_debt.sql
\i supabase/migrations/1400_refusal_collection_required_and_fee_held.sql
\i supabase/migrations/1401_order_refund_credited_counts_remainders.sql
SELECT ok((SELECT live.arrival_gate_enabled IS TRUE
             AND live.arrival_gate_enabled IS NOT DISTINCT FROM prior.arrival_gate_enabled
            FROM public._1398_refusal_rollout live JOIN zz1398_owner_before prior USING (id)),
  'the owner setting is unchanged after the cycle, not reset to default');
SELECT is((SELECT count(*) FROM public.customer_delivery_debts d JOIN zz1398_receipts r ON r.did=d.id
           WHERE r.kind IN ('insert_open','update_open','old_gap') AND d.status='void'), 3::bigint,
  'reapply preserves both rollback-time reconciliations and repairs the earlier receipt gap');
SELECT is((SELECT count(*) FROM zz1398_before WHERE def IS NOT NULL
                                     AND def=pg_get_functiondef(to_regprocedure(signature))),
          8::bigint,'reapply returns all eight function definitions to the bytes captured before rollback');
SELECT ok((SELECT balance=-15 FROM public.merchant_commission_accounts a,zz1398_ids k WHERE a.merchant_id=k.shop)
      AND (SELECT count(*) FROM public._1398_cancellation_rows r JOIN public.merchant_commission_ledger l ON l.id=r.ledger_id
           JOIN zz1398_ids k ON r.merchant_id=k.shop WHERE r.written_by='reapply' AND l.kind='adjust' AND l.amount=-15)=1
      AND (SELECT count(*) FROM public.merchant_commission_ledger l,zz1398_ids k
            WHERE l.merchant_id=k.shop AND l.order_id=k.charge_order AND l.kind='refusal_delivery_fee' AND l.amount=-15)=1,
      'reapply adds one registered -15 reversal and preserves the original fee row');
SELECT ok((SELECT status='settled' FROM public.customer_delivery_debts d, zz1398_ids k WHERE d.id=k.debt)
      AND (SELECT balance=25 FROM public.wallets w, zz1398_ids k WHERE w.user_id=k.cu)
      AND (SELECT count(*) FROM public.wallet_transactions w,zz1398_ids k
           WHERE w.reference_id=k.debt AND w.reference_type='customer_delivery_debt' AND w.type='debit' AND w.amount=15)=1,
      'the paid debt and its one actual debit survive the cycle without another debit');
SELECT * FROM finish();
ROLLBACK;
