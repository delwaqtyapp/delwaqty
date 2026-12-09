-- Rollback for 791. Restores review_driver_application and
-- admin_driver_application_view to their 790 bodies, and
-- driver_complete_registration and upsert_driver_document to their baseline
-- bodies. Drops the 791 triggers, functions, cron job, index and columns.
-- Offers on hold at rollback time are restored first (accepts_deliveries returns
-- to its pre-hold value unless a 790 identity suspension is active).
-- RULE: a pin must be computed from a clean apply of the migration, never copied
-- from the pre-migration body. c_791_md5 is the md5 of the text between the
-- dollar-quote tags of review_driver_application in 791 (what pg_proc.prosrc
-- holds after a clean apply). Recompute it if 791 is renumbered or the body text
-- changes, comments included. No top-level BEGIN/COMMIT.

DO $pre$
DECLARE c_791_md5 constant text := '6db417ede7d854f5f7240f0af44c4155';
BEGIN
 IF md5((SELECT prosrc FROM pg_proc WHERE oid='public.review_driver_application(uuid,boolean,text)'::regprocedure)) <> c_791_md5 THEN
  RAISE EXCEPTION '791 rollback: review_driver_application is not the 791 body; refusing to overwrite a later change';
 END IF;
END
$pre$;

UPDATE public.drivers SET accepts_deliveries=CASE WHEN identity_suspended_at IS NULL THEN coalesce(offers_hold_prev_accepts,false) ELSE false END,
  offers_hold_at=NULL, offers_hold_reason=NULL, offers_hold_prev_accepts=NULL
 WHERE offers_hold_at IS NOT NULL;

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

CREATE OR REPLACE FUNCTION public.admin_driver_application_view(p_driver_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE g text; d public.drivers%ROWTYPE; v public.vehicles%ROWTYPE; bc public.driver_background_checks_790%ROWTYPE;
        reg text; idf text; idb text; ins date; k text;
BEGIN
 g := public._driver_admin_gate_790(p_driver_id);
 IF g IS NOT NULL THEN RETURN jsonb_build_object('success',false,'reason',g); END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id;
 SELECT * INTO bc FROM public.driver_background_checks_790 WHERE driver_id=p_driver_id;
 SELECT * INTO v FROM public.vehicles WHERE driver_id=p_driver_id AND is_active ORDER BY created_at DESC LIMIT 1;
 SELECT file_url INTO reg FROM public.driver_documents WHERE driver_id=p_driver_id AND doc_type='vehicle_registration' ORDER BY created_at DESC LIMIT 1;
 SELECT x.file_url, x.storage_bucket INTO idf, idb FROM public.driver_documents x
  JOIN storage.objects o ON o.bucket_id=x.storage_bucket AND o.name=x.file_url
  WHERE x.driver_id=p_driver_id AND x.doc_type='identity'
    AND x.status IN ('pending','verified') AND (x.expires_at IS NULL OR x.expires_at >= current_date)
  ORDER BY x.created_at DESC LIMIT 1;
 IF idf IS NULL THEN
  SELECT w.id_card_path, 'identity-documents' INTO idf, idb FROM public.work_requests w
   JOIN storage.objects o ON o.bucket_id='identity-documents' AND o.name=w.id_card_path
   WHERE w.user_id=d.user_id AND w.status IN ('pending','approved') AND w.id_card_path IS NOT NULL
     AND NOT public._driver_wr_id_rejected_790(d.id,w.id_card_path) ORDER BY w.created_at DESC LIMIT 1;
 END IF;
 SELECT coalesce((SELECT expires_at FROM public.driver_documents WHERE driver_id=p_driver_id AND doc_type='insurance' ORDER BY created_at DESC LIMIT 1), v.insurance_expires_at) INTO ins;
 k := public._driver_phone_key(d.phone);
 RETURN jsonb_build_object('success',true,
  'driver',jsonb_build_object('id',d.id,'full_name',d.full_name,'phone',d.phone,'national_id_number',d.national_id_number,
     'verification_status',d.verification_status,'is_verified',d.is_verified),
  'vehicle',jsonb_build_object('plate_registered',v.plate_number,'plate_typed_on_profile',d.vehicle_plate,
     'category',v.category,'color',v.color,'registration_photo',reg,
     'plate_matches_profile',(v.plate_number IS NOT DISTINCT FROM d.vehicle_plate)),
  'identity',jsonb_build_object('photo',idf,'photo_bucket',idb,'on_file',public._driver_identity_on_file(p_driver_id),
     'reviewed',public._driver_identity_verified_790(p_driver_id),
     'grace_until',d.identity_grace_until,'suspended_at',d.identity_suspended_at),
  'insurance',jsonb_build_object('on_file',ins IS NOT NULL OR EXISTS(SELECT 1 FROM public.driver_documents WHERE driver_id=p_driver_id AND doc_type='insurance'),
     'expires_at',ins,'lapsed',(ins IS NOT NULL AND ins<current_date)),
  'rereview',jsonb_build_object('required',d.rereview_required_at IS NOT NULL,'since',d.rereview_required_at,'reason',d.rereview_reason),
  'background_check',jsonb_build_object('status',d.background_check_status,
     'label',CASE d.background_check_status WHEN 'passed' THEN 'checked_clean' WHEN 'failed' THEN 'checked_not_clean'
              WHEN 'pending' THEN 'in_progress' ELSE 'not_checked' END,
     'decided_at',bc.decided_at,'decided_by',bc.decided_by,'note',bc.note),
  -- A duplicate id is shown only for drivers this admin may already open; a
  -- regional reviewer learns that a duplicate exists and how many, not who.
  'duplicates',jsonb_build_object(
     'phone',COALESCE((SELECT jsonb_agg(o.id) FROM public.drivers o WHERE o.id<>d.id AND k IS NOT NULL AND public._driver_phone_key(o.phone)=k
        AND public._storage_doc_admin_scope(o.user_id,'DRIVER_VERIFY')),'[]'::jsonb),
     'phone_count',(SELECT count(*) FROM public.drivers o WHERE o.id<>d.id AND k IS NOT NULL AND public._driver_phone_key(o.phone)=k),
     'national_id',COALESCE((SELECT jsonb_agg(o.id) FROM public.drivers o WHERE o.id<>d.id AND d.national_id_number IS NOT NULL AND o.national_id_number=d.national_id_number
        AND public._storage_doc_admin_scope(o.user_id,'DRIVER_VERIFY')),'[]'::jsonb),
     'national_id_count',(SELECT count(*) FROM public.drivers o WHERE o.id<>d.id AND d.national_id_number IS NOT NULL AND o.national_id_number=d.national_id_number)),
  'documents',COALESCE((SELECT jsonb_agg(jsonb_build_object('doc_type',x.doc_type,'status',x.status,'file_url',x.file_url,'bucket',x.storage_bucket,'expires_at',x.expires_at) ORDER BY x.created_at)
     FROM public.driver_documents x WHERE x.driver_id=p_driver_id),'[]'::jsonb),
  'missing_documents',public.driver_missing_documents_790(p_driver_id),
  'ready_to_approve',public.driver_approval_documents_ready(p_driver_id) AND d.national_id_number IS NOT NULL
     AND public._driver_identity_verified_790(p_driver_id));
END; $function$;

CREATE OR REPLACE FUNCTION public.driver_complete_registration(p_full_name text, p_phone text DEFAULT NULL::text, p_vehicle_type text DEFAULT NULL::text, p_vehicle_plate text DEFAULT NULL::text, p_vehicle_color text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_driver uuid;
  v_vehicle uuid;
BEGIN
  IF p_vehicle_type IS NOT NULL AND p_vehicle_type NOT IN ('motorcycle','tuk_tuk','tricycle','car') THEN
    RAISE EXCEPTION 'Invalid delivery vehicle type';
  END IF;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF p_full_name IS NULL OR btrim(p_full_name) = '' THEN
    RAISE EXCEPTION 'Full name is required';
  END IF;

  SELECT id INTO v_driver FROM public.drivers WHERE user_id = v_uid LIMIT 1;

  IF v_driver IS NULL THEN
    INSERT INTO public.drivers
      (user_id, full_name, phone, vehicle_type, vehicle_plate,
       vehicle_color, status, is_online, is_active, is_verified,
       verification_status, onboarding_step, created_at, updated_at)
    VALUES
      (v_uid, btrim(p_full_name), p_phone, p_vehicle_type, p_vehicle_plate,
       p_vehicle_color, 'offline', false, true, false, 'pending', 1,
       now(), now())
    RETURNING id INTO v_driver;
  ELSE
    UPDATE public.drivers
       SET full_name = btrim(p_full_name),
           phone = COALESCE(p_phone, phone),
           vehicle_type = COALESCE(p_vehicle_type, vehicle_type),
           vehicle_plate = COALESCE(p_vehicle_plate, vehicle_plate),
           vehicle_color = COALESCE(p_vehicle_color, vehicle_color),
           updated_at = now()
     WHERE id = v_driver
      RETURNING id INTO v_driver;
  END IF;

  -- A driver with no vehicle can never satisfy the dispatch filter.
  IF p_vehicle_type IS NOT NULL AND btrim(COALESCE(p_vehicle_plate,'')) <> '' THEN
    SELECT id INTO v_vehicle
      FROM public.vehicles
     WHERE driver_id = v_driver
       AND category = p_vehicle_type
     LIMIT 1;

    IF v_vehicle IS NULL THEN
      -- The live vehicles table uses `category` (not vehicle_type),
      -- `plate_number` (not vehicle_plate) and `color` (not
      -- vehicle_color).
      INSERT INTO public.vehicles
        (driver_id, category, plate_number, color, is_active, is_verified, created_at)
      VALUES
        (v_driver, p_vehicle_type, p_vehicle_plate, p_vehicle_color, true, false, now())
      RETURNING id INTO v_vehicle;
    ELSE
      UPDATE public.vehicles
         SET is_active = true,
             plate_number = COALESCE(p_vehicle_plate, plate_number),
             color = COALESCE(p_vehicle_color, color)
       WHERE id = v_vehicle;
    END IF;

    UPDATE public.drivers SET active_vehicle_id = v_vehicle WHERE id = v_driver;
  END IF;

  RETURN jsonb_build_object(
    'ok', true, 'driver_id', v_driver, 'vehicle_id', v_vehicle
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.upsert_driver_document(p_driver_id uuid, p_doc_type text, p_file_url text, p_file_name text DEFAULT NULL::text, p_file_size integer DEFAULT NULL::integer, p_expires_at date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_id UUID;
  v_existing UUID;
  v_driver_id UUID;
BEGIN
  -- Canonical identity: caller may provide either the drivers.id (canonical) or,
  -- defensively, the users.id of their own account. Both must be owned by the
  -- caller unless they are an owner.
  v_driver_id := p_driver_id;
  IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE id = p_driver_id) THEN
    SELECT id INTO v_driver_id FROM public.drivers WHERE user_id = p_driver_id;
    IF v_driver_id IS NULL THEN
      RETURN jsonb_build_object('success', false, 'reason', 'DRIVER_NOT_FOUND');
    END IF;
  END IF;

  IF NOT (EXISTS (
        SELECT 1 FROM public.drivers d
         WHERE d.id = v_driver_id AND d.user_id = auth.uid()
      ) OR public._is_owner_uid(auth.uid())) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'FORBIDDEN');
  END IF;

  IF p_doc_type NOT IN ('identity','driving_license','vehicle_registration','insurance','vehicle_photo','profile_photo')
    OR p_file_url IS NULL OR p_file_url LIKE '%://%'
    OR (split_part(p_file_url,'/',2) <> v_driver_id::text AND split_part(p_file_url,'/',2) <> auth.uid()::text)
    OR NOT EXISTS(SELECT 1 FROM storage.objects WHERE bucket_id='driver-documents' AND name=p_file_url)
    OR (p_expires_at IS NOT NULL AND p_expires_at < current_date) THEN
    RETURN jsonb_build_object('success',false,'reason','INVALID_DOCUMENT');
  END IF;

  PERFORM 1 FROM public.drivers WHERE id=v_driver_id FOR UPDATE;
  SELECT id INTO v_existing FROM driver_documents
  WHERE driver_id = v_driver_id AND doc_type = p_doc_type
  ORDER BY created_at DESC LIMIT 1;

  IF v_existing IS NOT NULL THEN
    UPDATE driver_documents SET
      file_url = p_file_url,
      file_name = COALESCE(p_file_name, file_name),
      file_size = COALESCE(p_file_size, file_size),
      expires_at = p_expires_at,
      status = 'pending',
      rejection_reason = NULL,
      reviewed_at = NULL
    WHERE id = v_existing RETURNING id INTO v_id;
  ELSE
    INSERT INTO driver_documents (driver_id, doc_type, file_url, file_name, file_size, expires_at, status)
    VALUES (v_driver_id, p_doc_type, p_file_url, p_file_name, p_file_size, p_expires_at, 'pending')
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('success', true, 'document_id', v_id);
END;
$function$;

DO $post$
DECLARE c_790_md5 constant text := '02595c566ad2c9f7e5e9206def05566f';
BEGIN
 IF md5((SELECT prosrc FROM pg_proc WHERE oid='public.review_driver_application(uuid,boolean,text)'::regprocedure)) <> c_790_md5 THEN
  RAISE EXCEPTION '791 rollback: review_driver_application does not match the 790 body after restore';
 END IF;
END
$post$;

SELECT cron.unschedule('driver-holds-791');
DROP TRIGGER IF EXISTS drivers_zoffers_choice_791 ON public.drivers;
DROP TRIGGER IF EXISTS drivers_offers_hold_guard_791 ON public.drivers;
DROP FUNCTION IF EXISTS public.drivers_offers_choice_791();
DROP TRIGGER IF EXISTS drivers_phone_release_791 ON public.drivers;
DROP FUNCTION IF EXISTS public.drivers_offers_hold_guard_791();
DROP FUNCTION IF EXISTS public.drivers_phone_release_791();
DROP FUNCTION IF EXISTS public.enforce_driver_holds_791();
DROP FUNCTION IF EXISTS public.admin_shared_plates_report();
DROP FUNCTION IF EXISTS public.admin_set_driver_document_expiry(uuid,text,date);
DROP FUNCTION IF EXISTS public._driver_hold_offers_791(uuid,text);
DROP FUNCTION IF EXISTS public._driver_release_offers_791(uuid,text);
DROP INDEX IF EXISTS public.vehicles_plate_key_791_idx;
DROP FUNCTION IF EXISTS public._plate_key_791(text);
ALTER TABLE public.drivers
  DROP COLUMN IF EXISTS offers_hold_at, DROP COLUMN IF EXISTS offers_hold_reason,
  DROP COLUMN IF EXISTS offers_hold_prev_accepts, DROP COLUMN IF EXISTS doc_expiry_flagged_at;
ALTER TABLE public.driver_documents
  DROP COLUMN IF EXISTS expires_confirmed_by, DROP COLUMN IF EXISTS expires_confirmed_at;
