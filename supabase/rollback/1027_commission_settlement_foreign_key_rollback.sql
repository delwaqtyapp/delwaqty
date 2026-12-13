-- Rollback of 1027_commission_settlement_foreign_key.
--
-- Drops the foreign key and nothing else. No row is deleted, no column dropped, no link changed: the
-- constraint is the whole of what this migration adds, so removing it returns the table to exactly
-- the state it was in. That is why this rollback does not count or warn about anything: there is
-- nothing to lose.
--
-- What it does do is say what the database is again once it has run: commission rows may name a
-- settlement that does not exist, and a settlement may be deleted from under the rows it paid. If
-- that is not what the operator wants, the answer is not to run this rollback.

DO $rollback$
BEGIN
  IF to_regclass('public.platform_commissions') IS NULL THEN
    RAISE NOTICE '1027 rolled back: platform_commissions is absent, nothing to do';
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_settlement_id_fkey'
                    AND conrelid = 'public.platform_commissions'::regclass) THEN
    RAISE NOTICE '1027 rolled back: the foreign key was not present, nothing to do';
    RETURN;
  END IF;
  ALTER TABLE public.platform_commissions
    DROP CONSTRAINT platform_commissions_settlement_id_fkey;
  RAISE NOTICE '1027 rolled back: the foreign key is gone. Commission rows may again name a settlement that does not exist, and a settlement may be deleted from under the rows it paid.';
END
$rollback$;
