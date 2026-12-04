-- Rollback for 726: the demo-shop removal tool goes away.
--
-- WARNING: after this rollback demo shops can no longer be purged completely
-- (only the 523 admin_delete_merchant path remains), and the is_demo marks
-- are lost. Any shop purged while 726 was live stays purged — a rollback
-- cannot resurrect deleted rows. Run as the migration owner (postgres).
-- No top-level BEGIN/COMMIT.

DO $rollback726$
BEGIN
  DROP FUNCTION IF EXISTS public.admin_purge_demo_merchant(uuid, text);
  DROP FUNCTION IF EXISTS public.admin_set_merchant_demo(uuid, boolean);
  ALTER TABLE public.merchants DROP COLUMN IF EXISTS is_demo;
END
$rollback726$;
