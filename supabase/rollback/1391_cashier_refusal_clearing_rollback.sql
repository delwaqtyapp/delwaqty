-- Rollback for 1391: the cashier refusal list goes away.
--
-- Re-cut of 1349's rollback. The fifteen rows go with the table, the two pharmacy rows
-- 1355 seeded included: rolling this carrier back removes the list the till reads, and
-- 1355's refusals keep happening unexplained until the carrier is applied again. That is
-- the same bargain 1349's rollback stated; a wrong row is still corrected by a migration,
-- never by this file.
--
-- 1140 created the table and 1349 carries it; the rollback drops what 1140 created, in the order
-- that leaves nothing behind: the policy first, then the table. The seed goes with the table.
--
-- This is not a repair. A database that rolls 1349 back loses the list the app reads to tell a
-- cashier what clears a refusal; the refusals themselves still happen, they just stop being
-- explained. Roll back only to remove the table, not to fix a wrong row in it - a wrong row is
-- corrected by a migration, and this file would take the other twelve with it.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DROP POLICY IF EXISTS cashier_refusal_clearing_read ON public.cashier_refusal_clearing;
DROP TABLE IF EXISTS public.cashier_refusal_clearing;

NOTIFY pgrst, 'reload schema';
