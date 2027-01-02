-- Rollback for 1448. The migration creates one function and changes nothing else, so removing it puts
-- the tree back where it was. Grants and the REVOKE go with the function.
--
-- What this does NOT undo: nothing needs undoing. 1448 writes no row, alters no table, and the POS change
-- that calls it fails closed without it - the lookup answers "function not found" and the create window
-- shows its refusal sentence rather than creating a shop with a guessed owner.

DROP FUNCTION IF EXISTS public.cashier_lookup_merchant_by_phone(text);

-- The record, so the registry is not the only place that says this fix is gone: the registry row stays after
-- a rollback. Guarded for a database that predates the table, and an upsert because this file is written to
-- survive a second run.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1448', 'the merchant-phone owner lookup is gone: the create-shop window cannot name an owner')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
