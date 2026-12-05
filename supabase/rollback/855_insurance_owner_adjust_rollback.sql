-- Rollback for 855. Drops the adjust function, the preview, the settings
-- function and the tables. Ledger rows of kind 'adjust' already posted stay in
-- the 749 ledgers (append-only); only the adjustments record and the ceiling go.
--
-- ALSO REMOVE the 855 test line from the CI list, in the same change:
--   sed -i '/855_insurance_owner_adjust_test/d' .github/workflows/ci.yml
DO $r$
BEGIN
  IF to_regclass('public.insurance_adjustments') IS NULL THEN
    RAISE EXCEPTION '855 rollback: 855 not applied';
  END IF;
END $r$;

DROP FUNCTION IF EXISTS public.owner_adjust_insurance_balance(text, uuid, numeric, text, text);
DROP FUNCTION IF EXISTS public.insurance_adjust_preview(text, uuid, numeric);
DROP FUNCTION IF EXISTS public.set_platform_setting(text, numeric, text);
DROP TRIGGER IF EXISTS ia_append_only ON public.insurance_adjustments;
DROP FUNCTION IF EXISTS public._trg_insurance_adjustments_append_only();
DROP TABLE IF EXISTS public.insurance_adjustments;
DROP TABLE IF EXISTS public.platform_settings;
