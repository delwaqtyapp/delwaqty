-- Rollback of 1028_settlement_cannot_be_deleted.
--
-- Drops the triggers and the function, and gives DELETE and TRUNCATE back to authenticated. It
-- restores the grant state this file found, which is the state it should leave: a rollback that
-- removed a privilege the migration added but did not put back one it took away would leave the
-- database in a state neither the migration nor the baseline describes.
--
-- Order matters: the triggers come off before the function, or the function would be dropped while a
-- trigger still points at it. PostgreSQL would refuse that drop, so the order is also what makes the
-- rollback able to run at all.

DO $rollback$
BEGIN
  IF to_regclass('public.platform_settlements') IS NULL THEN
    RAISE NOTICE '1028 rolled back: platform_settlements is absent, nothing to do';
    RETURN;
  END IF;

  DROP TRIGGER IF EXISTS platform_settlements_no_delete ON public.platform_settlements;
  DROP TRIGGER IF EXISTS platform_settlements_no_truncate ON public.platform_settlements;
  DROP FUNCTION IF EXISTS public.platform_settlements_refuse_delete();

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'GRANT DELETE, TRUNCATE ON TABLE public.platform_settlements TO authenticated';
  END IF;

  RAISE NOTICE '1028 rolled back: a settlement can be deleted or truncated again, and authenticated holds DELETE and TRUNCATE as it did before this file';
END
$rollback$;
