-- Rollback for 790: captain onboarding and trust.
-- Restores review_driver_application to its 394 body, drops the 790 functions,
-- triggers, cron job and indexes, and drops the 790 columns (the background
-- check review table and the ID grace dates are lost; background_check_status
-- itself is a pre-790 column and stays). Captains the grace job stopped while
-- their offers were on get them back; a captain who had turned offers off
-- himself stays off (identity_suspension_offers_on).
-- RULE: a pin must be computed from a clean apply of the migration, never
-- copied from the pre-migration body. c_790_md5 is the md5 of the text between
-- the dollar-quote tags of review_driver_application in 790 (what
-- pg_proc.prosrc holds after a clean apply). Recompute it if 790 is renumbered
-- or its body text changes, comments included.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $pre$
DECLARE c_790_md5 constant text := '02595c566ad2c9f7e5e9206def05566f';
BEGIN
 IF md5((SELECT prosrc FROM pg_proc WHERE oid='public.review_driver_application(uuid,boolean,text)'::regprocedure)) <> c_790_md5 THEN
  RAISE EXCEPTION '790 rollback: review_driver_application is not the 790 body; refusing to overwrite a later change';
 END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.review_driver_application(p_driver_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.drivers%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 IF NOT FOUND THEN RETURN jsonb_build_object('success',false,'reason','DRIVER_NOT_FOUND'); END IF;
 IF NOT public._admin_write_scope(public._ops_scope_region(public._member_region_id(d.user_id))) THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 IF p_approve IS NULL THEN RETURN jsonb_build_object('success',false,'reason','INVALID_DECISION'); END IF;
 IF p_approve THEN
  IF NOT public.driver_application_documents_ready(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.vehicles WHERE driver_id=p_driver_id AND is_active) THEN
   RETURN jsonb_build_object('success',false,'reason','ACTIVE_VEHICLE_REQUIRED');
  END IF;
 ELSE
  IF btrim(COALESCE(p_reason,''))='' THEN RETURN jsonb_build_object('success',false,'reason','REASON_REQUIRED'); END IF;
 END IF;
 IF p_approve THEN
  UPDATE public.driver_documents SET status='verified',
    reviewed_at=now(), rejection_reason=NULL
    WHERE driver_id=p_driver_id AND status='pending';
 ELSE
  UPDATE public.driver_documents SET status='rejected',
    reviewed_at=now(), rejection_reason=p_reason
    WHERE driver_id=p_driver_id AND status='pending'
      AND doc_type IN ('driving_license','vehicle_registration');
 END IF;
 UPDATE public.drivers SET is_verified=p_approve,
   verification_status=CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END,updated_at=now()
   WHERE id=p_driver_id;
 -- A driver-only member's approval follows the reviewed driver application.
 -- Do not approve unrelated roles or clear any account suspension.
 UPDATE public.users
    SET verification_status=CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
        updated_at=now()
  WHERE id=d.user_id
    AND role IN ('driver','delivery') AND user_type IN ('driver','delivery');
 IF p_approve THEN UPDATE public.vehicles SET is_verified=true WHERE driver_id=p_driver_id AND is_active; END IF;
 INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
 VALUES(d.user_id,CASE WHEN p_approve THEN 'تمت مراجعة حساب السائق' ELSE 'مستندات السائق محتاجة مراجعة' END,
 CASE WHEN p_approve THEN 'تم قبول المستندات وتفعيل حساب السائق' ELSE p_reason END,
 'verification',jsonb_build_object('driver_id',p_driver_id,'approved',p_approve),'/driver/documents',true);
 RETURN jsonb_build_object('success',true);
END; $function$
;

DO $post$
DECLARE c_394_md5 constant text := '3c0ee30459aebc0b1ec63063c3c16c85';
BEGIN
 IF md5((SELECT prosrc FROM pg_proc WHERE oid='public.review_driver_application(uuid,boolean,text)'::regprocedure)) <> c_394_md5 THEN
  RAISE EXCEPTION '790 rollback: review_driver_application does not match the 394 body after restore';
 END IF;
END
$post$;

SELECT cron.unschedule('driver-identity-grace-790');
DROP POLICY IF EXISTS driver_id_photo_review_790 ON storage.objects;
DROP FUNCTION IF EXISTS public._driver_id_photo_review_790(text);
DROP POLICY IF EXISTS driver_doc_objects_no_update_790 ON storage.objects;
DROP POLICY IF EXISTS driver_doc_objects_no_delete_790 ON storage.objects;
DROP FUNCTION IF EXISTS public._driver_doc_object_locked_790(text,text);
DROP INDEX IF EXISTS public.driver_documents_verified_obj_790_idx;
DROP TRIGGER IF EXISTS driver_documents_bucket_790 ON public.driver_documents;
DROP FUNCTION IF EXISTS public.driver_documents_bucket_790();
DROP FUNCTION IF EXISTS public._driver_wr_id_rejected_790(uuid,text);
DROP TRIGGER IF EXISTS driver_documents_rereview_790 ON public.driver_documents;
DROP TRIGGER IF EXISTS vehicles_rereview_790 ON public.vehicles;
DROP FUNCTION IF EXISTS public.driver_documents_rereview_790();
DROP FUNCTION IF EXISTS public.vehicles_rereview_790();
DROP TRIGGER IF EXISTS drivers_duplicate_guard_790 ON public.drivers;
DROP TRIGGER IF EXISTS drivers_identity_guard_790 ON public.drivers;
DROP FUNCTION IF EXISTS public.drivers_duplicate_guard_790();
DROP FUNCTION IF EXISTS public.drivers_identity_guard_790();
-- Now that the guard is gone, offers the grace job stopped go back on, but only
-- for captains whose offers were on before it stopped them.
UPDATE public.drivers SET accepts_deliveries=true
 WHERE identity_suspended_at IS NOT NULL AND coalesce(identity_suspension_offers_on,false)
   AND cardinality(coalesce(service_types,ARRAY[]::text[]))>0;
DROP FUNCTION IF EXISTS public.enforce_driver_identity_grace();
DROP FUNCTION IF EXISTS public.admin_driver_duplicates_report();
DROP FUNCTION IF EXISTS public.admin_driver_application_view(uuid);
DROP FUNCTION IF EXISTS public.admin_review_driver_identity(uuid,boolean,text,text);
DROP FUNCTION IF EXISTS public.admin_record_driver_background_check(uuid,text,text);
DROP FUNCTION IF EXISTS public.driver_approval_documents_ready(uuid);
DROP FUNCTION IF EXISTS public.admin_driver_document_gaps_790();
DROP FUNCTION IF EXISTS public.driver_missing_documents_790(uuid);
DROP FUNCTION IF EXISTS public._driver_missing_docs_ar_790(text[]);
DROP FUNCTION IF EXISTS public._driver_admin_gate_790(uuid);
DROP FUNCTION IF EXISTS public._driver_identity_verified_790(uuid);
DROP TRIGGER IF EXISTS driver_documents_rejected_ref_790 ON public.driver_documents;
DROP FUNCTION IF EXISTS public.driver_documents_rejected_ref_790();
DROP TABLE IF EXISTS public.driver_background_checks_790;
DROP TABLE IF EXISTS public.driver_identity_rejections_790;
DROP FUNCTION IF EXISTS public._driver_identity_on_file(uuid);
DROP FUNCTION IF EXISTS public._driver_adopt_work_request_id(uuid);
-- Adopted identity rows (storage_bucket='identity-documents') are references only; the original files are untouched.
DELETE FROM public.driver_documents WHERE doc_type='identity' AND storage_bucket='identity-documents';
ALTER TABLE public.driver_documents DROP COLUMN IF EXISTS storage_bucket;
DROP INDEX IF EXISTS public.drivers_phone_key_790_idx;
DROP INDEX IF EXISTS public.drivers_national_id_790_idx;
DROP FUNCTION IF EXISTS public._driver_phone_key(text);
ALTER TABLE public.drivers
  DROP COLUMN IF EXISTS identity_grace_until,
  DROP COLUMN IF EXISTS identity_suspended_at,
  DROP COLUMN IF EXISTS identity_suspension_offers_on,
  DROP COLUMN IF EXISTS rereview_required_at,
  DROP COLUMN IF EXISTS rereview_reason;
