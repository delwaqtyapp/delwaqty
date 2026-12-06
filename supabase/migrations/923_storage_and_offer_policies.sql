-- Migration 923: the storage and policy writes that admitted a default-right
-- admin (2026-12-05 audit, RLS half of the default-matrix sweep).
--
-- Five storage.objects policies admitted any admin holding MEMBER_MODERATE,
-- which every active region admin holds by default, so he could insert,
-- replace or delete files in another member's profile, complaint or chat
-- attachment folder. They now admit the folder owner only. Admin access to
-- those objects goes through the definer RPCs that audit, not the policy.
--
-- The offers ALL policy admitted any admin holding OFFER_CREATE, also a
-- default right, so he could insert, update or delete offers straight through
-- PostgREST, and offers carry prices. It now admits the owner, or an admin
-- with an explicit OFFER_CREATE grant covering the merchant's region.
--
-- Requires 922: public._has_explicit_grant is defined there.
--
-- LIVE PRE-IMAGE, md5(qual|with_check):
--   chat_attachments_insert_participant      3d900fb95b40019a66adffa15a1c28aa
--   complaints_insert_owner                  546499d74b31638a6650b08cb11040a5
--   profiles_insert_owner                    3b520cbaaf3086d2e253948faef82bfe
--   profiles_update_owner                    1e34ef1ee6370e214e9765ac0b2c160b
--   profiles_delete_owner                    c1cde24a977cb2d5e87f1d92d1f5d5c9
--   offers admin manage                      352cb16d0a34356c814e17ce1812b4c6

DO $gate$
DECLARE
  v_md5 text;
  v_bad text := '';
BEGIN
  IF (SELECT qual FROM pg_policies WHERE schemaname='public' AND tablename='offers' AND policyname='offers admin manage') LIKE '%_has_explicit_grant%' THEN
    RETURN;
  END IF;
  IF to_regprocedure('public._has_explicit_grant(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '923 abort: apply 922 first (_has_explicit_grant is missing)';
  END IF;
  SELECT md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) INTO v_md5 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='chat_attachments_insert_participant';
  IF v_md5 IS DISTINCT FROM '3d900fb95b40019a66adffa15a1c28aa' THEN v_bad := v_bad || 'chat_attachments_insert_participant; '; END IF;
  SELECT md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) INTO v_md5 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='complaints_insert_owner';
  IF v_md5 IS DISTINCT FROM '546499d74b31638a6650b08cb11040a5' THEN v_bad := v_bad || 'complaints_insert_owner; '; END IF;
  SELECT md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) INTO v_md5 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='profiles_insert_owner';
  IF v_md5 IS DISTINCT FROM '3b520cbaaf3086d2e253948faef82bfe' THEN v_bad := v_bad || 'profiles_insert_owner; '; END IF;
  SELECT md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) INTO v_md5 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='profiles_update_owner';
  IF v_md5 IS DISTINCT FROM '1e34ef1ee6370e214e9765ac0b2c160b' THEN v_bad := v_bad || 'profiles_update_owner; '; END IF;
  SELECT md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) INTO v_md5 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='profiles_delete_owner';
  IF v_md5 IS DISTINCT FROM 'c1cde24a977cb2d5e87f1d92d1f5d5c9' THEN v_bad := v_bad || 'profiles_delete_owner; '; END IF;
  SELECT md5(coalesce(qual,'') || '|' || coalesce(with_check,'')) INTO v_md5 FROM pg_policies WHERE schemaname='public' AND tablename='offers' AND policyname='offers admin manage';
  IF v_md5 IS DISTINCT FROM '352cb16d0a34356c814e17ce1812b4c6' THEN v_bad := v_bad || 'offers admin manage; '; END IF;
  IF v_bad <> '' THEN
    RAISE EXCEPTION '923 abort: policy pre-image drift, re-pin first: %', v_bad;
  END IF;
END
$gate$;

-- ── 1. chat attachments: the folder participant, not a default-right admin
DROP POLICY IF EXISTS "chat_attachments_insert_participant" ON storage.objects;
CREATE POLICY "chat_attachments_insert_participant" ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((bucket_id = 'chat_attachments'::text) AND (_storage_uuid_segment(name, 1) IN ( SELECT cr.id
   FROM chat_rooms cr
  WHERE (auth.uid() = ANY (cr.participant_ids)))));

-- ── 2. complaints: the complainant or reporter, not a default-right admin
DROP POLICY IF EXISTS "complaints_insert_owner" ON storage.objects;
CREATE POLICY "complaints_insert_owner" ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((bucket_id = 'complaints'::text) AND (_storage_uuid_segment(name, 1) IN ( SELECT c.id
   FROM complaints c
  WHERE ((c.complainant_id = auth.uid()) OR (c.reporter_id = auth.uid())))));

-- ── 3a. profiles insert: the folder owner only
DROP POLICY IF EXISTS "profiles_insert_owner" ON storage.objects;
CREATE POLICY "profiles_insert_owner" ON storage.objects AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK ((bucket_id = 'profiles'::text) AND ((split_part(name, '/'::text, 2))::uuid = auth.uid()));

-- ── 3b. profiles update: the folder owner only
DROP POLICY IF EXISTS "profiles_update_owner" ON storage.objects;
CREATE POLICY "profiles_update_owner" ON storage.objects AS PERMISSIVE FOR UPDATE TO authenticated USING ((bucket_id = 'profiles'::text) AND ((split_part(name, '/'::text, 2))::uuid = auth.uid())) WITH CHECK ((bucket_id = 'profiles'::text) AND ((split_part(name, '/'::text, 2))::uuid = auth.uid()));

-- ── 3c. profiles delete: the folder owner only
DROP POLICY IF EXISTS "profiles_delete_owner" ON storage.objects;
CREATE POLICY "profiles_delete_owner" ON storage.objects AS PERMISSIVE FOR DELETE TO authenticated USING ((bucket_id = 'profiles'::text) AND ((split_part(name, '/'::text, 2))::uuid = auth.uid()));

-- ── 4. offers: the owner, or an explicit OFFER_CREATE grant
DROP POLICY IF EXISTS "offers admin manage" ON public.offers;
CREATE POLICY "offers admin manage" ON public.offers AS PERMISSIVE FOR ALL TO authenticated USING ((public._is_owner_uid(auth.uid()) OR (public._has_explicit_grant(auth.uid(), 'OFFER_CREATE'::text, public._merchant_region_id(merchant_id)) AND public._admin_write_scope(public._merchant_region_id(merchant_id))))) WITH CHECK ((public._is_owner_uid(auth.uid()) OR (public._has_explicit_grant(auth.uid(), 'OFFER_CREATE'::text, public._merchant_region_id(merchant_id)) AND public._admin_write_scope(public._merchant_region_id(merchant_id)))));

