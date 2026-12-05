-- Rollback for 798: the barcode lookup leaves the schema again.
--
-- A rollback pins the body the migration installs. The PR that changes a body
-- re-pins that body's rollback in the same commit. No child PR re-pins an
-- ancestor's rollback; it inherits the re-pinned file.
--
-- The pin below is the 798 body (md5 75071ebd8f9e7e31de9b938dbb68beba, length 1173), computed from the
-- migration file's own text with the same extraction the 690/693/796/797
-- rollbacks use (bytes between AS $function$ and $function$;). A database
-- holding a different body refuses this rollback: the function was revised
-- somewhere, and the revision needs its own rollback.
--
-- Nothing else changes: 798 creates one function and grants nothing beyond
-- EXECUTE to authenticated. Dropping it puts the publish sweep back on the
-- PostgREST read, which is denied, so a barcoded item created offline stays
-- local again - the state before the fix, not a worse one.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

DO $rollback$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_find_product_by_barcode(uuid, text)');
  v_src text;
  c_body_md5 constant text := '75071ebd8f9e7e31de9b938dbb68beba';
  c_body_len constant integer := 1173;
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '798 rollback: cashier_find_product_by_barcode is already absent';
    RETURN;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF v_src IS NULL THEN
    RETURN;
  END IF;
  ASSERT md5(v_src) = c_body_md5 AND length(v_src) = c_body_len,
    '798 rollback: cashier_find_product_by_barcode body drifted; this rollback was written for the 798 body only';

  DROP FUNCTION public.cashier_find_product_by_barcode(uuid, text);
END $rollback$;
