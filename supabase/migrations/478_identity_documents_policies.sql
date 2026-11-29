-- 478: identity-documents storage policies (#408 cleanup, #409 policy name, #415 overwrite).
-- Today the only own-folder write policy is named "Users delete own identity documents" but is an
-- UPDATE policy: members cannot delete their uploads (so a failed work request leaves an orphan
-- file, #408) and they CAN overwrite any file in their folder, including a document an approved
-- request or the badge check points to (#415).
-- New rules for authenticated members, own folder of the identity-documents bucket only:
--   * DELETE: allowed unless a pending or approved work request points to the file
--   * UPDATE (upsert re-upload): allowed only outside <uid>/work_request/ and unless a
--     pending or approved work request points to the file. Provider verification re-uploads
--     (<uid>/verification/...) keep working.
-- Work request uploads use unique names and never upsert, so nothing else changes.
-- Admin read policy and member read/insert policies are untouched.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
                  AND policyname='Users delete own identity documents' AND cmd='UPDATE'
                  AND md5(coalesce(qual,'')||'|'||coalesce(with_check,'')) = '0fa5bec54cf44db3f5aad839dac4c74d') THEN
    RAISE EXCEPTION '478 precondition failed: identity-documents UPDATE policy changed since review';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
              AND policyname IN ('identity_documents_own_update','identity_documents_own_delete')) THEN
    RAISE EXCEPTION '478 precondition failed: policies already exist';
  END IF;
  IF to_regclass('public.work_requests') IS NULL THEN
    RAISE EXCEPTION '478 precondition failed: work_requests missing';
  END IF;
END
$a0$;

-- True when a pending or approved request of the caller points to this storage path.
CREATE OR REPLACE FUNCTION public._identity_doc_locked(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT EXISTS (
    SELECT 1 FROM public.work_requests w
     WHERE w.user_id = auth.uid()
       AND w.status IN ('pending', 'approved')
       AND p_name IN (w.id_card_path, w.driving_license_path, w.trade_license_path, w.commercial_register_path));
$f$;
REVOKE ALL ON FUNCTION public._identity_doc_locked(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._identity_doc_locked(text) TO authenticated, service_role;

DROP POLICY "Users delete own identity documents" ON storage.objects;

CREATE POLICY identity_documents_own_delete ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'identity-documents'
         AND (storage.foldername(name))[1] = (auth.uid())::text
         AND NOT public._identity_doc_locked(name));

CREATE POLICY identity_documents_own_update ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'identity-documents'
         AND (storage.foldername(name))[1] = (auth.uid())::text
         AND name NOT LIKE (auth.uid())::text || '/work_request/%'
         AND NOT public._identity_doc_locked(name))
  WITH CHECK (bucket_id = 'identity-documents'
         AND (storage.foldername(name))[1] = (auth.uid())::text
         AND name NOT LIKE (auth.uid())::text || '/work_request/%'
         AND NOT public._identity_doc_locked(name));
