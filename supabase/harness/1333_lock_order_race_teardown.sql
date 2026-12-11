-- Teardown for the 1333 lock-order race. Runs from the driver's trap, so it runs whether the harness
-- passed, failed or was interrupted. Nothing here is conditional on state: every delete names a fixed
-- id from 1333_race_setup.sql, and a row that was never created deletes zero rows.
--
-- IT DELETES EVERY TABLE THE SETTLEMENT WRITES, not just the fixtures. admin_settle_for_shop reaches
-- money through _749_settle_obligation, which posts both commission legs (_dwallet_post and
-- _mwallet_post: driver_commission_accounts, driver_commission_ledger, merchant_commission_accounts,
-- merchant_commission_ledger), writes merchant_cash_ledger and merchant_cash_balances, inserts a
-- platform_commissions row, and 1324's body inserts two notifications. None of those has a foreign key
-- to the fixtures - the commission accounts key on a bare merchant_id or driver_id, the ledgers on a
-- bare order_id - so nothing cascades even with triggers on, and the fixed ids mean a leftover row is
-- attached to the next run's fixtures. That is not cosmetic: _dwallet_post and _mwallet_post insert
-- with ON CONFLICT (order_id, kind) DO NOTHING and return NULL when the row is already there, so a
-- rerun against a half-torn-down database would re-post the merchant leg onto the carried balance
-- while the driver leg silently no-ops, and still print PASS. The setup's DIRTY1333RACE preflight is
-- the second line: if a table the settlement writes is added later and this file is not updated, the
-- next run refuses to start instead of measuring the previous run's balances.
--
-- session_replication_role = replica, and why that is allowed here and nowhere else: the settlement
-- writes rows whose append-only triggers refuse a DELETE (merchant_commission_ledger and its driver
-- twin). Those triggers are right and these rows are fixtures, so the harness disables triggers for
-- the length of this teardown session on a throwaway database. It is not a pattern for production
-- repair, where the append-only guard is the point.
SET session_replication_role = replica;
--
-- Order matters only where a foreign key says so. The settlement may have written commission, cash
-- and notification rows and stamped the obligation, so those go before the order and the captain.
DELETE FROM public.notifications
 WHERE user_id IN ('13330000-0000-0000-0000-000000000002', '13330000-0000-0000-0000-000000000003',
                   '13330000-0000-0000-0000-000000000004', '13330000-0000-0000-0000-000000000005',
                   '13330000-0000-0000-0000-00000000000b');
DELETE FROM public.platform_commissions
 WHERE reference_id = '13330000-0000-0000-0000-000000000008';
DELETE FROM public.merchant_cash_ledger
 WHERE order_id = '13330000-0000-0000-0000-000000000008'
    OR merchant_id = '13330000-0000-0000-0000-000000000006';
DELETE FROM public.merchant_cash_balances
 WHERE merchant_id = '13330000-0000-0000-0000-000000000006';
DELETE FROM public.driver_commission_ledger
 WHERE order_id = '13330000-0000-0000-0000-000000000008'
    OR driver_id = '13330000-0000-0000-0000-000000000007';
DELETE FROM public.merchant_commission_ledger
 WHERE order_id = '13330000-0000-0000-0000-000000000008'
    OR merchant_id = '13330000-0000-0000-0000-000000000006';
DELETE FROM public.driver_commission_accounts
 WHERE driver_id = '13330000-0000-0000-0000-000000000007';
DELETE FROM public.merchant_commission_accounts
 WHERE merchant_id = '13330000-0000-0000-0000-000000000006';
DELETE FROM public.driver_wallet_notices
 WHERE driver_id = '13330000-0000-0000-0000-000000000007';
DELETE FROM public.cash_settlement_queue
 WHERE id = '13330000-0000-0000-0000-00000000000a';
DELETE FROM public.driver_obligations
 WHERE id = '13330000-0000-0000-0000-000000000009';
DELETE FROM public.orders
 WHERE id = '13330000-0000-0000-0000-000000000008';
DELETE FROM public.drivers
 WHERE id = '13330000-0000-0000-0000-000000000007';
DELETE FROM public.merchants
 WHERE id = '13330000-0000-0000-0000-000000000006';
DELETE FROM public.admin_permission_grants
 WHERE admin_id = '13330000-0000-0000-0000-000000000003';
DELETE FROM public.admin_region_assignments
 WHERE admin_id = '13330000-0000-0000-0000-000000000003';
DELETE FROM public.admin_management
 WHERE admin_id = '13330000-0000-0000-0000-000000000003';
DELETE FROM public.users
 WHERE id IN ('13330000-0000-0000-0000-000000000002', '13330000-0000-0000-0000-000000000003',
              '13330000-0000-0000-0000-000000000004', '13330000-0000-0000-0000-000000000005',
              '13330000-0000-0000-0000-00000000000b');
DELETE FROM auth.users
 WHERE id IN ('13330000-0000-0000-0000-000000000002', '13330000-0000-0000-0000-000000000003',
              '13330000-0000-0000-0000-000000000004', '13330000-0000-0000-0000-000000000005',
              '13330000-0000-0000-0000-00000000000b');
DELETE FROM public.regions
 WHERE id = '13330000-0000-0000-0000-000000000001';
SELECT 'TEARDOWN1333RACE ok' AS result;
