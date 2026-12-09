-- NNNN: require_driver_documents — one flag governs the captain documents gate.
--
-- Owner decision (2026-12-09 18:43 EET): the single flag governs BOTH the
-- documents condition and EXPIRY_REQUIRED.
--   * Flag OFF (default false): no documents condition AND no EXPIRY_REQUIRED.
--     The national ID alone suffices; no expiry date is required.
--   * Flag ON: both licences and their expiry dates are required, exactly as
--     today.
-- A condition asking for expiry dates on documents that are not required at
-- all is the same wall one step later; with the flag off it would be decor.
-- The approval path in 790/791 is otherwise unchanged.
--
-- LANDING EFFECT (read this before applying): the column defaults to false,
-- so landing this migration makes identity-only approval possible immediately
-- (that is the owner's stated policy: the national ID is currently the only
-- required captain document; the licences are not mandatory). Turning the
-- flag ON restores today's licence requirement. No captain is approved by
-- landing: approval stays an admin decision per driver.
--
-- What the flag covers (all three, and only these, in 790/791):
--   1. driver_application_documents_ready — the two-licence check becomes
--      identity-only while the flag is off.
--   2. EXPIRY_REQUIRED (791:241-246) — skipped while the flag is off.
--   3. The three-document count (790:678-681, re-issued in 791) — skipped
--      while the flag is off (an identity-only captain counts 1).
-- What it does NOT cover (unchanged in both states):
--   * The national ID gates (on file, reviewed, 14 digits, phone, duplicate).
--     A captain without a national ID still cannot be approved.
--   * ACTIVE_VEHICLE_REQUIRED — a captain still needs an active vehicle to
--     work; the flag is about documents, not about the vehicle.
--   * complete_driver_onboarding (baseline) — its vehicle check stays.
--
-- Pattern: an exact copy of require_provider_documents (column, setter RPC,
-- config views, owner-only admin field, guard trigger). One deliberate
-- difference: the provider setter auto-approves pending merchants when the
-- flag turns off. This setter does NOT auto-approve drivers: approving a
-- captain is an admin decision per driver and always needs the reviewed
-- national ID. Turning the flag off only changes what the next approval
-- decision requires.
--
-- Pre-image pins (computed from the verbatim file text on PostgreSQL 16.16
-- and 17.12, identical on both; see PROOF.md):
--   * guard_platform_settings_owner_fields: c0bafa1dcb587acca3e922bead0c10d2 (443 body)
--   * driver_application_documents_ready: 155fd622029cb995a751ec61bac3fbf1 (baseline body)
--   * review_driver_application: d0befe9106458971df69bf71546fb01e (791 body)
-- No migration 444-1286 touches the guard (verified by grep on master
-- 6fab14d); the pin fails loudly if the head moved under this file.

-- ---------- A0: preconditions (fail loudly on a drifted pre-image) ----------
DO $nnnn_a0$
DECLARE
  v_guard text;
  v_pred text;
  v_review text;
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_settings'
                AND column_name = 'require_driver_documents') THEN
    RAISE EXCEPTION 'NNNN A0: require_driver_documents already exists (already applied?)';
  END IF;
  IF to_regprocedure('public.guard_platform_settings_owner_fields()') IS NULL THEN
    RAISE EXCEPTION 'NNNN A0: guard_platform_settings_owner_fields() missing';
  END IF;
  v_guard := pg_get_functiondef('public.guard_platform_settings_owner_fields()'::regprocedure);
  IF md5(v_guard) <> 'c0bafa1dcb587acca3e922bead0c10d2' THEN
    RAISE EXCEPTION 'NNNN A0: guard_platform_settings_owner_fields drifted from its pinned 443 pre-image (md5 %)', md5(v_guard);
  END IF;
  IF to_regprocedure('public.driver_application_documents_ready(uuid)') IS NULL THEN
    RAISE EXCEPTION 'NNNN A0: driver_application_documents_ready(uuid) missing';
  END IF;
  v_pred := pg_get_functiondef('public.driver_application_documents_ready(uuid)'::regprocedure);
  IF md5(v_pred) <> '155fd622029cb995a751ec61bac3fbf1' THEN
    RAISE EXCEPTION 'NNNN A0: driver_application_documents_ready drifted from its pinned baseline pre-image (md5 %)', md5(v_pred);
  END IF;
  IF to_regprocedure('public.review_driver_application(uuid,boolean,text)') IS NULL THEN
    RAISE EXCEPTION 'NNNN A0: review_driver_application(uuid,boolean,text) missing';
  END IF;
  v_review := pg_get_functiondef('public.review_driver_application(uuid,boolean,text)'::regprocedure);
  IF md5(v_review) <> 'd0befe9106458971df69bf71546fb01e' THEN
    RAISE EXCEPTION 'NNNN A0: review_driver_application drifted from its pinned 791 pre-image (md5 %)', md5(v_review);
  END IF;
  IF to_regclass('public.app_public_config') IS NULL THEN
    RAISE EXCEPTION 'NNNN A0: app_public_config missing';
  END IF;
  IF to_regclass('public.platform_public_config') IS NULL THEN
    RAISE EXCEPTION 'NNNN A0: platform_public_config missing (564 not applied?)';
  END IF;
END $nnnn_a0$;

-- ---------- 1. column (mirrors require_provider_documents) ----------
ALTER TABLE public.platform_settings
  ADD COLUMN require_driver_documents boolean NOT NULL DEFAULT false;

-- ---------- 2. flag reader (server-side only; never a client/screen read) ----------
CREATE OR REPLACE FUNCTION public._driver_documents_required()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT COALESCE((SELECT require_driver_documents FROM public.platform_settings WHERE id = 'default'), false);
$function$;
REVOKE ALL ON FUNCTION public._driver_documents_required() FROM PUBLIC, anon, authenticated;

-- ---------- 3. setter RPC (mirrors set_require_provider_documents) ----------
CREATE OR REPLACE FUNCTION public.set_require_driver_documents(p_required boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the platform owner can change driver document requirements';
  END IF;

  INSERT INTO public.platform_settings (id, require_driver_documents, updated_at)
  VALUES ('default', COALESCE(p_required, false), now())
  ON CONFLICT (id) DO UPDATE
    SET require_driver_documents = COALESCE(p_required, false),
        updated_at = now();

  -- NNNN: deliberately NO auto-approve (the provider setter approves pending
  -- merchants when its flag turns off). Approving a captain is an admin
  -- decision per driver and always needs the reviewed national ID; turning
  -- this flag off only changes what the next approval decision requires.
  PERFORM public.write_audit(
    'SET_REQUIRE_DRIVER_DOCUMENTS',
    'platform_settings',
    'default',
    jsonb_build_object('require_driver_documents', COALESCE(p_required, false))
  );

  RETURN jsonb_build_object(
    'ok', true,
    'require_driver_documents', COALESCE(p_required, false)
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.set_require_driver_documents(p_required boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_require_driver_documents(p_required boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_require_driver_documents(p_required boolean) TO postgres;
GRANT EXECUTE ON FUNCTION public.set_require_driver_documents(p_required boolean) TO service_role;

-- ---------- 4. predicate: flag off = identity only, flag on = today's check ----------
CREATE OR REPLACE FUNCTION public.driver_application_documents_ready(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT CASE WHEN public._driver_documents_required() THEN
   NOT EXISTS (
    SELECT 1 FROM (VALUES('driving_license'),('vehicle_registration')) required(doc_type)
    WHERE NOT EXISTS(SELECT 1 FROM public.driver_documents doc
      JOIN storage.objects obj ON obj.bucket_id='driver-documents' AND obj.name=doc.file_url
      WHERE doc.driver_id=p_driver_id AND doc.doc_type=required.doc_type
      AND doc.status IN ('pending','verified')
      AND (doc.expires_at IS NULL OR doc.expires_at >= current_date)))
  ELSE public._driver_identity_on_file(p_driver_id)
  END;
$function$;

-- ---------- 5. review_driver_application: 791 body + the flag gates (NNNN) ----------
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
  -- NNNN: expiry is required only while the flag is on. Flag off => no
  -- EXPIRY_REQUIRED: asking for expiry dates on documents that are not
  -- required at all is the same wall one step later.
  -- 791: the admin, not the captain, confirms the licence and registration expiry.
  IF public._driver_documents_required() AND EXISTS(SELECT 1 FROM (VALUES('driving_license'),('vehicle_registration')) r(t)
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
  -- NNNN: the three-document count below applies only while the flag is on;
  -- flag off => an identity-only captain counts 1 and still passes.
  PERFORM public._driver_adopt_work_request_id(p_driver_id);
  IF public._driver_documents_required() AND (SELECT count(DISTINCT x.doc_type) FROM public.driver_documents x WHERE x.driver_id=p_driver_id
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

-- ---------- 6. guard: 443 body + the driver block (NNNN) ----------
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
    -- NNNN: the driver documents flag is owner-only, same as the provider one.
    IF TG_OP = 'UPDATE' AND NEW.require_driver_documents IS DISTINCT FROM OLD.require_driver_documents THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change driver document requirements';
      END IF;
    ELSIF TG_OP = 'INSERT' AND NEW.require_driver_documents IS TRUE THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'Only the platform owner can change driver document requirements';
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

-- ---------- 7. config views (mirrors require_provider_documents) ----------
CREATE OR REPLACE VIEW public.app_public_config AS  SELECT id,
    app_name,
    support_email,
    support_phone,
    maintenance_mode,
    min_app_version_android,
    min_app_version_ios,
    require_provider_documents,
    require_driver_documents
   FROM platform_settings;
COMMENT ON VIEW public.app_public_config IS
  'NNNN: require_driver_documents added beside require_provider_documents (owner-run view).';

CREATE OR REPLACE VIEW public.platform_public_config
WITH (security_barrier = true) AS
SELECT id, require_provider_documents, discovery_radius_km, require_driver_documents
  FROM public.platform_settings
 WHERE id = 'default';
COMMENT ON VIEW public.platform_public_config IS
  '564 + NNNN: the only platform_settings values non-admin clients read '
  '(signup document rule, discovery radius, driver document rule). Owner-run, row id=default.';
REVOKE ALL ON public.platform_public_config FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.platform_public_config TO anon, authenticated;

-- ---------- post-checks ----------
DO $nnnn_post$
DECLARE
  v_guard text;
  v_review text;
  v_pred text;
  v_proc record;
BEGIN
  -- Column exists, NOT NULL, defaults to false.
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'platform_settings'
                    AND column_name = 'require_driver_documents'
                    AND is_nullable = 'NO'
                    AND column_default = 'false') THEN
    RAISE EXCEPTION 'NNNN post-check failed: require_driver_documents column missing or wrong definition';
  END IF;
  -- Guard covers the new column and kept every 443 clause.
  v_guard := pg_get_functiondef('public.guard_platform_settings_owner_fields()'::regprocedure);
  IF v_guard NOT LIKE '%require_driver_documents%' THEN
    RAISE EXCEPTION 'NNNN post-check failed: owner guard does not cover require_driver_documents';
  END IF;
  IF v_guard NOT LIKE '%require_provider_documents%'
     OR v_guard NOT LIKE '%cancel_suspension_days%'
     OR v_guard NOT LIKE '%whatsapp_otp_number%'
     OR v_guard NOT LIKE '%feature_flags%' THEN
    RAISE EXCEPTION 'NNNN post-check failed: owner guard lost a 443 clause';
  END IF;
  -- Review still carries the flag gates and the untouched gates.
  v_review := pg_get_functiondef('public.review_driver_application(uuid,boolean,text)'::regprocedure);
  IF v_review NOT LIKE '%_driver_documents_required()%' THEN
    RAISE EXCEPTION 'NNNN post-check failed: review does not read the flag';
  END IF;
  IF v_review NOT LIKE '%EXPIRY_REQUIRED%'
     OR v_review NOT LIKE '%ACTIVE_VEHICLE_REQUIRED%'
     OR v_review NOT LIKE '%IDENTITY_NOT_REVIEWED%'
     OR v_review NOT LIKE '%NATIONAL_ID_NUMBER_REQUIRED%' THEN
    RAISE EXCEPTION 'NNNN post-check failed: review lost an untouched gate';
  END IF;
  -- Predicate carries both branches.
  v_pred := pg_get_functiondef('public.driver_application_documents_ready(uuid)'::regprocedure);
  IF v_pred NOT LIKE '%_driver_identity_on_file%'
     OR v_pred NOT LIKE '%driving_license%' THEN
    RAISE EXCEPTION 'NNNN post-check failed: predicate lost a branch';
  END IF;
  -- Setter + helper properties.
  SELECT prosecdef, proconfig, proowner
    INTO v_proc
    FROM pg_proc WHERE oid = 'public.set_require_driver_documents(boolean)'::regprocedure;
  IF NOT v_proc.prosecdef OR v_proc.proconfig <> ARRAY['search_path=public, pg_temp']::text[] THEN
    RAISE EXCEPTION 'NNNN post-check failed: setter properties changed';
  END IF;
  -- platform_public_config column set (564 asserted the old set; NNNN asserts the new one).
  IF (SELECT array_agg(attname::text ORDER BY attnum) FROM pg_attribute
       WHERE attrelid = 'public.platform_public_config'::regclass AND attnum > 0 AND NOT attisdropped)
     <> ARRAY['id','require_provider_documents','discovery_radius_km','require_driver_documents'] THEN
    RAISE EXCEPTION 'NNNN post-check failed: platform_public_config column set changed';
  END IF;
  -- app_public_config carries the column.
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.app_public_config'::regclass AND attname = 'require_driver_documents') THEN
    RAISE EXCEPTION 'NNNN post-check failed: app_public_config lost require_driver_documents';
  END IF;
  -- Default row reads false (flag off on landing).
  IF (SELECT COALESCE(require_driver_documents, true) FROM public.platform_settings WHERE id = 'default') THEN
    RAISE EXCEPTION 'NNNN post-check failed: default row does not read false';
  END IF;
END $nnnn_post$;
