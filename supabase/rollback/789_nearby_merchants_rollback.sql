-- Rollback for 789: the proximity list is dropped. Nothing else changes - the
-- function is new, it replaces nothing, and the existing name search was never
-- touched.
--
-- WARNING: after this rollback a customer who does not know a shop's name has no
-- way to find one again, and a signed-out visitor sees no shop at all. That is
-- the hole 789 closed, restored deliberately.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DROP FUNCTION IF EXISTS public.nearby_merchants(numeric, numeric, integer);

DO $rollback$
BEGIN
  IF to_regprocedure('public.nearby_merchants(numeric,numeric,integer)') IS NOT NULL THEN
    RAISE EXCEPTION '789 rollback: nearby_merchants survived the drop';
  END IF;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
