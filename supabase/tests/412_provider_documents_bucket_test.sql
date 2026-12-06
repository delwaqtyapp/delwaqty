-- 412 pgTAP: provider-documents bucket exists, private, owner-scoped.
-- STAGING ONLY. Rolls everything back.
BEGIN;
DO $$ BEGIN
  -- The bucket id is 'provider-documents' (hyphen): 412_provider_documents_bucket_and_policies.sql:27
  -- inserts it that way. The storage POLICY names use underscores, the bucket does not.
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'provider-documents'),
    '412: provider-documents bucket must exist';
  ASSERT (SELECT public FROM storage.buckets WHERE id = 'provider-documents') IS FALSE,
    '412: provider-documents bucket must be private';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage'
    AND tablename = 'objects' AND policyname LIKE 'provider_documents%'),
    '412: provider_documents storage policies must exist';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'storage'
    AND tablename = 'objects' AND policyname LIKE 'provider_documents%'
    AND (qual LIKE '%auth.uid()%' OR with_check LIKE '%auth.uid()%')),
    '412: provider document access must be scoped to the owning uid';
END $$;
SELECT 'PASS412: provider-documents bucket is private and owner-scoped' result;
ROLLBACK;
