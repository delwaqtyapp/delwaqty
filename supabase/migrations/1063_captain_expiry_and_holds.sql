-- 1063 is 791, renumbered. Production's registry high-water is 1023 and 791 has no
-- row there, so 791 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 791's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 6 of 18 in the renumber block; see the plan.
-- 791: document expiry set by the admin, holds on offers, shared plates, and a
-- registration call that cannot rewrite an approved captain. Stacked on 790.
--   1. Captain-typed expiry dates are ignored. The admin enters the expiry for
--      the licence, registration (and insurance if on file); approval requires
--      the licence and registration expiry.
--   2. A daily check flags a lapsed licence, registration or insurance, and
--      after 14 days (DEFAULT, not an owner decision) holds new offers until the
--      admin confirms a new expiry.
--   3. A verified captain with no phone is prompted and held from new offers
--      until he adds one. Not deactivated; account and balance untouched.
--   4. Shared plates are flagged to the admin, never blocked.
--   5. driver_complete_registration cannot rewrite an approved captain.
-- Bodies re-emitted and their source:
--   review_driver_application, admin_driver_application_view <- 790 (this stack)
--   driver_complete_registration, upsert_driver_document     <- 000_baseline.sql
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

ALTER TABLE public.drivers
  ADD COLUMN IF NOT EXISTS offers_hold_at timestamptz,
  ADD COLUMN IF NOT EXISTS offers_hold_reason text CHECK (offers_hold_reason IN ('phone','document_expiry')),
  ADD COLUMN IF NOT EXISTS offers_hold_prev_accepts boolean,
  ADD COLUMN IF NOT EXISTS doc_expiry_flagged_at timestamptz;
ALTER TABLE public.driver_documents
  ADD COLUMN IF NOT EXISTS expires_confirmed_by uuid,
  ADD COLUMN IF NOT EXISTS expires_confirmed_at timestamptz;

CREATE OR REPLACE FUNCTION public._plate_key_791(p_plate text)
 RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'pg_temp'
AS $function$ SELECT NULLIF(upper(regexp_replace(coalesce(p_plate,''),'[^0-9A-Za-z\u0600-\u06FF]','','g')),''); $function$;
CREATE INDEX IF NOT EXISTS vehicles_plate_key_791_idx ON public.vehicles (public._plate_key_791(plate_number));

-- Hold invariant: while a hold is set offers stay off, whoever writes the row.
-- Captains cannot touch the hold fields.
CREATE OR REPLACE FUNCTION public.drivers_offers_hold_guard_791()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF TG_OP='UPDATE' AND current_user IN ('authenticated','anon') AND NOT public.is_admin() THEN
  IF NEW.offers_hold_at IS DISTINCT FROM OLD.offers_hold_at
     OR NEW.offers_hold_reason IS DISTINCT FROM OLD.offers_hold_reason
     OR NEW.offers_hold_prev_accepts IS DISTINCT FROM OLD.offers_hold_prev_accepts
     OR NEW.doc_expiry_flagged_at IS DISTINCT FROM OLD.doc_expiry_flagged_at THEN
   RAISE EXCEPTION 'offer hold fields are managed by the platform';
  END IF;
 END IF;
 IF NEW.offers_hold_at IS NOT NULL AND NEW.accepts_deliveries THEN
  IF current_user IN ('authenticated','anon') AND NOT public.is_admin() THEN
   RAISE EXCEPTION 'OFFERS_ON_HOLD' USING HINT='الطلبات واقفة لحد ما تكمّل المطلوب (رقم الموبايل أو تجديد المستند)';
  END IF;
  NEW.accepts_deliveries := false;
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.drivers_offers_hold_guard_791() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS drivers_offers_hold_guard_791 ON public.drivers;
CREATE TRIGGER drivers_offers_hold_guard_791 BEFORE INSERT OR UPDATE ON public.drivers
 FOR EACH ROW EXECUTE FUNCTION public.drivers_offers_hold_guard_791();

CREATE OR REPLACE FUNCTION public._driver_hold_offers_791(p_driver_id uuid, p_reason text)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 UPDATE public.drivers SET offers_hold_prev_accepts=accepts_deliveries, offers_hold_at=now(),
   offers_hold_reason=p_reason, accepts_deliveries=false, updated_at=now()
  WHERE id=p_driver_id AND offers_hold_at IS NULL;
 RETURN FOUND;
END; $function$;
REVOKE ALL ON FUNCTION public._driver_hold_offers_791(uuid,text) FROM PUBLIC, anon, authenticated;

-- Release restores offers only if he had them on before the hold and no 790
-- identity suspension is still active.
CREATE OR REPLACE FUNCTION public._driver_release_offers_791(p_driver_id uuid, p_reason text)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 UPDATE public.drivers SET
   accepts_deliveries=CASE WHEN identity_suspended_at IS NULL THEN coalesce(offers_hold_prev_accepts,false) ELSE false END,
   offers_hold_at=NULL, offers_hold_reason=NULL, offers_hold_prev_accepts=NULL, updated_at=now()
  WHERE id=p_driver_id AND offers_hold_reason=p_reason;
 RETURN FOUND;
END; $function$;
REVOKE ALL ON FUNCTION public._driver_release_offers_791(uuid,text) FROM PUBLIC, anon, authenticated;

-- The captain's own latest choice wins: if he turns offers off while a hold is
-- open (directly or through an RPC acting as him), release keeps them off.
-- BEFORE UPDATE OF accepts_deliveries fires even when the value is unchanged.
-- Named z* so it fires after the hold guard (triggers run alphabetically), which
-- would otherwise reject the captain-side change to the prev field.
CREATE OR REPLACE FUNCTION public.drivers_offers_choice_791()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF OLD.offers_hold_at IS NOT NULL AND NEW.offers_hold_at IS NOT NULL
    AND NOT NEW.accepts_deliveries AND auth.uid() IS NOT NULL AND auth.uid()=NEW.user_id THEN
  NEW.offers_hold_prev_accepts := false;
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.drivers_offers_choice_791() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS drivers_zoffers_choice_791 ON public.drivers;
CREATE TRIGGER drivers_zoffers_choice_791 BEFORE UPDATE OF accepts_deliveries ON public.drivers
 FOR EACH ROW EXECUTE FUNCTION public.drivers_offers_choice_791();

-- Adding a phone releases the phone hold.
CREATE OR REPLACE FUNCTION public.drivers_phone_release_791()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF NEW.offers_hold_reason='phone' AND public._driver_phone_key(NEW.phone) IS NOT NULL THEN
  PERFORM public._driver_release_offers_791(NEW.id,'phone');
 END IF;
 RETURN NULL;
END; $function$;
REVOKE ALL ON FUNCTION public.drivers_phone_release_791() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS drivers_phone_release_791 ON public.drivers;
CREATE TRIGGER drivers_phone_release_791 AFTER UPDATE OF phone ON public.drivers
 FOR EACH ROW EXECUTE FUNCTION public.drivers_phone_release_791();

-- Admin confirms a document's expiry.
CREATE OR REPLACE FUNCTION public.admin_set_driver_document_expiry(p_driver_id uuid, p_doc_type text, p_expires_at date)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE g text;
BEGIN
 g := public._driver_admin_gate_790(p_driver_id);
 IF g IS NOT NULL THEN RETURN jsonb_build_object('success',false,'reason',g); END IF;
 IF p_doc_type NOT IN ('driving_license','vehicle_registration','insurance') OR p_expires_at IS NULL THEN
  RETURN jsonb_build_object('success',false,'reason','INVALID_INPUT');
 END IF;
 UPDATE public.driver_documents SET expires_at=p_expires_at, expires_confirmed_by=auth.uid(), expires_confirmed_at=now()
  WHERE driver_id=p_driver_id AND doc_type=p_doc_type AND status IN ('pending','verified');
 IF NOT FOUND THEN RETURN jsonb_build_object('success',false,'reason','DOCUMENT_NOT_FOUND'); END IF;
 IF NOT EXISTS(SELECT 1 FROM public.driver_documents x WHERE x.driver_id=p_driver_id
     AND x.doc_type IN ('driving_license','vehicle_registration','insurance') AND x.status IN ('pending','verified')
     AND x.expires_at < current_date) THEN
  UPDATE public.drivers SET doc_expiry_flagged_at=NULL WHERE id=p_driver_id;
  PERFORM public._driver_release_offers_791(p_driver_id,'document_expiry');
 END IF;
 RETURN jsonb_build_object('success',true);
END; $function$;
REVOKE ALL ON FUNCTION public.admin_set_driver_document_expiry(uuid,text,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_driver_document_expiry(uuid,text,date) TO authenticated;

-- Daily: phone holds, expiry flags, expiry holds after 14 days.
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
SELECT cron.schedule('driver-holds-791', '40 3 * * *', $cmd$SELECT public.enforce_driver_holds_791()$cmd$);

CREATE OR REPLACE FUNCTION public.admin_shared_plates_report()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF auth.uid() IS NOT NULL AND NOT public._is_owner_uid(auth.uid()) THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 RETURN jsonb_build_object('success',true,'groups',COALESCE((
  SELECT jsonb_agg(jsonb_build_object('plate_key',k,'vehicles',vs) ORDER BY k) FROM (
   SELECT public._plate_key_791(plate_number) AS k,
    jsonb_agg(jsonb_build_object('vehicle_id',id,'driver_id',driver_id,'plate',plate_number,'category',category,'is_active',is_active)) AS vs
   FROM public.vehicles WHERE public._plate_key_791(plate_number) IS NOT NULL
   GROUP BY 1 HAVING count(DISTINCT driver_id)>1) s),'[]'::jsonb));
END; $function$;
REVOKE ALL ON FUNCTION public.admin_shared_plates_report() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_shared_plates_report() TO authenticated;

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

-- admin_driver_application_view: body from 790, adds plate_shared_with.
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
  'plate_shared_with',COALESCE((SELECT jsonb_agg(DISTINCT o.driver_id) FROM public.vehicles o WHERE o.driver_id<>d.id AND v.plate_number IS NOT NULL AND public._plate_key_791(o.plate_number)=public._plate_key_791(v.plate_number)),'[]'::jsonb),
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

-- driver_complete_registration: body from 000_baseline.sql, locked after approval.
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

  -- 791: after approval this call can no longer rewrite the profile, the phone,
  -- the plate or the vehicle. Changes go through the vehicle RPCs, which flag
  -- the captain for re-review.
  IF v_driver IS NOT NULL AND EXISTS(SELECT 1 FROM public.drivers WHERE id = v_driver AND is_verified) THEN
    SELECT active_vehicle_id INTO v_vehicle FROM public.drivers WHERE id = v_driver;
    RETURN jsonb_build_object('ok', true, 'driver_id', v_driver, 'vehicle_id', v_vehicle, 'locked', true);
  END IF;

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

-- upsert_driver_document: body from 000_baseline.sql, ignores captain-typed expiry.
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
    THEN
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
      -- 791: a captain-typed expiry is ignored; the admin confirms it.
      expires_at = NULL, expires_confirmed_by = NULL, expires_confirmed_at = NULL,
      status = 'pending',
      rejection_reason = NULL,
      reviewed_at = NULL
    WHERE id = v_existing RETURNING id INTO v_id;
  ELSE
    INSERT INTO driver_documents (driver_id, doc_type, file_url, file_name, file_size, expires_at, status)
    VALUES (v_driver_id, p_doc_type, p_file_url, p_file_name, p_file_size, NULL, 'pending')
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('success', true, 'document_id', v_id);
END;
$function$;

-- Apply now: phoneless verified captains are prompted and held from new offers.
SELECT public.enforce_driver_holds_791();
