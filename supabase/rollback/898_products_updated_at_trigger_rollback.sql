-- 898 rollback: remove the products timestamp trigger and its function.
--
-- The trigger only ever added a timestamp to a row that was already being written,
-- so undoing it loses nothing: no row, no column and no history was created by 898.
-- The guard below refuses to run if something unexpected depends on the function.

--
-- Every refusal in this file is RAISE EXCEPTION, never ASSERT: plpgsql.check_asserts is a
-- session setting, and a refusal that a session setting can disable is not a refusal. The
-- message is passed as a parameter to a bare '%' rather than written as the format string,
-- so a message that later gains a percent sign still raises the sentence it means to.

DO $guard$
BEGIN
  IF to_regclass('public.products') IS NULL THEN
    RAISE EXCEPTION '%', '898 rollback: products is missing';
  END IF;
END
$guard$;

DROP TRIGGER IF EXISTS products_stamp_updated_at ON public.products;
DROP FUNCTION IF EXISTS public._products_stamp_updated_at();

DO $chk$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger t
              WHERE t.tgrelid = 'public.products'::regclass
                AND t.tgname = 'products_stamp_updated_at') THEN
    RAISE EXCEPTION '%', '898 rollback: the products timestamp trigger is still there';
  END IF;
  IF to_regprocedure('public._products_stamp_updated_at()') IS NOT NULL THEN
    RAISE EXCEPTION '%', '898 rollback: the timestamp function is still there';
  END IF;
  IF to_regclass('public.products') IS NULL THEN
    RAISE EXCEPTION '%', '898 rollback: products disappeared';
  END IF;
END
$chk$;
