-- 593: merchant logo / cover / product image upload failed for everyone. The clients upload to the public
-- profile-photos bucket under '<uid>/storefront|products|...', but storage.objects had NO policy for that
-- bucket (live: zero policies, zero objects), so every INSERT was refused by RLS.
-- Fix: owner-scoped write on the first path segment (the uid), the same shape as the identity-documents policies.
-- Reads stay public through the bucket flag (no SELECT policy added). Re-runnable.
DROP POLICY IF EXISTS profile_photos_insert_owner ON storage.objects;
CREATE POLICY profile_photos_insert_owner ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'profile-photos' AND (storage.foldername(name))[1] = auth.uid()::text);
DROP POLICY IF EXISTS profile_photos_update_owner ON storage.objects;
CREATE POLICY profile_photos_update_owner ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'profile-photos' AND (storage.foldername(name))[1] = auth.uid()::text)
  WITH CHECK (bucket_id = 'profile-photos' AND (storage.foldername(name))[1] = auth.uid()::text);
DROP POLICY IF EXISTS profile_photos_delete_owner ON storage.objects;
CREATE POLICY profile_photos_delete_owner ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'profile-photos' AND (storage.foldername(name))[1] = auth.uid()::text);
