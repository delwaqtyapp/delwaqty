-- Rollback for 585: drop the four profile-photos policies. The bucket row is
-- left as it is (it predates 585 on prod).
DROP POLICY IF EXISTS profile_photos_insert_owner ON storage.objects;
DROP POLICY IF EXISTS profile_photos_update_owner ON storage.objects;
DROP POLICY IF EXISTS profile_photos_delete_owner ON storage.objects;
DROP POLICY IF EXISTS profile_photos_select_public ON storage.objects;
DROP POLICY IF EXISTS profile_photos_select_owner ON storage.objects;
