-- 859: a captain's ID photo needs DRIVER_VERIFY, not document-viewing.
--
-- WHY
--   405 replaced the baseline's "Admins read all identity documents" with a
--   region+permission scoped read keyed on MEMBER_VIEW_DOCUMENTS. That is a real
--   gate, not a hole, but it is the wrong key for a captain: MEMBER_VIEW_DOCUMENTS
--   is the document-viewing permission, and a national ID is the most sensitive
--   document this platform holds. 790 already requires DRIVER_VERIFY for every
--   decision about a captain's identity, so anyone able to approve or reject that
--   photo already holds the narrower key.
--
-- WHAT CHANGES
--   An object in identity-documents whose first path segment belongs to a user
--   with a drivers row is readable only with DRIVER_VERIFY over that captain.
--   Everything else in the bucket - applicants who are not drivers yet,
--   customers, providers - keeps MEMBER_VIEW_DOCUMENTS exactly as 405 left it,
--   so the work-request and verification screens keep loading.
--   The owner's own-read policy is untouched: a captain still opens his own photo.
--
-- ROLLBACK: supabase/rollback/859_identity_documents_driver_scope_rollback.sql

DO $a0$
BEGIN
  IF to_regprocedure('public._storage_doc_admin_scope(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '859 A0: _storage_doc_admin_scope is missing (405)';
  END IF;
  IF to_regprocedure('public._storage_uuid_segment(text,integer)') IS NULL THEN
    RAISE EXCEPTION '859 A0: _storage_uuid_segment is missing (405)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname='storage' AND tablename='objects'
                    AND policyname='identity_documents_admin_scoped_read') THEN
    RAISE EXCEPTION '859 A0: identity_documents_admin_scoped_read is missing (405)';
  END IF;
END $a0$;

-- Which key applies depends on whether the object's owner is a captain. That
-- lookup has to be SECURITY DEFINER: a bare EXISTS on public.drivers inside a
-- policy runs as the caller, drivers has its own RLS, and an admin who cannot
-- see the row would fall through to the document-viewing branch - reopening the
-- hole this migration closes.
CREATE OR REPLACE FUNCTION public._identity_doc_owner_is_driver_859(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_user_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.user_id = p_user_id);
$function$;
REVOKE ALL ON FUNCTION public._identity_doc_owner_is_driver_859(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._identity_doc_owner_is_driver_859(uuid) TO authenticated, service_role;

DROP POLICY IF EXISTS identity_documents_admin_scoped_read ON storage.objects;
CREATE POLICY identity_documents_admin_scoped_read ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'identity-documents'::text
    AND (
      CASE
        -- The object belongs to a captain: verification rights, not document viewing.
        WHEN public._identity_doc_owner_is_driver_859(public._storage_uuid_segment(name, 1))
          THEN public._storage_doc_admin_scope(
                 public._storage_uuid_segment(name, 1), 'DRIVER_VERIFY')
        -- Anyone else: unchanged from 405.
        ELSE public._storage_doc_admin_scope(
               public._storage_uuid_segment(name, 1), 'MEMBER_VIEW_DOCUMENTS')
      END
    )
  );

DO $a1$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname='storage' AND tablename='objects'
                    AND policyname='identity_documents_admin_scoped_read') THEN
    RAISE EXCEPTION '859 postcheck: the identity-documents read policy is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname='storage' AND tablename='objects'
                    AND policyname='identity_documents_admin_scoped_read'
                    AND qual LIKE '%DRIVER_VERIFY%'
                    AND qual LIKE '%MEMBER_VIEW_DOCUMENTS%') THEN
    RAISE EXCEPTION '859 postcheck: the read policy lost one of its two keys';
  END IF;
  -- The owner policies are the owner's, and 859 must not have touched them.
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname='storage' AND tablename='objects'
                    AND policyname='Users read own identity documents') THEN
    RAISE EXCEPTION '859 postcheck: the owner read policy is gone';
  END IF;
END $a1$;
