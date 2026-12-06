-- Rollback for 855. Drops the adjust function, the preview, the ceiling function,
-- its guard trigger and column, and the append-only guard on the adjustments
-- table. Ledger rows of kind 'adjust' already posted stay in the 749 ledgers
-- (append-only), and the corrections they record stay in insurance_adjustments.
--
-- public.insurance_adjustments is deliberately NOT dropped. It is the only record
-- that binds a posted correction to its request key: the 749 ledger rows do not
-- carry the key. Dropping the table would let a request key that was retried
-- after a reinstall post the same correction a second time. So the rows stay,
-- with no RPC able to write them, and a reinstall of 855 finds the table already
-- there and keeps them. If the table must be removed, archive it first and keep
-- the archive with the ledger rows it explains:
--   CREATE TABLE public.insurance_adjustments_retained_855 AS
--     SELECT * FROM public.insurance_adjustments;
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
DROP TRIGGER IF EXISTS ps_insurance_ceiling_owner_only ON public.platform_settings;
DROP FUNCTION IF EXISTS public._trg_insurance_ceiling_owner_only();
DROP TRIGGER IF EXISTS ia_append_only ON public.insurance_adjustments;
DROP FUNCTION IF EXISTS public._trg_insurance_adjustments_append_only();
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS insurance_adjust_ceiling;
