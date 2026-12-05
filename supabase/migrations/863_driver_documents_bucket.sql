-- 863: the driver-documents bucket, in the repo at last.
--
-- Buckets on prod were made in the dashboard, which is why a fresh install had
-- none; from here a bucket exists because a migration creates it, or it does not
-- exist. 866 is the same sentence about the identity-documents bucket.
--
-- Every driver document flow in the app uploads to the storage bucket
-- `driver-documents` (lib/features/driver/presentation/pages/document_management_page.dart,
-- driver_onboarding_page.dart, lib/features/admin/presentation/pages/admin_drivers_page.dart),
-- and baseline carries the four storage.objects policies for it
-- (driver_documents_{insert,update,select,delete}_owner, 000_baseline:20047-20058).
--
-- What baseline does NOT carry is the bucket row itself. No migration ever
-- inserted it: the only INSERTs into storage.buckets before this file are 412
-- (provider-documents), 531 (delivery-proofs), 669 (cashier-receipts) and 670
-- (cashier-payment-proofs). So the bucket exists on prod only because someone
-- created it in the dashboard, and a fresh environment cannot reproduce prod:
-- the pgTAP suites that touch driver documents die inserting into
-- storage.objects with objects_bucketId_fkey until this row exists.
--
-- That is the finding this file records rather than hides. A bucket made by
-- hand is a bucket whose settings nobody reviewed, and nobody can say from the
-- repo whether prod's copy is public, what it accepts, or how large a file it
-- allows. The settings below are the intended state, not a copy of prod:
--
--   public = false            driver documents are identity papers; reads go
--                             through short-lived signed URLs.
--   file_size_limit 10 MB     the driver upload path never needs more, and a
--                             larger file is refused at the API rather than at
--                             review.
--   allowed_mime_types        images and PDF. The app uploads JPEG/PNG/WebP from
--                             the camera or the picker, and
--                             document_management_page.dart still offers a PDF
--                             (it allows 'pdf', sends contentType
--                             application/pdf and uploads to this bucket). The
--                             live bucket on prod allows pdf, so dropping it
--                             here would refuse an upload the app still makes.
--                             A zip is still refused: nothing in the review
--                             screens can open one.
--
-- If prod's hand-made bucket differs, the difference is recorded in the PR
-- that added this migration rather than matched silently here: prod may be the
-- wrong one. The apply logs the previous values before it changes them.
--
-- The four policies are re-stated idempotently so the bucket's access rules
-- live in the same file as the bucket.
--
-- They are 405_storage_region_scope_hardening's versions, not baseline's. The
-- live predicate for these four is 405:84-175, which replaced the bare
-- is_admin() bypass with public._storage_doc_admin_scope(d.user_id,
-- 'DRIVER_VERIFY') - a region AND permission gate resolved through the driver
-- row's member. Restating baseline 20047-20058 instead would quietly hand every
-- active admin - no DRIVER_VERIFY, no region - select, insert, update and delete
-- on any driver's identity papers, and it would do it silently: the policies
-- would keep their names and only the predicate would widen. Read the
-- highest-numbered migration that touches an object, not the first one that
-- looks canonical; the baseline is not master.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint); the applier wraps this file.

-- ─── 1. the bucket row ────────────────────────────────────────────────────
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('driver-documents', 'driver-documents', false, 10485760,
        ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[])
ON CONFLICT (id) DO NOTHING;

-- Record what prod (or any environment that already had a hand-made copy) had
-- before the settings below are applied, so the difference is in the log
-- rather than in someone's memory.
DO $notice$
DECLARE
  v_public   boolean;
  v_limit    bigint;
  v_mimes    text[];
BEGIN
  SELECT b.public, b.file_size_limit, b.allowed_mime_types
    INTO v_public, v_limit, v_mimes
    FROM storage.buckets b WHERE b.id = 'driver-documents';
  IF v_public IS DISTINCT FROM false
     OR v_limit IS DISTINCT FROM 10485760
     OR v_mimes IS DISTINCT FROM ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[] THEN
    RAISE NOTICE '863: driver-documents pre-existing settings public=% limit=% mimes=% - setting the intended state (private, 10MB, jpeg/png/webp/pdf)',
      v_public, v_limit, v_mimes;
  END IF;
END
$notice$;

-- The intended state, applied to a fresh row and to a hand-made one alike.
-- public = false is not negotiable: it is the one setting that decides whether
-- a driver's identity papers are readable by anyone with the URL.
UPDATE storage.buckets
   SET public = false,
       file_size_limit = 10485760,
       allowed_mime_types = ARRAY['image/jpeg','image/png','image/webp','application/pdf']::text[]
 WHERE id = 'driver-documents';

-- ─── 2. the policies, restated (identical to baseline 20047-20058) ────────
DROP POLICY IF EXISTS driver_documents_select_owner ON storage.objects;
CREATE POLICY driver_documents_select_owner ON storage.objects
  AS PERMISSIVE FOR SELECT TO authenticated
  USING (
    bucket_id = 'driver-documents'::text
    AND (
      public._storage_doc_admin_scope(
        (SELECT d.user_id FROM public.drivers d
          WHERE d.id = public._storage_uuid_segment(name, 2)),
        'DRIVER_VERIFY')
      OR split_part(name, '/'::text, 2) = (auth.uid())::text
      OR EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.user_id = auth.uid()
           AND (d.id)::text = split_part(name, '/'::text, 2))
    )
  );

DROP POLICY IF EXISTS driver_documents_insert_owner ON storage.objects;
CREATE POLICY driver_documents_insert_owner ON storage.objects
  AS PERMISSIVE FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'driver-documents'::text
    AND (
      public._storage_doc_admin_scope(
        (SELECT d.user_id FROM public.drivers d
          WHERE d.id = public._storage_uuid_segment(name, 2)),
        'DRIVER_VERIFY')
      OR split_part(name, '/'::text, 2) = (auth.uid())::text
      OR EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.user_id = auth.uid()
           AND (d.id)::text = split_part(name, '/'::text, 2))
    )
  );

DROP POLICY IF EXISTS driver_documents_update_owner ON storage.objects;
CREATE POLICY driver_documents_update_owner ON storage.objects
  AS PERMISSIVE FOR UPDATE TO authenticated
  USING (
    bucket_id = 'driver-documents'::text
    AND (
      public._storage_doc_admin_scope(
        (SELECT d.user_id FROM public.drivers d
          WHERE d.id = public._storage_uuid_segment(name, 2)),
        'DRIVER_VERIFY')
      OR split_part(name, '/'::text, 2) = (auth.uid())::text
      OR EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.user_id = auth.uid()
           AND (d.id)::text = split_part(name, '/'::text, 2))
    )
  )
  WITH CHECK (
    bucket_id = 'driver-documents'::text
    AND (
      public._storage_doc_admin_scope(
        (SELECT d.user_id FROM public.drivers d
          WHERE d.id = public._storage_uuid_segment(name, 2)),
        'DRIVER_VERIFY')
      OR split_part(name, '/'::text, 2) = (auth.uid())::text
      OR EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.user_id = auth.uid()
           AND (d.id)::text = split_part(name, '/'::text, 2))
    )
  );

DROP POLICY IF EXISTS driver_documents_delete_owner ON storage.objects;
CREATE POLICY driver_documents_delete_owner ON storage.objects
  AS PERMISSIVE FOR DELETE TO authenticated
  USING (
    bucket_id = 'driver-documents'::text
    AND (
      public._storage_doc_admin_scope(
        (SELECT d.user_id FROM public.drivers d
          WHERE d.id = public._storage_uuid_segment(name, 2)),
        'DRIVER_VERIFY')
      OR split_part(name, '/'::text, 2) = (auth.uid())::text
      OR EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.user_id = auth.uid()
           AND (d.id)::text = split_part(name, '/'::text, 2))
    )
  );

-- ─── 3. postcheck: fail the apply rather than leave the hole open ─────────
DO $guard$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'driver-documents') THEN
    RAISE EXCEPTION '863: driver-documents bucket missing after insert';
  END IF;
  IF (SELECT public FROM storage.buckets WHERE id = 'driver-documents') IS DISTINCT FROM false THEN
    RAISE EXCEPTION '863: driver-documents bucket is not private';
  END IF;
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'storage' AND tablename = 'objects'
         AND policyname IN ('driver_documents_insert_owner','driver_documents_select_owner',
                            'driver_documents_update_owner','driver_documents_delete_owner')) <> 4 THEN
    RAISE EXCEPTION '863: the four driver_documents policies are not all present';
  END IF;
END
$guard$;
