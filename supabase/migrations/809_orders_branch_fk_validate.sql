-- 809 — validate the branch foreign key 771 added NOT VALID.
--
-- Rollback: supabase/rollback/809_orders_branch_fk_validate_rollback.sql
-- Kept OUT of supabase/migrations on purpose: harness-suites.yml applies every
-- *.sql in that directory in name order, so a rollback file sitting there would
-- run straight after this migration and undo it in the same pass.
-- Number: renumbered 793 -> 809 (793 belongs to #675, which is in the merge group);
-- 809 is the next free number above 807.
--
-- 771 re-pointed orders.branch_id at ON DELETE SET NULL with NOT VALID, so
-- every new and updated order is checked but the existing rows were never
-- scanned: that scan blocks writes to orders and branches for its whole
-- duration, which is not something to hold inside the same transaction as the
-- rest of 771. This file does only the scan, in its own transaction, and
-- nothing else. If it fails, the foreign key is still enforced for new rows and
-- the failures name the orders that do not match a branch; fix those rows and
-- re-run this file. No top-level BEGIN/COMMIT.

ALTER TABLE public.orders VALIDATE CONSTRAINT orders_branch_id_fkey;

DO $post$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.orders'::regclass
                    AND conname = 'orders_branch_id_fkey'
                    AND convalidated) THEN
    RAISE EXCEPTION '809 postcheck: orders_branch_id_fkey is still not validated';
  END IF;
END
$post$;
