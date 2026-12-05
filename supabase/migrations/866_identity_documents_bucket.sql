-- 866: the identity-documents storage bucket exists because a migration creates it.
--
-- Buckets on prod were made in the dashboard, which is why a fresh install had
-- none; from here a bucket exists because a migration creates it, or it does not exist.
--
-- WHY. The captain/provider ID photo goes to the private identity-documents
-- bucket. Policies on it have existed since the baseline, 405, 474, 478 and 790,
-- but no migration ever inserted the bucket row. On a clean database the first
-- document upload fails with objects_bucketId_fkey, so onboarding was not
-- turnkey. CI saw it: the 859 pgTAP could not insert an object.
--
-- WHAT. Same shape as 412: insert the bucket private and idempotent, then close
-- it if someone made it public. Image types the app uploads plus PDF
-- (upload_content_type.dart, allowPdf for private buckets). Size cap 10 MB, the
-- same as delivery-proofs: the 5 MB image cap in the profile data source applies
-- to the public bucket only, so a private ID PDF must not be refused at 5 MB.
-- ON CONFLICT DO NOTHING leaves a bucket that already exists on prod untouched
-- except for the private flag; its limits there are not changed by this file.
BEGIN;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('identity-documents', 'identity-documents', false, 10485760,
        ARRAY['image/jpeg','image/png','image/webp','application/pdf'])
ON CONFLICT (id) DO NOTHING;
UPDATE storage.buckets SET public = false
 WHERE id = 'identity-documents' AND public IS DISTINCT FROM false;

COMMIT;
