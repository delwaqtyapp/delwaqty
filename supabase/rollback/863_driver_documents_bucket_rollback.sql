-- Rollback for migration 863: the driver-documents bucket.
--
-- Careful, and deliberately narrow. On a fresh environment this file's
-- migration created the bucket, so dropping the row is a clean undo. On prod
-- the bucket existed before 863 with objects in it, and the migration only
-- restated its settings and policies - dropping it there would delete driver
-- identity documents.
--
-- So: drop the bucket row only when it holds no objects, and never drop the
-- policies (they are baseline 20047-20058 and predate 863).
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $rb$
BEGIN
  IF EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'driver-documents') THEN
    RAISE NOTICE '863 rollback: driver-documents still holds objects; leaving the bucket in place';
  ELSE
    DELETE FROM storage.buckets WHERE id = 'driver-documents';
  END IF;
END
$rb$;
