-- 585 v3: the profile-photos bucket has NO storage.objects policies on prod
-- (the baseline dump carries none for it), so RLS denies every client upload
-- with a 403 (store logo/cover, product photos, member profile photos).
-- Owner-scoped policies like the other member buckets, and (v3, storage audit
-- S8) additionally pinned to the folders clients legitimately use in this
-- bucket, so a misrouted personal document can never land here:
--   <uid>/products/%, <uid>/storefront/%   merchant app (direct storage calls)
--   <uid>/profile_photos/%                 signup + pending-verification photo
-- Every other caller goes elsewhere: identity documents -> identity-documents
-- (private, 103/478), avatars -> profiles, categories -> category-images,
-- driver docs -> driver-documents. The bucket is public, so public URLs keep
-- working for everyone; only the storage API is owner+folder scoped. Re-runnable.

INSERT INTO storage.buckets (id, name, public)
VALUES ('profile-photos', 'profile-photos', true)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS profile_photos_insert_owner ON storage.objects;
CREATE POLICY profile_photos_insert_owner ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'profile-photos'::text
    AND (storage.foldername(name))[1] = (auth.uid())::text
    AND (storage.foldername(name))[2] IN ('products', 'storefront', 'profile_photos')
  );

DROP POLICY IF EXISTS profile_photos_update_owner ON storage.objects;
CREATE POLICY profile_photos_update_owner ON storage.objects
  AS PERMISSIVE FOR UPDATE TO authenticated
  USING (
    bucket_id = 'profile-photos'::text
    AND (storage.foldername(name))[1] = (auth.uid())::text
    AND (storage.foldername(name))[2] IN ('products', 'storefront', 'profile_photos')
  )
  WITH CHECK (
    bucket_id = 'profile-photos'::text
    AND (storage.foldername(name))[1] = (auth.uid())::text
    AND (storage.foldername(name))[2] IN ('products', 'storefront', 'profile_photos')
  );

DROP POLICY IF EXISTS profile_photos_delete_owner ON storage.objects;
CREATE POLICY profile_photos_delete_owner ON storage.objects
  AS PERMISSIVE FOR DELETE TO authenticated
  USING (
    bucket_id = 'profile-photos'::text
    AND (storage.foldername(name))[1] = (auth.uid())::text
    AND (storage.foldername(name))[2] IN ('products', 'storefront', 'profile_photos')
  );

DROP POLICY IF EXISTS profile_photos_select_public ON storage.objects;
DROP POLICY IF EXISTS profile_photos_select_owner ON storage.objects;
CREATE POLICY profile_photos_select_owner ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'profile-photos'::text
    AND (storage.foldername(name))[1] = (auth.uid())::text
    AND (storage.foldername(name))[2] IN ('products', 'storefront', 'profile_photos')
  );
