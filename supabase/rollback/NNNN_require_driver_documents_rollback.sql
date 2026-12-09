-- NNNN rollback: require_driver_documents.
--
-- Restores the pre-NNNN bodies verbatim (baseline predicate, 791 review,
-- 443 guard, pre-NNNN views) and drops the column, the setter and the
-- helper. The setter's audit rows stay (audit is append-only history).
-- Re-applying NNNN after this rollback works: the A0 pins match the
-- restored bodies again.

-- 1. Predicate back to the baseline two-licence check.
CREATE OR REPLACE FUNCTION public.driver_application_documents_ready(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT NOT EXISTS (
  SELECT 1 FROM (VALUES('driving_license'),('vehicle_registration')) required(doc_type)
  WHERE NOT EXISTS(SELECT 1 FROM public.driver_documents doc
    JOIN storage.objects obj ON obj.bucket_id='driver-documents' AND obj.name=doc.file_url
    WHERE doc.driver_id=p_driver_id AND doc.doc_type=required.doc_type
    AND doc.status IN ('pending','verified')
    AND (doc.expires_at IS NULL OR doc.expires_at >= current_date)));
$function$
;

-- 2. Review back to the 791 body (EXPIRY_REQUIRED + count unconditional).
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
 -- 790: approving needs the right to open the documents (DRIVER_VERIFY in scope).
 IF NOT public._storage_doc_admin_scope(d.user_id,'DRIVER_VERIFY') THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 IF p_approve IS NULL THEN RETURN jsonb_build_object('success',false,'reason','INVALID_DECISION'); END IF;
 IF p_approve THEN
  IF NOT public.driver_application_documents_ready(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
  END IF;
  -- 790: the national ID document and a recorded, unique ID number.
  IF NOT public._driver_identity_on_file(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','IDENTITY_DOCUMENT_MISSING');
  END IF;
  -- 790: the identity on file must be the one an admin reviewed, not a pending
  -- replacement that would inherit the number recorded for the previous photo.
  IF NOT public._driver_identity_verified_790(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','IDENTITY_NOT_REVIEWED');
  END IF;
  IF d.national_id_number IS NULL OR d.national_id_number !~ '^[0-9]{14}$' THEN
   RETURN jsonb_build_object('success',false,'reason','NATIONAL_ID_NUMBER_REQUIRED');
  END IF;
  IF public._driver_phone_key(d.phone) IS NULL THEN
   RETURN jsonb_build_object('success',false,'reason','PHONE_REQUIRED');
  END IF;
  IF EXISTS(SELECT 1 FROM public.drivers o WHERE o.id<>p_driver_id
       AND (o.national_id_number=d.national_id_number
            OR (public._driver_phone_key(d.phone) IS NOT NULL
                AND public._driver_phone_key(o.phone)=public._driver_phone_key(d.phone)))) THEN
   RETURN jsonb_build_object('success',false,'reason','DUPLICATE_IDENTITY');
  END IF;
  -- 791: the admin, not the captain, confirms the licence and registration expiry.
  IF EXISTS(SELECT 1 FROM (VALUES('driving_license'),('vehicle_registration')) r(t)
      WHERE NOT EXISTS(SELECT 1 FROM public.driver_documents x WHERE x.driver_id=p_driver_id AND x.doc_type=r.t
        AND x.status IN ('pending','verified') AND x.expires_confirmed_at IS NOT NULL AND x.expires_at >= current_date)) THEN
   RETURN jsonb_build_object('success',false,'reason','EXPIRY_REQUIRED');
  END IF;
  IF NOT EXISTS(SELECT 1 FROM public.vehicles WHERE driver_id=p_driver_id AND is_active) THEN
   RETURN jsonb_build_object('success',false,'reason','ACTIVE_VEHICLE_REQUIRED');
  END IF;
 ELSE
  IF btrim(COALESCE(p_reason,''))='' THEN RETURN jsonb_build_object('success',false,'reason','REASON_REQUIRED'); END IF;
 END IF;
 IF p_approve THEN
  -- 790: approval never leaves a verified captain without a verified licence,
  -- registration and ID. The ID given in a work request becomes a document row first.
  PERFORM public._driver_adopt_work_request_id(p_driver_id);
  IF (SELECT count(DISTINCT x.doc_type) FROM public.driver_documents x WHERE x.driver_id=p_driver_id
        AND x.status IN ('pending','verified') AND x.doc_type IN ('driving_license','vehicle_registration','identity')) < 3 THEN
   RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
  END IF;
  UPDATE public.driver_documents SET status='verified',
    reviewed_at=now(), rejection_reason=NULL
    WHERE driver_id=p_driver_id AND status='pending'
      AND (expires_at IS NULL OR expires_at >= current_date);
 ELSE
  UPDATE public.driver_documents SET status='rejected',
    reviewed_at=now(), rejection_reason=p_reason
    WHERE driver_id=p_driver_id AND status='pending'
      AND doc_type IN ('driving_license','vehicle_registration');
 END IF;
 UPDATE public.drivers SET is_verified=p_approve,
   verification_status=CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END,
   identity_grace_until=CASE WHEN p_approve THEN NULL ELSE identity_grace_until END,
   accepts_deliveries=CASE WHEN p_approve AND identity_suspended_at IS NOT NULL AND coalesce(identity_suspension_offers_on,false)
     AND cardinality(coalesce(service_types,ARRAY[]::text[]))>0 THEN true ELSE accepts_deliveries END,
   identity_suspended_at=CASE WHEN p_approve THEN NULL ELSE identity_suspended_at END,
   identity_suspension_offers_on=CASE WHEN p_approve THEN NULL ELSE identity_suspension_offers_on END,
   rereview_required_at=CASE WHEN p_approve THEN NULL ELSE rereview_required_at END,
   rereview_reason=CASE WHEN p_approve THEN NULL ELSE rereview_reason END,
   updated_at=now()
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
 -- 790: the background check is reported, never a gate.
 RETURN jsonb_build_object('success',true,'background_check_status',d.background_check_status);
END; $function$;

-- 3. Guard back to the 443 body (no driver block).
CREATE OR REPLACE FUNCTION public.guard_platform_settings_owner_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    IF TG_OP = 'UPDATE' AND NEW.require_provider_documents IS DISTINCT FROM OLD.require_provider_documents THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change provider document requirements';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.require_provider_documents IS TRUE THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change provider document requirements';
      END IF;
    END IF;
    -- 393: cancellation/refusal suspension durations are owner-only.
    IF NEW.cancel_suspension_days IS DISTINCT FROM OLD.cancel_suspension_days THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the cancellation suspension duration';
      END IF;
    END IF;
    IF NEW.refusal_suspension_days IS DISTINCT FROM OLD.refusal_suspension_days THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the refusal suspension duration';
      END IF;
    END IF;
    -- 443: the WhatsApp OTP destination is owner-only.
    IF NEW.whatsapp_otp_number IS DISTINCT FROM OLD.whatsapp_otp_number THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change the WhatsApp OTP destination';
      END IF;
    END IF;
    -- 442/S4 (preserved by the 443 rebase): feature flags are owner-only.
    IF TG_OP = 'UPDATE' AND NEW.feature_flags IS DISTINCT FROM OLD.feature_flags THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change feature flags';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.feature_flags IS DISTINCT FROM '{}'::jsonb THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can set feature flags';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

-- 4. Views back to their pre-NNNN column sets.
-- CREATE OR REPLACE VIEW cannot drop a column, so the views are dropped
-- and recreated (no CASCADE: if something depends on them, the rollback
-- must fail loudly, not silently drop a dependent).
DROP VIEW IF EXISTS public.app_public_config;
CREATE VIEW public.app_public_config AS  SELECT id,
    app_name,
    support_email,
    support_phone,
    maintenance_mode,
    min_app_version_android,
    min_app_version_ios,
    require_provider_documents
   FROM platform_settings;

DROP VIEW IF EXISTS public.platform_public_config;
CREATE VIEW public.platform_public_config
WITH (security_barrier = true) AS
SELECT id, require_provider_documents, discovery_radius_km
  FROM public.platform_settings
 WHERE id = 'default';
COMMENT ON VIEW public.platform_public_config IS
  '564: the only platform_settings values non-admin clients read '
  '(signup document rule, discovery radius). Owner-run, row id=default.';
REVOKE ALL ON public.platform_public_config FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.platform_public_config TO anon, authenticated;

-- 5. Drop the setter and the helper.
DROP FUNCTION IF EXISTS public.set_require_driver_documents(boolean);
DROP FUNCTION IF EXISTS public._driver_documents_required();

-- 6. Drop the column.
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS require_driver_documents;

-- Post-check: the three bodies are back to their pinned pre-images.
DO $nnnn_rb$
BEGIN
  IF md5(pg_get_functiondef('public.driver_application_documents_ready(uuid)'::regprocedure)) <> '155fd622029cb995a751ec61bac3fbf1' THEN
    RAISE EXCEPTION 'NNNN rollback post-check failed: predicate is not the baseline body';
  END IF;
  IF md5(pg_get_functiondef('public.review_driver_application(uuid,boolean,text)'::regprocedure)) <> 'd0befe9106458971df69bf71546fb01e' THEN
    RAISE EXCEPTION 'NNNN rollback post-check failed: review is not the 791 body';
  END IF;
  IF md5(pg_get_functiondef('public.guard_platform_settings_owner_fields()'::regprocedure)) <> 'c0bafa1dcb587acca3e922bead0c10d2' THEN
    RAISE EXCEPTION 'NNNN rollback post-check failed: guard is not the 443 body';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_settings'
                AND column_name = 'require_driver_documents') THEN
    RAISE EXCEPTION 'NNNN rollback post-check failed: column still exists';
  END IF;
END $nnnn_rb$;
