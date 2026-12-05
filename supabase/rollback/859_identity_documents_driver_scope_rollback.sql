-- Rollback for 859: put back exactly the policy 405 installed.
BEGIN;
DROP POLICY IF EXISTS identity_documents_admin_scoped_read ON storage.objects;
CREATE POLICY identity_documents_admin_scoped_read ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'identity-documents'::text
    AND public._storage_doc_admin_scope(
          public._storage_uuid_segment(name, 1),
          'MEMBER_VIEW_DOCUMENTS')
  );
DROP FUNCTION IF EXISTS public._identity_doc_owner_is_driver_859(uuid);
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname='storage' AND tablename='objects'
                    AND policyname='identity_documents_admin_scoped_read'
                    AND qual LIKE '%MEMBER_VIEW_DOCUMENTS%') THEN
    RAISE EXCEPTION '859 rollback: the 405 policy was not restored';
  END IF;
END $$;
COMMIT;
