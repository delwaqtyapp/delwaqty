-- Teardown for the 1333 lock-order race. Runs from the driver's trap, so it runs whether the harness
-- passed, failed or was interrupted. Nothing here is conditional on state: every delete names a fixed
-- id from 1333_race_setup.sql, and a row that was never created deletes zero rows.
--
-- session_replication_role = replica, and why that is allowed here and nowhere else: the settlement
-- writes a row to public.merchant_commission_ledger, whose append-only trigger refuses a DELETE. The
-- trigger is right and the row is a fixture, so the harness disables triggers for the length of this
-- teardown session on a throwaway database. It is not a pattern for production repair, where the
-- append-only guard is the point.
SET session_replication_role = replica;
--
-- Order matters only where a foreign key says so. The settlement may have written commission rows and
-- stamped the obligation, so those go before the order and the captain.
DELETE FROM public.merchant_commission_ledger
 WHERE order_id = '13330000-0000-0000-0000-000000000008';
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
