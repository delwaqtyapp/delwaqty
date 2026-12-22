-- 1413: fence off finalize_driver_earnings. Revoke EXECUTE; do not drop.
--
-- WHAT IT IS. A function no application calls, no cron job schedules and no app
-- knows about. One test does call it, as the owner: 533's
-- merchant_commission_wallet test asserts that a direct order is not paid twice,
-- and it runs as psql's postgres in the pgTAP job, which keeps EXECUTE - so the
-- client-role revoke below never reaches it. Verified across the tree: outside
-- its own definition, its GRANTs (000_baseline:24212-24214) and its REVOKE
-- (25109), the name appears only in that test and in 616's comment about
-- avoiding it. The repo's 13 cron.schedule calls schedule nothing of the kind,
-- and pg_cron was not installed at all until 2026-11-21
-- (docs/bughunt/2026-11-21-live-backend-hunt.md:540-558).
--
-- WHY IT IS DANGEROUS ANYWAY. An owner or a SETTLE admin can still run it by
-- hand, and a hand run:
--   * marks every 'computed', unlinked platform_commissions row for a member
--     'settled', and 'settled' is read across the system as commission
--     collected, while no money moves;
--   * writes a 'pending' row into platform_settlements, which is the regional
--     cash-remittance ledger (submit_settlement_request 500:166-198,
--     approve_settlement_request 000_baseline:5004-5010 settles
--     regional_collections). Nothing in it ever pays a driver.
-- It also cannot run on the path its own comment calls "the trusted system path
-- (service_role / pg_cron)": platform_settlements.admin_id is NOT NULL with no
-- default and this inserts auth.uid(), so a NULL uid raises 23502.
--
-- WHY REVOKE AND NOT DROP. A revoke leaves the body readable and reversible,
-- and if something does call it the failure is a loud permission error rather
-- than a missing function that surfaces somewhere else. Dropping would also
-- destroy the evidence of what it did.
--
-- WHAT IS NOT FIXED HERE. The captain payout path is driver_earnings plus
-- withdrawal_requests with an admin approval (423, 887), and it is untouched.
-- The driver's share is recorded twice, live in driver_earnings and dead in
-- platform_commissions.net_amount; the comments below say which one to report
-- from, so the next person does not pick the wrong table.
--
-- Idempotent: REVOKE and COMMENT are. Re-runnable on any database.
-- No top-level transaction control: the migration runner owns the transaction
-- (tool/migration_txn_lint.sh enforces this).
-- Rollback: supabase/rollback/1413_finalize_driver_earnings_revoke_rollback.sql
-- restores the baseline GRANTs and clears the three comments it sets.
-- Test: supabase/tests/1413_finalize_driver_earnings_revoke_test.sql.
DO $m$
BEGIN
  REVOKE EXECUTE ON FUNCTION public.finalize_driver_earnings(timestamp with time zone)
    FROM PUBLIC, anon, authenticated, service_role;

  IF has_function_privilege('authenticated',
        'public.finalize_driver_earnings(timestamp with time zone)', 'execute')
     OR has_function_privilege('anon',
        'public.finalize_driver_earnings(timestamp with time zone)', 'execute')
     OR has_function_privilege('service_role',
        'public.finalize_driver_earnings(timestamp with time zone)', 'execute') THEN
    RAISE EXCEPTION '1413 postcheck: a client role still holds EXECUTE on finalize_driver_earnings';
  END IF;
END
$m$;

COMMENT ON FUNCTION public.finalize_driver_earnings(timestamp with time zone) IS
'FENCED OFF BY 1413. No code, cron job, edge function or app calls this. It marks platform_commissions rows settled (read as commission collected) and writes a pending row into platform_settlements, the regional cash-remittance ledger, which pays no driver; its service_role/cron path cannot run because platform_settlements.admin_id is NOT NULL and this inserts auth.uid(). EXECUTE is revoked from authenticated and service_role so a hand run fails loudly. Do not re-grant without deciding whether this function should exist at all.';

COMMENT ON COLUMN public.platform_commissions.net_amount IS
'The member''s share of gross_amount after commission_amount, for every reference_type. For a driver leg (order_driver, ride) this is NOT the captain payout ledger and nothing pays it out: captain earnings are recorded in driver_earnings and paid through withdrawal_requests, whose status carries the payout state and whose review is an admin approval (887). finalize_driver_earnings, the only function that read this column as a payout, is fenced off by 1413. Do not report captain payouts from this column.';

COMMENT ON COLUMN public.driver_earnings.amount IS
'The captain earnings ledger: signed amounts, positive for earnings and negative for a withdrawal request (423). Do not read drivers.earnings_balance as the sum of this column - the balance also carries pending withdrawal holds and reversals, so the two can differ. The payout state is not recorded here at all: it lives on withdrawal_requests.status, reviewed by an admin (887). Report captain earnings from this ledger and captain payout state from withdrawal_requests, never from platform_commissions.net_amount, which records the same share and pays nothing.';
