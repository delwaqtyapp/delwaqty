-- 866: after all migrations, on a clean database, the identity-documents bucket
-- exists and is private. End state only: nothing here creates the bucket.
BEGIN;

DO $$
DECLARE b storage.buckets%ROWTYPE;
BEGIN
  SELECT * INTO b FROM storage.buckets WHERE id = 'identity-documents';
  ASSERT FOUND, '866: bucket identity-documents does not exist after migrations';
  ASSERT b.public = false, '866: identity-documents must be private';
  ASSERT b.allowed_mime_types @> ARRAY['image/jpeg','image/png','image/webp','application/pdf'],
    '866: identity-documents must accept the image types and PDF, saw '||coalesce(b.allowed_mime_types::text,'NULL');
  ASSERT b.file_size_limit IS NOT NULL AND b.file_size_limit >= 5242880,
    '866: identity-documents size limit missing or under 5 MB, saw '||coalesce(b.file_size_limit::text,'NULL');
  -- an object can now be stored with no fixture bucket insert
  INSERT INTO storage.objects(bucket_id,name) VALUES('identity-documents', gen_random_uuid()::text||'/id-card-1.jpg');
  RAISE NOTICE '866 identity-documents bucket: all assertions passed';
END $$;

ROLLBACK;
