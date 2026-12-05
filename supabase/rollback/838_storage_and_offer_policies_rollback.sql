-- Rollback for migration 838: recreate the six policies exactly as they were.
-- Re-runnable.
--
-- Wrapped in one transaction on purpose: a rollback that fails halfway
-- would otherwise leave some policies restored and others not. Run it as a
-- file (psql -f), not statement by statement; the COMMIT is at the end of
-- this file, so a rehearsal that wants to undo it must strip both lines and
-- run the body inside its own wrapper.

BEGIN;

DROP POLICY IF EXISTS "chat_attachments_insert_participant" ON storage.objects;
CREATE POLICY "chat_attachments_insert_participant" ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((bucket_id = 'chat_attachments'::text) AND ((_storage_uuid_segment(name, 1) IN ( SELECT cr.id
   FROM chat_rooms cr
  WHERE (auth.uid() = ANY (cr.participant_ids)))) OR (_admin_write_scope(_ops_scope_region(( SELECT r.region_id
   FROM chat_rooms r
  WHERE (r.id = _storage_uuid_segment(objects.name, 1))))) AND has_permission('MEMBER_MODERATE'::text, _ops_scope_region(( SELECT r2.region_id
   FROM chat_rooms r2
  WHERE (r2.id = _storage_uuid_segment(objects.name, 1))))))));

DROP POLICY IF EXISTS "complaints_insert_owner" ON storage.objects;
CREATE POLICY "complaints_insert_owner" ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((bucket_id = 'complaints'::text) AND ((_storage_uuid_segment(name, 1) IN ( SELECT c.id
   FROM complaints c
  WHERE ((c.complainant_id = auth.uid()) OR (c.reporter_id = auth.uid())))) OR _storage_doc_admin_scope(( SELECT c2.complainant_id
   FROM complaints c2
  WHERE (c2.id = _storage_uuid_segment(objects.name, 1))), 'MEMBER_MODERATE'::text)));

DROP POLICY IF EXISTS "profiles_insert_owner" ON storage.objects;
CREATE POLICY "profiles_insert_owner" ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((bucket_id = 'profiles'::text) AND (((split_part(name, '/'::text, 2))::uuid = auth.uid()) OR _storage_doc_admin_scope(_storage_uuid_segment(name, 2), 'MEMBER_MODERATE'::text)));

DROP POLICY IF EXISTS "profiles_update_owner" ON storage.objects;
CREATE POLICY "profiles_update_owner" ON storage.objects AS PERMISSIVE FOR UPDATE TO authenticated USING ((bucket_id = 'profiles'::text) AND (((split_part(name, '/'::text, 2))::uuid = auth.uid()) OR _storage_doc_admin_scope(_storage_uuid_segment(name, 2), 'MEMBER_MODERATE'::text))) WITH CHECK ((bucket_id = 'profiles'::text) AND (((split_part(name, '/'::text, 2))::uuid = auth.uid()) OR _storage_doc_admin_scope(_storage_uuid_segment(name, 2), 'MEMBER_MODERATE'::text)));

DROP POLICY IF EXISTS "profiles_delete_owner" ON storage.objects;
CREATE POLICY "profiles_delete_owner" ON storage.objects AS PERMISSIVE FOR DELETE TO authenticated USING ((bucket_id = 'profiles'::text) AND (((split_part(name, '/'::text, 2))::uuid = auth.uid()) OR _storage_doc_admin_scope(_storage_uuid_segment(name, 2), 'MEMBER_MODERATE'::text)));

DROP POLICY IF EXISTS "offers admin manage" ON public.offers;
CREATE POLICY "offers admin manage" ON public.offers AS PERMISSIVE FOR ALL TO authenticated USING (admin_has_row_permission('OFFER_CREATE'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id))) WITH CHECK (admin_has_row_permission('OFFER_CREATE'::text, _merchant_region_id(merchant_id)) AND _admin_write_scope(_merchant_region_id(merchant_id)));

COMMIT;
