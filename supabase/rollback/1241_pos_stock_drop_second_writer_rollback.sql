-- 1241_pos_stock_drop_second_writer_rollback.sql
--
-- This rollback refuses, on purpose, and changes nothing.
--
-- 1241 drops public.auto_sync_product_inventory() and the trigger that called it. That function
-- was a second writer to the POS stock ledger: it moved products.stock_quantity from a trigger
-- path the stock writers did not know about. That is the disagreement between the ledger's sum and
-- the stock number that the 1239-1243 series exists to close.
--
-- Restoring it would not undo 1241. It would re-open the defect 1241 removes, and a rollback that
-- restores a defect by default is worse than no rollback at all: whoever runs it gets the hole
-- back, together with a message saying the change was reversed.
--
-- The undo for a deliberate removal is a new migration that reopens the decision, written by
-- whoever wants it reopened, with the reason recorded and a test that shows why a second writer is
-- wanted. It is not a script that puts the old function back because a coverage checker expects a
-- file to exist.
--
-- What this file does: raises, names what is missing, leaves the database untouched.

DO $rollback1241$
BEGIN
  RAISE EXCEPTION
    '1241 has no automatic rollback. It removes public.auto_sync_product_inventory(), a second writer to the POS stock ledger, and restoring that function would re-open the defect the 1239-1243 series closes. Reopening it is a new migration and a decision, not a rollback. Nothing has been changed.'
    USING ERRCODE = 'raise_exception',
          HINT = 'If this rollback is being run as part of a wider reversal, 1241 is the file that must stay applied.';
END
$rollback1241$;
