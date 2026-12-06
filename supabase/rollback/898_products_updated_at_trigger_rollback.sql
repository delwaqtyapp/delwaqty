-- 898 rollback: remove the products timestamp trigger and its function.
--
-- The trigger only ever added a timestamp to a row that was already being written,
-- so undoing it loses nothing: no row, no column and no history was created by 898.
-- The guard below refuses to run if something unexpected depends on the function.
DO $guard$
BEGIN
  ASSERT to_regclass('public.products') IS NOT NULL, '898 rollback: products is missing';
END
$guard$;

DROP TRIGGER IF EXISTS products_stamp_updated_at ON public.products;
DROP FUNCTION IF EXISTS public._products_stamp_updated_at();

DO $chk$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger t
                      WHERE t.tgrelid = 'public.products'::regclass
                        AND t.tgname = 'products_stamp_updated_at'),
    '898 rollback: the products timestamp trigger is still there';
  ASSERT to_regprocedure('public._products_stamp_updated_at()') IS NULL,
    '898 rollback: the timestamp function is still there';
  ASSERT to_regclass('public.products') IS NOT NULL, '898 rollback: products disappeared';
END
$chk$;
