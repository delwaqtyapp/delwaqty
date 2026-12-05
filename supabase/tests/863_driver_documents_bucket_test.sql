-- Test for migration 863: the driver-documents bucket exists in the repo.
-- Run after migration 863. Read-only: nothing here writes storage.
-- Verifies: the bucket row exists, is private, carries the intended limits,
-- the four driver_documents policies are present, and no policy on the bucket
-- admits anon.
BEGIN;
DO $t$
DECLARE
  v_mimes text[];
BEGIN
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'driver-documents'),
    '863: driver-documents bucket must exist (no migration created it before 863)';
  ASSERT (SELECT public FROM storage.buckets WHERE id = 'driver-documents') IS FALSE,
    '863: driver-documents bucket must be private';
  ASSERT (SELECT file_size_limit FROM storage.buckets WHERE id = 'driver-documents') = 10485760,
    '863: driver-documents file_size_limit must be 10 MB';
  SELECT allowed_mime_types INTO v_mimes FROM storage.buckets WHERE id = 'driver-documents';
  ASSERT v_mimes = ARRAY['image/jpeg','image/png','image/webp']::text[],
    '863: driver-documents must accept jpeg/png/webp only, got ' || coalesce(v_mimes::text,'NULL');

  ASSERT (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'storage' AND tablename = 'objects'
             AND policyname IN ('driver_documents_insert_owner','driver_documents_select_owner',
                                'driver_documents_update_owner','driver_documents_delete_owner')) = 4,
    '863: all four driver_documents policies must exist';

  -- The bucket must not be reachable by a signed-out visitor: every policy that
  -- names it is granted to authenticated only.
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'storage' AND tablename = 'objects'
       AND coalesce(qual, with_check, '') LIKE '%driver-documents%'
       AND (roles && ARRAY['anon','public']::name[])),
    '863: no storage policy on driver-documents may admit anon or public';
END
$t$;
ROLLBACK;
