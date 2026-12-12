-- Rollback for 1294_table_default_acl_guard.sql.
--
-- Removes the detectors and the guard. Nothing else was created and no grant was changed, so nothing
-- else is restored. A migration that called the guard before creating a table will fail with
-- "function public.assert_table_default_clean(text, name) does not exist" if it runs after this
-- rollback, which is the correct failure: the guard is the thing that made the creation deliberate.
--
-- DROP ... IF EXISTS on both, so a rollback after a partial apply still leaves the database without
-- them rather than stopping halfway.

DROP FUNCTION IF EXISTS public.assert_table_default_clean(text, name);
DROP FUNCTION IF EXISTS public.client_granting_table_defaults();
DROP FUNCTION IF EXISTS public.client_granting_default_privileges();

DO $r$
BEGIN
  IF to_regprocedure('public.assert_table_default_clean(text, name)') IS NOT NULL
     OR to_regprocedure('public.client_granting_table_defaults()') IS NOT NULL
     OR to_regprocedure('public.client_granting_default_privileges()') IS NOT NULL THEN
    RAISE EXCEPTION '1294 rollback: a function survived the drop, so the rollback did not do its job';
  END IF;
  RAISE NOTICE '1294 rollback: the detectors and the guard are gone; no grant or table was changed by 1294, so none is restored';
END
$r$;
