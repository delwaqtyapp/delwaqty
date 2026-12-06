-- Rollback for 855: remove the capability, keep the records.
--
-- Dropped: the three owner RPCs. After this, nothing can post a correction, read
-- the confirm screen, or set the ceiling.
--
-- Kept on purpose, because each one protects money records that must outlive an
-- uninstall:
--   * public.insurance_adjustments and its rows. It is the only record that binds
--     a posted correction to its request key; the 749 ledger rows do not carry
--     the key. Dropping it would let a request key that is retried after a
--     reinstall post the same correction a second time. There is no archive step
--     here for that reason: an archive copy is not read by the reinstalled
--     function, so copying the rows and dropping the table would reopen the
--     double posting the table exists to prevent. A reinstall of 855 finds the
--     table already there and keeps it.
--   * the append-only triggers on it, so a retained row cannot be edited,
--     deleted or truncated away between the rollback and a reinstall: the row
--     trigger covers UPDATE and DELETE, the statement trigger covers TRUNCATE.
--   * platform_settings.insurance_adjust_ceiling and its CHECK, with the owner-set
--     value in it, and the owner-only guard trigger on it. Dropping the column
--     would come back on reinstall as NULL, i.e. no ceiling at all, and a new
--     correction above the former limit could post before the owner sets it
--     again. The guard stays with it so the value cannot be changed by a
--     non-owner in the meantime.
--
-- ALSO REMOVE the 855 test file in the same change. CI runs every .sql file under
-- supabase/tests because it exists; there is no list to edit:
--   git rm supabase/tests/855_insurance_owner_adjust_test.sql
DO $r$
BEGIN
  IF to_regprocedure('public.owner_adjust_insurance_balance(text,uuid,numeric,text,text)') IS NULL THEN
    RAISE EXCEPTION '855 rollback: 855 not applied';
  END IF;
END $r$;

DROP FUNCTION IF EXISTS public.owner_adjust_insurance_balance(text, uuid, numeric, text, text);
DROP FUNCTION IF EXISTS public.insurance_adjust_preview(text, uuid, numeric);
DROP FUNCTION IF EXISTS public.set_insurance_adjust_ceiling(numeric, text);
