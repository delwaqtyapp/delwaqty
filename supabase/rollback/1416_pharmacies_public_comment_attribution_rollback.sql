-- Rollback for 1416: restores the comment 1407 shipped, including the sentence
-- that cites a decision nobody recorded. A rollback restores what was there; the
-- correction lives in 1416's own header and does not need restoring.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.
--
-- The view may not exist on this database - 1407 is above production's
-- high-water and the chain job holds out what production never ran - so the
-- rollback is guarded exactly as 1416 is, and a database without the view gets a
-- NOTICE rather than an error.

DO $comment$
BEGIN
  IF to_regclass('public.pharmacies_public') IS NULL THEN
    RAISE NOTICE '1416 rollback: public.pharmacies_public does not exist on this database, so there is no comment to restore. Nothing was changed.';
    RETURN;
  END IF;
  EXECUTE $sql$
COMMENT ON VIEW public.pharmacies_public IS
  '1407: the customer Services directory shape for a pharmacy - address, map '
  'point and a phone to call, nothing else. Active, licensed (approved and '
  'unexpired, proof still matching) pharmacies only; is_open is the effective '
  'open state (526 busy_until applied). No products, prices or order fields, '
  'by founder decision 2026-12-19.'
$sql$;
END $comment$;
