-- Rollback for 1416: restores the comment 1407 shipped, including the sentence
-- that cites a decision nobody recorded. A rollback restores what was there; the
-- correction lives in 1416's own header and does not need restoring.
--
-- No top-level BEGIN/COMMIT: the applier wraps the batch.

COMMENT ON VIEW public.pharmacies_public IS
  '1407: the customer Services directory shape for a pharmacy - address, map '
  'point and a phone to call, nothing else. Active, licensed (approved and '
  'unexpired, proof still matching) pharmacies only; is_open is the effective '
  'open state (526 busy_until applied). No products, prices or order fields, '
  'by founder decision 2026-12-19.';
