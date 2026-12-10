-- 978_delete_attribution_test.sql
-- pgTAP. Proves both directions of the fail-open rule: a money-table delete writes a row,
-- and a deliberately failing audit insert does not block the statement it is auditing.
BEGIN;
SELECT plan(16);

-- 978A: the table exists and the writer is SECURITY DEFINER, so a client delete is recorded
-- even though no client has INSERT on the audit table.
SELECT has_table('public', 'delete_attribution', '978A delete_attribution exists');
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid = to_regprocedure('public._delete_attribution_writer()')),
          true, '978B the writer is SECURITY DEFINER');

-- 978C-F: a delete on a money table is recorded, with the row it removed.
INSERT INTO public.orders (id, subtotal, total_amount)
VALUES ('d9780000-0000-4000-8000-000000000001', 50.00, 65.00);

SET LOCAL application_name = 'zz978';

DELETE FROM public.orders WHERE id = 'd9780000-0000-4000-8000-000000000001';

SELECT is((SELECT count(*)::int FROM public.delete_attribution), 1, '978C one delete, one attribution row');
SELECT is((SELECT table_name FROM public.delete_attribution ORDER BY id DESC LIMIT 1),
          'public.orders', '978D the row names the table that was deleted from');
SELECT is((SELECT row_old->>'id' FROM public.delete_attribution ORDER BY id DESC LIMIT 1),
          'd9780000-0000-4000-8000-000000000001', '978E row_old carries the deleted row');
SELECT is((SELECT application_name FROM public.delete_attribution ORDER BY id DESC LIMIT 1),
          'zz978', '978F application_name is recorded');

-- 978G-H: the transaction and the session are recorded, so a row can be tied to a session.
SELECT is((SELECT txid FROM public.delete_attribution ORDER BY id DESC LIMIT 1),
          txid_current(), '978G the transaction id is recorded');
SELECT is((SELECT session_user_name::text FROM public.delete_attribution ORDER BY id DESC LIMIT 1),
          session_user::text, '978H the session user is recorded');

-- 978I: no client can write the table directly, so a forged row needs the writer.
SELECT is(has_table_privilege('authenticated', 'public.delete_attribution', 'INSERT'),
          false, '978I authenticated cannot INSERT into the attribution table');

-- 978J-K: append-only. Neither an UPDATE nor a DELETE is allowed.
SELECT throws_ok($$ UPDATE public.delete_attribution SET table_name = 'x' $$,
                 '42501', NULL, '978J the attribution table refuses UPDATE');
SELECT throws_ok($$ DELETE FROM public.delete_attribution $$,
                 '42501', NULL, '978K the attribution table refuses DELETE');

-- 978L-N: the triggers are on the money tables and the registry, and not on a non-money table.
-- Counted against the tables that EXIST, not a hard 38: 435_pharmacy_purge.sql
-- drops pharmacy_transfer_ledger, so a chain-built target has 37 and a target
-- that still carries the purged table has 38. Either way, every one is armed.
SELECT is((SELECT count(*)::int FROM pg_trigger t
            JOIN pg_class c ON c.oid = t.tgrelid
            JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE t.tgname = 'trg_delete_attribution' AND NOT t.tgisinternal
             AND n.nspname = 'public'),
          (SELECT count(*)::int FROM pg_class c
             JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relkind = 'r'
              AND c.relname = ANY (ARRAY[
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
                'driver_insurance_withdrawals'])),
          '978L armed on every money table that exists');
SELECT is((SELECT count(*)::int FROM pg_trigger t
            JOIN pg_class c ON c.oid = t.tgrelid
            JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE t.tgname = 'trg_delete_attribution' AND NOT t.tgisinternal
             AND n.nspname = 'supabase_migrations' AND c.relname = 'schema_migrations'),
          1, '978M armed on the migration registry');
SELECT is((SELECT count(*)::int FROM pg_trigger t
            JOIN pg_class c ON c.oid = t.tgrelid
           WHERE t.tgname = 'trg_delete_attribution' AND NOT t.tgisinternal
             AND c.relname = 'products'),
          0, '978N not armed on a non-money table');

-- 978O: FAIL-OPEN, proved rather than asserted. A constraint that refuses every insert makes
-- the audit insert fail; the delete it is auditing must still go through.
ALTER TABLE public.delete_attribution
  ADD CONSTRAINT zz978_refuse_all CHECK (false) NOT VALID;

INSERT INTO public.orders (id, subtotal, total_amount)
VALUES ('d9780000-0000-4000-8000-000000000002', 10.00, 12.00);

SELECT lives_ok($$ DELETE FROM public.orders WHERE id = 'd9780000-0000-4000-8000-000000000002' $$,
                '978O a delete proceeds even when its attribution row cannot be written');

ALTER TABLE public.delete_attribution DROP CONSTRAINT zz978_refuse_all;

-- 978P: the read surface is admin-only.
SELECT throws_ok($$ SELECT * FROM public.admin_delete_attribution(NULL, 10) $$,
                 '42501', NULL, '978P a non-admin cannot read the attribution table');

SELECT * FROM finish();
ROLLBACK;
