-- 1317 rollback: restore the 791/790/baseline bodies and remove the switch.
-- The column, the reader and the setter go away; the predicate, the missing
-- list, the review body, the guard and the views go back to exactly what they
-- were. No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).
-- ORDER MATTERS: the views are restored FIRST (they reference the column),
-- the column is dropped LAST. Dropping the column first fails because the
-- two views depend on it.

DROP FUNCTION IF EXISTS public.set_require_captain_vehicle_documents(p_required boolean);
DROP FUNCTION IF EXISTS public._captain_vehicle_documents_required();

-- The guard, back to 443 verbatim.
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

-- The views, back to the baseline (app_public_config) and 564 (platform_public_config).
-- DROP + CREATE (not CREATE OR REPLACE): removing a column from a view is
-- not allowed by CREATE OR REPLACE. No DB object depends on either view
-- (verified in the harness), so DROP is safe. Grants are restored explicitly
-- because DROP discards them; the shape matches the pre-1317 ACLs
-- (postgres/service_role all, anon/authenticated SELECT).
DROP VIEW IF EXISTS public.app_public_config;
CREATE VIEW public.app_public_config AS SELECT id,
    app_name,
    support_email,
    support_phone,
    maintenance_mode,
    min_app_version_android,
    min_app_version_ios,
    require_provider_documents
   FROM platform_settings;
GRANT SELECT ON public.app_public_config TO anon, authenticated;
GRANT ALL ON public.app_public_config TO service_role;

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
GRANT ALL ON public.platform_public_config TO service_role;

-- The predicate, back to the baseline two-licence body.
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

REVOKE ALL ON FUNCTION public.driver_application_documents_ready(uuid) FROM PUBLIC, anon, authenticated;
-- 1314 revoked EXECUTE from PUBLIC, anon and authenticated on this predicate
-- (live disclosure: any logged-in account could probe any captain's
-- paperwork). That revoke stands: no grant to authenticated here. The claim
-- that "the app calls this predicate directly as authenticated" is false on
-- this tree (1314 measured zero callers in lib/), so no caller justifies a
-- re-grant. postgres and service_role keep EXECUTE: the SECURITY DEFINER
-- callers (complete_driver_onboarding, review_driver_application) run as the
-- owner and reach the predicate through them.
GRANT EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) TO postgres;
GRANT EXECUTE ON FUNCTION public.driver_application_documents_ready(uuid) TO service_role;

-- The missing list, back to 790.
-- Which of the three required documents a captain lacks: licence, registration
-- (same predicate as driver_application_documents_ready) and the ID (this file's
-- _driver_identity_on_file). driver_application_documents_ready itself stays the
-- two-document onboarding step (complete_driver_onboarding uses it and no
-- onboarding screen collects the ID); every place that judges a captain for
-- approval or re-review uses this three-document answer.
CREATE OR REPLACE FUNCTION public.driver_missing_documents_790(p_driver_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT coalesce(array_agg(m.t ORDER BY m.t), ARRAY[]::text[]) FROM (
  SELECT r.t::text AS t FROM (VALUES('driving_license'),('vehicle_registration')) r(t)
   WHERE NOT EXISTS(SELECT 1 FROM public.driver_documents doc
     JOIN storage.objects obj ON obj.bucket_id='driver-documents' AND obj.name=doc.file_url
     WHERE doc.driver_id=p_driver_id AND doc.doc_type=r.t AND doc.status IN ('pending','verified')
       AND (doc.expires_at IS NULL OR doc.expires_at >= current_date))
  UNION ALL
  SELECT 'identity'::text WHERE NOT public._driver_identity_on_file(p_driver_id)
 ) m;
$function$;

-- 790 revokes this helper from PUBLIC, anon and authenticated with no grant:
-- it is server-side only. Keep that access model.
REVOKE ALL ON FUNCTION public.driver_missing_documents_790(uuid) FROM PUBLIC, anon, authenticated;

-- The approval path, back to 791.
-- review_driver_application: body from 790, change marked 791 (EXPIRY_REQUIRED).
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

REVOKE ALL ON FUNCTION public.review_driver_application(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_driver_application(uuid, boolean, text) TO authenticated;

-- The nightly expiry sweep, back to 791. 1317 redefined it to read the switch
-- (no flag or hold on optional documents while OFF, courtesy notice instead);
-- the rollback restores the 791 body, which flags and holds on every expired
-- licence, registration or insurance row. The cron job ('driver-holds-791')
-- is not re-scheduled here: it already exists and calls the function by
-- name, so it picks up the restored body. (The switch column is dropped at
-- the end of this file, after the views; the 791 body does not read it.)
CREATE OR REPLACE FUNCTION public.enforce_driver_holds_791()
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; n integer := 0;
BEGIN
 FOR r IN SELECT id,user_id FROM public.drivers WHERE is_verified AND offers_hold_at IS NULL
     AND public._driver_phone_key(phone) IS NULL AND accepts_deliveries FOR UPDATE LOOP
  PERFORM public._driver_hold_offers_791(r.id,'phone');
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'ضيف رقم موبايلك','لازم يكون عندك رقم موبايل عشان العميل أو المحل يقدروا يكلموك في التوصيل. ضيف الرقم من بياناتك والطلبات الجديدة هترجع علطول. حسابك ورصيدك زي ما هم.',
   'verification',jsonb_build_object('driver_id',r.id,'phone_required',true),'/driver/profile',true,'driver_phone_hold_791:'||r.id
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_phone_hold_791:'||r.id);
  n := n+1;
 END LOOP;
 FOR r IN SELECT d.id,d.user_id,min(x.expires_at) AS exp FROM public.drivers d
     JOIN public.driver_documents x ON x.driver_id=d.id AND x.doc_type IN ('driving_license','vehicle_registration','insurance')
      AND x.status IN ('pending','verified') AND x.expires_at < current_date
     WHERE d.is_verified GROUP BY d.id,d.user_id LOOP
  UPDATE public.drivers SET doc_expiry_flagged_at=coalesce(doc_expiry_flagged_at,now()) WHERE id=r.id;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'مستند منتهي: جدده','أحد مستنداتك (الرخصة أو رخصة المركبة أو التأمين) انتهى. ارفع النسخة الجديدة من صفحة المستندات خلال 14 يوم، وبعدها الطلبات الجديدة بتقف لحد ما الإدارة تأكد التجديد.',
   'verification',jsonb_build_object('driver_id',r.id,'expired',true),'/driver/documents',true,'driver_doc_expired_791:'||r.id||':'||r.exp
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_doc_expired_791:'||r.id||':'||r.exp);
  n := n+1;
 END LOOP;
 FOR r IN SELECT id FROM public.drivers WHERE is_verified AND offers_hold_at IS NULL
     AND doc_expiry_flagged_at IS NOT NULL AND doc_expiry_flagged_at < now()-interval '14 days' FOR UPDATE LOOP
  PERFORM public._driver_hold_offers_791(r.id,'document_expiry');
  n := n+1;
 END LOOP;
 RETURN n;
END; $function$;
REVOKE ALL ON FUNCTION public.enforce_driver_holds_791() FROM PUBLIC, anon, authenticated;

-- Three of the seven functions 1317 creates already existed below it, and 1317
-- replaced them with CREATE OR REPLACE: those go back to their previous body.
-- The other four are 1317-only helpers, so they are dropped. Restores come
-- first: after them nothing references a helper that is about to go.

-- admin_review_driver_identity: existed before 1317 (last body: 790), replaced
-- by CREATE OR REPLACE there - restore 790's body, do not drop the function.
CREATE OR REPLACE FUNCTION public.admin_review_driver_identity(p_driver_id uuid, p_approve boolean, p_national_id_number text DEFAULT NULL, p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE g text; d public.drivers%ROWTYPE; n text := btrim(coalesce(p_national_id_number,''));
BEGIN
 g := public._driver_admin_gate_790(p_driver_id);
 IF g IS NOT NULL THEN RETURN jsonb_build_object('success',false,'reason',g); END IF;
 IF p_approve IS NULL THEN RETURN jsonb_build_object('success',false,'reason','INVALID_DECISION'); END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 PERFORM public._driver_adopt_work_request_id(p_driver_id);
 IF p_approve THEN
  IF n !~ '^[0-9]{14}$' THEN RETURN jsonb_build_object('success',false,'reason','NATIONAL_ID_NUMBER_INVALID'); END IF;
  IF NOT public._driver_identity_on_file(p_driver_id) THEN
   RETURN jsonb_build_object('success',false,'reason','IDENTITY_DOCUMENT_MISSING');
  END IF;
  IF EXISTS(SELECT 1 FROM public.drivers o WHERE o.id<>p_driver_id AND o.national_id_number=n) THEN
   RETURN jsonb_build_object('success',false,'reason','DUPLICATE_NATIONAL_ID');
  END IF;
  UPDATE public.driver_documents SET status='verified',reviewed_at=now(),rejection_reason=NULL
   WHERE driver_id=p_driver_id AND doc_type='identity' AND status='pending'
     AND (expires_at IS NULL OR expires_at >= current_date);
  -- The grace and the suspension end only when no document is missing any more.
  UPDATE public.drivers SET national_id_number=n,
    identity_grace_until=CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0 THEN NULL ELSE identity_grace_until END,
    accepts_deliveries=CASE WHEN identity_suspended_at IS NOT NULL AND coalesce(identity_suspension_offers_on,false)
      AND cardinality(public.driver_missing_documents_790(p_driver_id))=0
      AND cardinality(coalesce(service_types,ARRAY[]::text[]))>0 THEN true ELSE accepts_deliveries END,
    identity_suspended_at=CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0 THEN NULL ELSE identity_suspended_at END,
    identity_suspension_offers_on=CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0 THEN NULL ELSE identity_suspension_offers_on END,
    updated_at=now()
   WHERE id=p_driver_id;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
  VALUES(d.user_id,'تم قبول صورة البطاقة',
   CASE WHEN cardinality(public.driver_missing_documents_790(p_driver_id))=0
        THEN 'تمت مراجعة بطاقتك وقبولها. الطلبات الجديدة شغالة معاك.'
        ELSE 'تمت مراجعة بطاقتك وقبولها. لسه ناقص في حسابك: '||public._driver_missing_docs_ar_790(public.driver_missing_documents_790(p_driver_id))||'.' END,
   'verification',jsonb_build_object('driver_id',p_driver_id,'identity_approved',true),'/driver/documents',true);
 ELSE
  IF btrim(coalesce(p_reason,''))='' THEN RETURN jsonb_build_object('success',false,'reason','REASON_REQUIRED'); END IF;
  -- The decision follows the photo: a later replacement must not bring a rejected
  -- photo back into the readiness or adoption fallbacks.
  INSERT INTO public.driver_identity_rejections_790(driver_id,storage_bucket,file_url,reason)
  SELECT p_driver_id,x.storage_bucket,x.file_url,p_reason FROM public.driver_documents x
   WHERE x.driver_id=p_driver_id AND x.doc_type='identity' AND x.status IN ('pending','verified')
  ON CONFLICT (driver_id,storage_bucket,file_url) DO UPDATE SET rejected_at=now(),reason=excluded.reason;
  IF NOT EXISTS(SELECT 1 FROM public.driver_documents x WHERE x.driver_id=p_driver_id AND x.doc_type='identity' AND x.status IN ('pending','verified')) THEN
   INSERT INTO public.driver_identity_rejections_790(driver_id,storage_bucket,file_url,reason)
   SELECT p_driver_id,'identity-documents',w.id_card_path,p_reason FROM public.work_requests w
    WHERE w.user_id=d.user_id AND w.status IN ('pending','approved') AND w.id_card_path IS NOT NULL
    ORDER BY w.created_at DESC LIMIT 1
   ON CONFLICT (driver_id,storage_bucket,file_url) DO UPDATE SET rejected_at=now(),reason=excluded.reason;
  END IF;
  UPDATE public.driver_documents SET status='rejected',reviewed_at=now(),rejection_reason=p_reason
   WHERE driver_id=p_driver_id AND doc_type='identity' AND status IN ('pending','verified');
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
  VALUES(d.user_id,'صورة البطاقة محتاجة تتعدل',p_reason,
   'verification',jsonb_build_object('driver_id',p_driver_id,'identity_approved',false),'/driver/documents',true);
 END IF;
 RETURN jsonb_build_object('success',true);
END; $function$;
REVOKE ALL ON FUNCTION public.admin_review_driver_identity(uuid,boolean,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_driver_identity(uuid,boolean,text,text) TO authenticated;

-- complete_driver_onboarding: existed before 1317 (last body: 431), replaced by
-- CREATE OR REPLACE there - restore 431's body. Its grants are unchanged:
-- CREATE OR REPLACE keeps the ACL baseline installed.
CREATE OR REPLACE FUNCTION public.complete_driver_onboarding(p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.drivers%ROWTYPE;
BEGIN
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 IF auth.uid() IS NULL OR d.user_id IS DISTINCT FROM auth.uid() THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 IF NOT public.driver_application_documents_ready(p_driver_id) THEN
  RETURN jsonb_build_object('success',false,'reason','REQUIRED_DOCUMENTS_MISSING');
 END IF;
 IF NOT EXISTS(SELECT 1 FROM public.vehicles WHERE driver_id=p_driver_id AND is_active=true) THEN
  RETURN jsonb_build_object('success',false,'reason','ACTIVE_VEHICLE_REQUIRED');
 END IF;
 UPDATE public.drivers SET onboarding_completed=true,onboarding_step=5,
   service_types=CASE WHEN NOT coalesce(d.onboarding_completed,false) AND coalesce(cardinality(service_types),0)=0 THEN ARRAY['food','grocery','parcel']::text[] ELSE service_types END,
   accepts_deliveries=CASE WHEN NOT coalesce(d.onboarding_completed,false) THEN true ELSE accepts_deliveries END,
   verification_status=CASE WHEN is_verified THEN verification_status ELSE 'pending' END,
   updated_at=now() WHERE id=p_driver_id;
 RETURN jsonb_build_object('success',true);
END; $function$
;

-- enforce_driver_identity_grace: existed before 1317 (last body: 790), replaced
-- by CREATE OR REPLACE there - restore 790's body. The 790 cron job
-- driver-identity-grace-790 still calls it and keeps working.
CREATE OR REPLACE FUNCTION public.enforce_driver_identity_grace()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE r record; n integer := 0;
BEGIN
 FOR r IN SELECT id,user_id FROM public.drivers
   WHERE is_verified AND identity_grace_until IS NOT NULL AND identity_grace_until < now()
     AND identity_suspended_at IS NULL
   FOR UPDATE
 LOOP
  -- The missing-documents answer is taken again inside the statement that
  -- suspends, so a document that arrives while the loop runs cannot be missed.
  UPDATE public.drivers SET identity_suspension_offers_on=accepts_deliveries, identity_suspended_at=now(),
    accepts_deliveries=false, updated_at=now()
   WHERE id=r.id AND identity_suspended_at IS NULL
     AND cardinality(public.driver_missing_documents_790(r.id))>0;
  IF NOT FOUND THEN CONTINUE; END IF;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'الطلبات الجديدة وقفت لحد ما ترفع المستندات',
   'انتهت مهلة رفع المستندات الناقصة ('||public._driver_missing_docs_ar_790(public.driver_missing_documents_790(r.id))||'). حسابك ورصيدك زي ما هم. ارفعها من صفحة المستندات، ولما الإدارة تقبلها الطلبات ترجع علطول.',
   'verification',jsonb_build_object('driver_id',r.id,'identity_suspended',true),'/driver/documents',true,'driver_identity_suspended_790:'||r.id
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_identity_suspended_790:'||r.id);
  n := n+1;
 END LOOP;
 RETURN n;
END; $function$;
REVOKE ALL ON FUNCTION public.enforce_driver_identity_grace() FROM PUBLIC, anon, authenticated;

-- driver_approval_documents_ready: 1317 revokes EXECUTE from authenticated on
-- this wrapper and grants it to postgres and service_role (1317:368-370). The
-- rollback keeps that revoke, the same way it keeps 1314's on
-- driver_application_documents_ready above: the grant is a disclosure hole, not
-- a feature of the pre-1317 state, and the SECURITY DEFINER callers reach the
-- wrapper as the owner. Nothing to run here - this line says the silence is a
-- decision, not an omission. It is also a deliberate divergence from putting the
-- pre-1317 state back exactly as it was: a state that leaked is not restored
-- just because it was the previous one, so do not "fix" this by re-granting.

-- Created by 1317 alone (nothing below 1317 defines it): dropped.
DROP FUNCTION IF EXISTS public._driver_doc_on_file_1317(uuid, text);
-- Created by 1317 alone (nothing below 1317 defines it): dropped.
DROP FUNCTION IF EXISTS public._driver_doc_uploaded_1317(uuid, text);
-- Created by 1317 alone (nothing below 1317 defines it): dropped.
DROP FUNCTION IF EXISTS public._driver_missing_awaiting_expiry_1317(uuid, text[]);
-- Created by 1317 alone (nothing below 1317 defines it): dropped.
DROP FUNCTION IF EXISTS public._driver_missing_docs_ar_1317(uuid, text[]);

-- Created by 1317 alone (nothing below 1317 defines it): dropped. This is the
-- CHECK constraint the forward migration adds to driver_documents (the two
-- vehicle documents must live in the 'driver-documents' bucket). It is a
-- 1317-only object, so the rollback removes it rather than leaving it behind
-- as a silent leftover. (Fix, HOLD item 2: the rollback now drops it, and the
-- rollback execution test asserts it is gone.)
ALTER TABLE public.driver_documents DROP CONSTRAINT IF EXISTS driver_documents_vehicle_bucket_1317;

-- The column goes away LAST: the two views (restored above) depended on it.
ALTER TABLE public.platform_settings DROP COLUMN IF EXISTS require_captain_vehicle_documents;
