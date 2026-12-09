-- 1062 is 790, renumbered. Production's registry high-water is 1023 and 790 has no
-- row there, so 790 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 790's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 5 of 18 in the renumber block; see the plan.
-- 790: captain onboarding and trust.
--   1. Approval needs the national ID document (doc_type 'identity') and a
--      recorded 14-digit national ID number. The identity must be the one the
--      admin reviewed: a pending upload counts for the grace deadline but not
--      for application approval. Insurance stays optional; its expiry is shown
--      to the admin.
--   2. The background check is a recorded admin decision (status, date, who,
--      note). It is shown on the application and is NEVER a gate.
--   3. Duplicate guard on phone and national ID, plus a plate and
--      registration photo view for the admin. The unique indexes come in a
--      later migration, once the owner has cleared the existing duplicates.
--   4. Existing verified captains missing ANY of the three documents (licence,
--      registration, ID) get 30 days and one Arabic notice that names exactly
--      what is missing, then stop receiving new offers (accepts_deliveries
--      false). Account and balance stay. Uploading the documents and admin
--      approval restore offers only for a captain whose offers were on when the
--      job stopped them (identity_suspension_offers_on); a captain who had
--      turned offers off himself stays off. The columns keep their identity_* names.
--      One definition of "missing": driver_missing_documents_790. Offers come
--      back only if they were on when the job stopped them and the captain's
--      service types still allow offers.
--   5. A rejected ID photo stays rejected against that photo even after the
--      identity row is replaced, an expired row is never verified, and a row that
--      goes back to pending is reviewed again.
--   6. Onboarding does not collect the ID (complete_driver_onboarding still
--      uses the two-document driver_application_documents_ready) while
--      approval requires it. That gap is deliberate: the ID is uploaded on the
--      documents page and checked at approval.
-- Bodies re-emitted here and where they came from:
--   review_driver_application  <- 394_driver_review_member_approval.sql (newest on master)
--   driver_application_documents_ready is NOT changed (000_baseline.sql); it
--   still gates complete_driver_onboarding. A new
--   driver_approval_documents_ready adds the ID for admin approval only.
-- No top-level BEGIN/COMMIT (tool/migration_txn_lint.sh).

ALTER TABLE public.drivers
  ADD COLUMN IF NOT EXISTS identity_grace_until timestamptz,
  ADD COLUMN IF NOT EXISTS identity_suspended_at timestamptz,
  ADD COLUMN IF NOT EXISTS identity_suspension_offers_on boolean,
  ADD COLUMN IF NOT EXISTS rereview_required_at timestamptz,
  ADD COLUMN IF NOT EXISTS rereview_reason text;

-- The background-check note, who decided it and when do not live on
-- public.drivers. That row is readable by the captain himself
-- ("Drivers can view own profile") and by a rider in a matched, arrived or
-- in-progress ride ("drivers ride party read"), on a table-wide SELECT grant
-- (000_baseline.sql:21170-21171), and RLS is row-level: any column on an
-- admitted row is readable. A free-text reviewer note on that row would leak to
-- both. This table has no grant to anon or authenticated at all; the admin
-- reads it through admin_driver_application_view (definer, gated on
-- DRIVER_VERIFY) under the same json keys as before.
CREATE TABLE IF NOT EXISTS public.driver_background_checks_790(
  driver_id uuid PRIMARY KEY REFERENCES public.drivers(id) ON DELETE CASCADE,
  status text NOT NULL,
  note text NOT NULL,
  decided_at timestamptz NOT NULL DEFAULT now(),
  decided_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now());
ALTER TABLE public.driver_background_checks_790 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.driver_background_checks_790 FROM PUBLIC, anon, authenticated;

-- Phone key: digits only, Egypt country code folded away, so +20 106..., 0020
-- 106... and 0106... are the same phone. NULL for anything too short.
CREATE OR REPLACE FUNCTION public._driver_phone_key(p_phone text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d text := regexp_replace(coalesce(p_phone,''),'[^0-9]','','g');
BEGIN
 IF d LIKE '0020%' THEN d := substr(d,5);
 ELSIF d LIKE '20%' AND length(d)=12 THEN d := substr(d,3);
 ELSIF d LIKE '0%' THEN d := substr(d,2);
 END IF;
 IF length(d) < 7 THEN RETURN NULL; END IF;
 RETURN d;
END; $function$;

-- A document row may point at a file in another bucket (the "اعمل معنا" ID in
-- identity-documents), so the same government ID is never asked for twice.
ALTER TABLE public.driver_documents ADD COLUMN IF NOT EXISTS storage_bucket text NOT NULL DEFAULT 'driver-documents'
  CHECK (storage_bucket IN ('driver-documents','identity-documents'));

-- A rejected ID photo stays rejected after the identity row is replaced: the
-- decision is kept against the photo, not against the mutable row.
CREATE TABLE IF NOT EXISTS public.driver_identity_rejections_790(
  driver_id uuid NOT NULL REFERENCES public.drivers(id) ON DELETE CASCADE,
  storage_bucket text NOT NULL,
  file_url text NOT NULL,
  rejected_at timestamptz NOT NULL DEFAULT now(),
  reason text,
  PRIMARY KEY (driver_id, storage_bucket, file_url));
ALTER TABLE public.driver_identity_rejections_790 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.driver_identity_rejections_790 FROM PUBLIC, anon, authenticated;

-- A reference an admin rejected stays rejected. The ledger already keeps a
-- rejected work-request photo out of the fallback; without this, the captain can
-- upload to the same key again and flip the row back to pending, and grace then
-- counts the rejected photo as an ID on file. A resubmission needs a new key.
CREATE OR REPLACE FUNCTION public.driver_documents_rejected_ref_790()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF NEW.status='pending' AND (TG_OP='INSERT' OR OLD.status IS DISTINCT FROM 'pending')
    AND EXISTS(SELECT 1 FROM public.driver_identity_rejections_790 r
      WHERE r.driver_id=NEW.driver_id AND r.file_url=NEW.file_url) THEN
  RAISE EXCEPTION 'DOCUMENT_REFERENCE_REJECTED' USING ERRCODE='23514',
    HINT='الصورة دي اترفضت قبل كده، ارفع صورة جديدة';
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.driver_documents_rejected_ref_790() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS driver_documents_rejected_ref_790 ON public.driver_documents;
CREATE TRIGGER driver_documents_rejected_ref_790
 BEFORE INSERT OR UPDATE OF status, file_url ON public.driver_documents
 FOR EACH ROW EXECUTE FUNCTION public.driver_documents_rejected_ref_790();

CREATE INDEX IF NOT EXISTS drivers_phone_key_790_idx ON public.drivers (public._driver_phone_key(phone));
CREATE INDEX IF NOT EXISTS drivers_national_id_790_idx ON public.drivers (national_id_number);

-- New or changed duplicates are refused. Existing duplicates are left alone
-- (the owner decides each one); the report below lists them.
CREATE OR REPLACE FUNCTION public.drivers_duplicate_guard_790()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE k text;
BEGIN
 k := public._driver_phone_key(NEW.phone);
 IF k IS NOT NULL AND (TG_OP='INSERT' OR k IS DISTINCT FROM public._driver_phone_key(OLD.phone)) THEN
  PERFORM pg_advisory_xact_lock(hashtext('drv790:phone:'||k));
  IF EXISTS(SELECT 1 FROM public.drivers o WHERE o.id<>NEW.id AND public._driver_phone_key(o.phone)=k) THEN
   RAISE EXCEPTION 'DUPLICATE_DRIVER_PHONE' USING ERRCODE='23505',
     HINT='رقم الموبايل ده مسجل بالفعل لكابتن تاني';
  END IF;
 END IF;
 IF NEW.national_id_number IS NOT NULL AND btrim(NEW.national_id_number)<>''
    AND (TG_OP='INSERT' OR NEW.national_id_number IS DISTINCT FROM OLD.national_id_number) THEN
  PERFORM pg_advisory_xact_lock(hashtext('drv790:nid:'||NEW.national_id_number));
  IF EXISTS(SELECT 1 FROM public.drivers o WHERE o.id<>NEW.id AND o.national_id_number=NEW.national_id_number) THEN
   RAISE EXCEPTION 'DUPLICATE_DRIVER_NATIONAL_ID' USING ERRCODE='23505',
     HINT='رقم البطاقة ده مسجل بالفعل لكابتن تاني';
  END IF;
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.drivers_duplicate_guard_790() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS drivers_duplicate_guard_790 ON public.drivers;
CREATE TRIGGER drivers_duplicate_guard_790
 BEFORE INSERT OR UPDATE OF phone, national_id_number ON public.drivers
 FOR EACH ROW EXECUTE FUNCTION public.drivers_duplicate_guard_790();

-- A driver cannot write the new decision fields, and cannot switch offers
-- back on while suspended for the missing ID. Admin RPCs run as the owner role.
CREATE OR REPLACE FUNCTION public.drivers_identity_guard_790()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF current_user IN ('authenticated','anon') THEN
  IF NEW.identity_grace_until IS DISTINCT FROM OLD.identity_grace_until
     OR NEW.identity_suspended_at IS DISTINCT FROM OLD.identity_suspended_at
     OR NEW.rereview_required_at IS DISTINCT FROM OLD.rereview_required_at
     OR NEW.rereview_reason IS DISTINCT FROM OLD.rereview_reason
     OR NEW.identity_suspension_offers_on IS DISTINCT FROM OLD.identity_suspension_offers_on THEN
   -- Client-role writes must come through the gated RPCs. Being an active admin
   -- is not enough: "Admins can update any driver" (358) only checks regional
   -- write scope, so a regional admin without DRIVER_VERIFY could otherwise
   -- suspend a captain's offers or clear a re-review straight on the row, with
   -- no permission check and no notice. A captain can never write these.
   IF NOT (public.is_admin() AND public._storage_doc_admin_scope(OLD.user_id,'DRIVER_VERIFY')) THEN
    RAISE EXCEPTION 'identity grace and re-review fields are managed by the admin RPCs' USING ERRCODE='42501';
   END IF;
  END IF;
 END IF;
 -- Every writer, including definer RPCs such as update_driver_capabilities.
 IF NEW.identity_suspended_at IS NOT NULL AND NEW.accepts_deliveries AND NOT OLD.accepts_deliveries THEN
  RAISE EXCEPTION 'IDENTITY_DOCUMENT_REQUIRED' USING HINT='ارفع صورة البطاقة وانتظر موافقة الإدارة عشان الطلبات ترجع';
 END IF;
 -- The captain's own latest choice wins: a write of his own that leaves offers off
 -- while suspended clears the saved pre-suspension value, so a later approval or a
 -- rollback cannot switch his offers back on.
 IF NEW.identity_suspended_at IS NOT NULL AND NOT NEW.accepts_deliveries
    AND current_setting('role',true) IN ('authenticated','anon')
    AND auth.uid() IS NOT NULL AND auth.uid()=NEW.user_id THEN
  NEW.identity_suspension_offers_on := false;
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.drivers_identity_guard_790() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS drivers_identity_guard_790 ON public.drivers;
CREATE TRIGGER drivers_identity_guard_790
 BEFORE UPDATE ON public.drivers
 FOR EACH ROW EXECUTE FUNCTION public.drivers_identity_guard_790();

-- Re-review: a verified captain who swaps a key document file, or changes the
-- plate or vehicle type, is flagged for the admin (cleared on approval).
-- Replacing the ID document goes further: verification is withdrawn
-- (is_verified false, verification_status pending), so dispatch stops until an
-- admin re-approves. Licence, registration, plate and vehicle type stay
-- flag-only because honest captains change those.
CREATE OR REPLACE FUNCTION public.driver_documents_rereview_790()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 -- A verified row that goes back to pending is a resubmission at the same key: it
 -- has to be reviewed again, and its object stays locked while it is pending.
 IF NEW.doc_type IN ('driving_license','vehicle_registration','identity')
    AND OLD.status='verified'
    AND (NEW.file_url IS DISTINCT FROM OLD.file_url OR NEW.status='pending') THEN
  IF NEW.doc_type='identity' THEN
   UPDATE public.drivers SET is_verified=false, verification_status='pending',
     rereview_required_at=now(), rereview_reason='identity file replaced after approval; verification withdrawn',
     updated_at=now()
    WHERE id=NEW.driver_id AND is_verified;
   IF FOUND THEN
    INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push)
    SELECT d.user_id,'صورة البطاقة اتغيرت','غيرت صورة البطاقة، فالحساب محتاج مراجعة من الإدارة من جديد. الطلبات الجديدة هتقف لحد ما البطاقة تتقبل.',
     'verification',jsonb_build_object('driver_id',d.id,'identity_replaced',true),'/driver/documents',true
     FROM public.drivers d WHERE d.id=NEW.driver_id;
   END IF;
  ELSE
   UPDATE public.drivers SET rereview_required_at=now(),
     rereview_reason=CASE WHEN NEW.file_url IS DISTINCT FROM OLD.file_url
       THEN NEW.doc_type||' file replaced after approval'
       ELSE NEW.doc_type||' resubmitted after approval' END
    WHERE id=NEW.driver_id AND is_verified;
  END IF;
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.driver_documents_rereview_790() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS driver_documents_rereview_790 ON public.driver_documents;
CREATE TRIGGER driver_documents_rereview_790
 AFTER UPDATE OF file_url, status ON public.driver_documents
 FOR EACH ROW EXECUTE FUNCTION public.driver_documents_rereview_790();

-- A replaced ID keeps the bucket its new file was validated in (upsert_driver_document
-- does not reset storage_bucket, so an adopted row would look for it in the wrong bucket).
CREATE OR REPLACE FUNCTION public.driver_documents_bucket_790()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF NEW.doc_type='identity' AND NEW.file_url IS DISTINCT FROM OLD.file_url
    AND NEW.storage_bucket IS NOT DISTINCT FROM OLD.storage_bucket AND NEW.storage_bucket<>'driver-documents'
    AND EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='driver-documents' AND o.name=NEW.file_url) THEN
  NEW.storage_bucket := 'driver-documents';
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.driver_documents_bucket_790() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS driver_documents_bucket_790 ON public.driver_documents;
CREATE TRIGGER driver_documents_bucket_790
 BEFORE UPDATE OF file_url ON public.driver_documents
 FOR EACH ROW EXECUTE FUNCTION public.driver_documents_bucket_790();

-- The bytes of an approved document cannot change under the same key: the
-- captain cannot UPDATE (upsert over) or DELETE (then re-insert) a storage
-- object that a verified licence, registration or ID row points to, nor one a
-- verified captain's pending resubmission still points at. A
-- replacement is a new key, a new row and a fresh verification. Restrictive, so
-- it holds whatever permissive policies exist. service_role bypasses RLS.
CREATE INDEX IF NOT EXISTS driver_documents_verified_obj_790_idx ON public.driver_documents (file_url) WHERE status='verified';
CREATE OR REPLACE FUNCTION public._driver_doc_object_locked_790(p_bucket text, p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT p_bucket IN ('driver-documents','identity-documents')
   AND EXISTS(SELECT 1 FROM public.driver_documents x JOIN public.drivers d ON d.id=x.driver_id
     WHERE x.file_url=p_name AND x.storage_bucket=p_bucket
       AND x.doc_type IN ('driving_license','vehicle_registration','identity')
       AND (x.status='verified' OR d.is_verified));
$function$;
REVOKE ALL ON FUNCTION public._driver_doc_object_locked_790(text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._driver_doc_object_locked_790(text,text) TO authenticated, service_role;
DROP POLICY IF EXISTS driver_doc_objects_no_update_790 ON storage.objects;
CREATE POLICY driver_doc_objects_no_update_790 ON storage.objects AS RESTRICTIVE FOR UPDATE TO authenticated
 USING (NOT public._driver_doc_object_locked_790(bucket_id,name))
 WITH CHECK (NOT public._driver_doc_object_locked_790(bucket_id,name));
DROP POLICY IF EXISTS driver_doc_objects_no_delete_790 ON storage.objects;
CREATE POLICY driver_doc_objects_no_delete_790 ON storage.objects AS RESTRICTIVE FOR DELETE TO authenticated
 USING (NOT public._driver_doc_object_locked_790(bucket_id,name));

-- The captain reviewer opens the ID photo he is deciding on: only the exact object
-- an identity row or an open work request points to, and only while he holds
-- DRIVER_VERIFY in that captain's scope. Nothing else in the bucket is opened.
--
-- Both document buckets, because an identity photo legitimately lives in either:
-- the app uploads to driver-documents (upsert_driver_document only accepts that
-- bucket, and driver_documents_bucket_790 keeps a replaced ID there), while the
-- older work-request photo sits in identity-documents. The rest of this file
-- already follows the row's own bucket - _driver_identity_on_file and
-- _driver_identity_verified_790 both join obj.bucket_id=doc.storage_bucket - and
-- a reviewer who cannot open the driver-documents photo cannot decide anything
-- about a captain onboarded today.
CREATE OR REPLACE FUNCTION public._driver_id_photo_review_790(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.driver_documents x JOIN public.drivers d ON d.id=x.driver_id
   WHERE x.doc_type='identity' AND x.storage_bucket IN ('identity-documents','driver-documents')
     AND x.file_url=p_name
     AND EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id=x.storage_bucket AND o.name=x.file_url)
     AND x.status IN ('pending','verified')
     AND public._storage_doc_admin_scope(d.user_id,'DRIVER_VERIFY'))
   OR EXISTS(SELECT 1 FROM public.work_requests w
   WHERE w.id_card_path=p_name AND w.status IN ('pending','approved')
     AND EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='identity-documents' AND o.name=w.id_card_path)
     AND public._storage_doc_admin_scope(w.user_id,'DRIVER_VERIFY'));
$function$;
REVOKE ALL ON FUNCTION public._driver_id_photo_review_790(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._driver_id_photo_review_790(text) TO authenticated, service_role;
DROP POLICY IF EXISTS driver_id_photo_review_790 ON storage.objects;
CREATE POLICY driver_id_photo_review_790 ON storage.objects AS PERMISSIVE FOR SELECT TO authenticated
 USING (bucket_id IN ('identity-documents','driver-documents') AND public._driver_id_photo_review_790(name));

CREATE OR REPLACE FUNCTION public.vehicles_rereview_790()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF TG_OP='UPDATE' AND (NEW.plate_number IS DISTINCT FROM OLD.plate_number OR NEW.category IS DISTINCT FROM OLD.category) THEN
  UPDATE public.drivers SET rereview_required_at=now(),
    rereview_reason='vehicle plate or type changed after approval'
   WHERE id=NEW.driver_id AND is_verified;
 ELSIF TG_OP='INSERT' THEN
  UPDATE public.drivers SET rereview_required_at=now(),
    rereview_reason='vehicle added after approval'
   WHERE id=NEW.driver_id AND is_verified;
 END IF;
 RETURN NEW;
END; $function$;
REVOKE ALL ON FUNCTION public.vehicles_rereview_790() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS vehicles_rereview_790 ON public.vehicles;
CREATE TRIGGER vehicles_rereview_790
 AFTER INSERT OR UPDATE OF plate_number, category ON public.vehicles
 FOR EACH ROW EXECUTE FUNCTION public.vehicles_rereview_790();

-- Identity document on file: a pending or verified, unexpired 'identity' row
-- whose file exists in its bucket, OR the national ID photo the captain
-- already gave in a work_requests application (identity-documents bucket,
-- request not rejected or cancelled). The original file is kept in place.
-- An ID photo the admin already rejected stays rejected, even while its work request is open.
CREATE OR REPLACE FUNCTION public._driver_wr_id_rejected_790(p_driver_id uuid, p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.driver_identity_rejections_790 r
   WHERE r.driver_id=p_driver_id AND r.file_url=p_path)
   OR EXISTS(SELECT 1 FROM public.driver_documents r WHERE r.driver_id=p_driver_id AND r.doc_type='identity'
     AND r.status='rejected' AND r.storage_bucket='identity-documents' AND r.file_url=p_path);
$function$;
REVOKE ALL ON FUNCTION public._driver_wr_id_rejected_790(uuid,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_identity_on_file(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.driver_documents doc
   JOIN storage.objects obj ON obj.bucket_id=doc.storage_bucket AND obj.name=doc.file_url
   WHERE doc.driver_id=p_driver_id AND doc.doc_type='identity'
   AND doc.status IN ('pending','verified')
   AND (doc.expires_at IS NULL OR doc.expires_at >= current_date))
  OR EXISTS(SELECT 1 FROM public.drivers d
   JOIN public.work_requests w ON w.user_id=d.user_id AND w.status IN ('pending','approved') AND w.id_card_path IS NOT NULL AND NOT public._driver_wr_id_rejected_790(d.id,w.id_card_path)
   JOIN storage.objects obj ON obj.bucket_id='identity-documents' AND obj.name=w.id_card_path
   WHERE d.id=p_driver_id);
$function$;
REVOKE ALL ON FUNCTION public._driver_identity_on_file(uuid) FROM PUBLIC, anon, authenticated;

-- An identity the admin has actually reviewed: a verified, unexpired row whose
-- file exists. Application approval needs this, not an upload in flight, so a
-- pending replacement cannot ride on the number recorded for the previous photo.
CREATE OR REPLACE FUNCTION public._driver_identity_verified_790(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT EXISTS(SELECT 1 FROM public.driver_documents doc
   JOIN storage.objects obj ON obj.bucket_id=doc.storage_bucket AND obj.name=doc.file_url
   WHERE doc.driver_id=p_driver_id AND doc.doc_type='identity'
   AND doc.status='verified'
   AND (doc.expires_at IS NULL OR doc.expires_at >= current_date));
$function$;
REVOKE ALL ON FUNCTION public._driver_identity_verified_790(uuid) FROM PUBLIC, anon, authenticated;

-- Record the work_requests ID as a driver document (by reference, original
-- stays in identity-documents). No-op when an identity row already exists.
CREATE OR REPLACE FUNCTION public._driver_adopt_work_request_id(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE pth text;
BEGIN
 IF EXISTS(SELECT 1 FROM public.driver_documents x WHERE x.driver_id=p_driver_id AND x.doc_type='identity'
   AND x.status IN ('pending','verified') AND (x.expires_at IS NULL OR x.expires_at >= current_date)
   AND EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id=x.storage_bucket AND o.name=x.file_url)) THEN
  RETURN false;
 END IF;
 SELECT w.id_card_path INTO pth FROM public.drivers d
   JOIN public.work_requests w ON w.user_id=d.user_id AND w.status IN ('pending','approved') AND w.id_card_path IS NOT NULL AND NOT public._driver_wr_id_rejected_790(d.id,w.id_card_path)
   JOIN storage.objects obj ON obj.bucket_id='identity-documents' AND obj.name=w.id_card_path
  WHERE d.id=p_driver_id ORDER BY w.created_at DESC LIMIT 1;
 IF pth IS NULL THEN RETURN false; END IF;
 INSERT INTO public.driver_documents(driver_id,doc_type,file_url,status,storage_bucket)
 VALUES(p_driver_id,'identity',pth,'pending','identity-documents');
 RETURN true;
END; $function$;
REVOKE ALL ON FUNCTION public._driver_adopt_work_request_id(uuid) FROM PUBLIC, anon, authenticated;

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
REVOKE ALL ON FUNCTION public.driver_missing_documents_790(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._driver_missing_docs_ar_790(p_missing text[])
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT array_to_string(ARRAY(SELECT CASE t WHEN 'driving_license' THEN 'رخصة القيادة'
     WHEN 'vehicle_registration' THEN 'رخصة المركبة' ELSE 'صورة البطاقة الشخصية' END
   FROM unnest(p_missing) WITH ORDINALITY u(t,i) ORDER BY i), ' و');
$function$;

-- Verified captains who do not hold all three documents, so none of them is
-- treated as passing the three-document rule just because he passed the old
-- two-document one. Read only. Admin with DRIVER_VERIFY in the captain's region.
CREATE OR REPLACE FUNCTION public.admin_driver_document_gaps_790()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 RETURN jsonb_build_object('success',true,'drivers',coalesce((
  SELECT jsonb_agg(jsonb_build_object('driver_id',d.id,'missing',to_jsonb(m.missing),
     'identity_grace_until',d.identity_grace_until,'identity_suspended_at',d.identity_suspended_at,
     'accepts_deliveries',d.accepts_deliveries) ORDER BY d.created_at)
   FROM public.drivers d CROSS JOIN LATERAL (SELECT public.driver_missing_documents_790(d.id) AS missing) m
  WHERE d.is_verified AND cardinality(m.missing)>0
    AND public._storage_doc_admin_scope(d.user_id,'DRIVER_VERIFY')),'[]'::jsonb));
END; $function$;
REVOKE ALL ON FUNCTION public.admin_driver_document_gaps_790() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_driver_document_gaps_790() TO authenticated;

CREATE OR REPLACE FUNCTION public.driver_approval_documents_ready(p_driver_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT cardinality(public.driver_missing_documents_790(p_driver_id))=0;
$function$;
REVOKE ALL ON FUNCTION public.driver_approval_documents_ready(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_approval_documents_ready(uuid) TO authenticated;

-- Shared admin gate: same scope check review_driver_application uses.
CREATE OR REPLACE FUNCTION public._driver_admin_gate_790(p_driver_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE d public.drivers%ROWTYPE;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RETURN 'FORBIDDEN'; END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id;
 IF NOT FOUND THEN RETURN 'DRIVER_NOT_FOUND'; END IF;
 IF NOT public._storage_doc_admin_scope(d.user_id,'DRIVER_VERIFY') THEN
  RETURN 'FORBIDDEN';
 END IF;
 RETURN NULL;
END; $function$;
REVOKE ALL ON FUNCTION public._driver_admin_gate_790(uuid) FROM PUBLIC, anon, authenticated;

-- Background check: a recorded decision. passed = checked and clean,
-- failed = checked and not clean, pending = in progress, not_started = never.
CREATE OR REPLACE FUNCTION public.admin_record_driver_background_check(p_driver_id uuid, p_status text, p_note text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE g text; d public.drivers%ROWTYPE;
BEGIN
 g := public._driver_admin_gate_790(p_driver_id);
 IF g IS NOT NULL THEN RETURN jsonb_build_object('success',false,'reason',g); END IF;
 IF p_status IS NULL OR p_status NOT IN ('pending','passed','failed') THEN
  RETURN jsonb_build_object('success',false,'reason','INVALID_STATUS');
 END IF;
 IF btrim(coalesce(p_note,''))='' THEN
  RETURN jsonb_build_object('success',false,'reason','NOTE_REQUIRED');
 END IF;
 SELECT * INTO d FROM public.drivers WHERE id=p_driver_id FOR UPDATE;
 UPDATE public.drivers SET background_check_status=p_status, updated_at=now() WHERE id=p_driver_id;
 INSERT INTO public.driver_background_checks_790(driver_id,status,note,decided_at,decided_by,updated_at)
 VALUES(p_driver_id,p_status,btrim(p_note),now(),auth.uid(),now())
 ON CONFLICT (driver_id) DO UPDATE SET status=excluded.status,note=excluded.note,
   decided_at=excluded.decided_at,decided_by=excluded.decided_by,updated_at=excluded.updated_at;
 RETURN jsonb_build_object('success',true,'status',p_status);
END; $function$;
REVOKE ALL ON FUNCTION public.admin_record_driver_background_check(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_record_driver_background_check(uuid,text,text) TO authenticated;

-- ID review: the admin reads the ID photo, types the 14-digit number, and
-- approves or rejects the identity document. Approval also lifts an
-- ID-grace suspension.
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

-- review_driver_application: body from 394, changes marked "790".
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

-- One call for the admin application screen: plate and registration photo
-- together, the ID, insurance expiry, background check, duplicates.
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
REVOKE ALL ON FUNCTION public.admin_driver_application_view(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_driver_application_view(uuid) TO authenticated;

-- Duplicate report for the owner. Lists, never suspends.
CREATE OR REPLACE FUNCTION public.admin_driver_duplicates_report()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
 IF auth.uid() IS NOT NULL AND NOT public._is_owner_uid(auth.uid()) THEN
  RETURN jsonb_build_object('success',false,'reason','FORBIDDEN');
 END IF;
 RETURN jsonb_build_object('success',true,'groups',COALESCE((
  SELECT jsonb_agg(jsonb_build_object('kind',s.kind,'key',s.k,'drivers',s.ds) ORDER BY s.kind,s.k)
  FROM (
   SELECT 'phone' AS kind, public._driver_phone_key(phone) AS k,
     jsonb_agg(jsonb_build_object('driver_id',id,'user_id',user_id,'name',full_name,'phone',phone,'is_verified',is_verified,
       'verification_status',verification_status,'created_at',created_at,'total_deliveries',total_deliveries,'earnings_balance',earnings_balance) ORDER BY created_at) AS ds
   FROM public.drivers WHERE public._driver_phone_key(phone) IS NOT NULL
   GROUP BY public._driver_phone_key(phone) HAVING count(*)>1
   UNION ALL
   SELECT 'national_id', national_id_number,
     jsonb_agg(jsonb_build_object('driver_id',id,'user_id',user_id,'name',full_name,'phone',phone,'is_verified',is_verified,
       'verification_status',verification_status,'created_at',created_at,'total_deliveries',total_deliveries,'earnings_balance',earnings_balance) ORDER BY created_at)
   FROM public.drivers WHERE national_id_number IS NOT NULL AND btrim(national_id_number)<>''
   GROUP BY national_id_number HAVING count(*)>1
  ) s),'[]'::jsonb));
END; $function$;
REVOKE ALL ON FUNCTION public.admin_driver_duplicates_report() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_driver_duplicates_report() TO authenticated;

-- Grace enforcement: after the deadline, a verified captain with no usable
-- ID stops getting new offers. Account and balance untouched.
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

SELECT cron.schedule('driver-identity-grace-790', '30 3 * * *', $cmd$SELECT public.enforce_driver_identity_grace()$cmd$);

-- Adopt the work_requests ID for every captain who already gave one, then give
-- the rest a one-time grace: 30 days, one notice.
DO $grace$
DECLARE r record;
BEGIN
 FOR r IN SELECT id FROM public.drivers LOOP
  PERFORM public._driver_adopt_work_request_id(r.id);
 END LOOP;
 FOR r IN SELECT id,user_id FROM public.drivers
   WHERE is_verified AND identity_grace_until IS NULL AND cardinality(public.driver_missing_documents_790(id))>0
 LOOP
  UPDATE public.drivers SET identity_grace_until=now()+interval '30 days' WHERE id=r.id;
  INSERT INTO public.notifications(user_id,title,body,type,data,deep_link,send_push,idempotency_key)
  SELECT r.user_id,'مطلوب: مستندات ناقصة في حسابك',
   'ناقص في حسابك: '||public._driver_missing_docs_ar_790(public.driver_missing_documents_790(r.id))||'. لازم ترفعهم من صفحة المستندات في تطبيق الكابتن خلال 30 يوم من النهارده (لحد '||to_char((now()+interval '30 days') AT TIME ZONE 'Africa/Cairo','YYYY-MM-DD')||'). بعد المهلة الطلبات الجديدة بتقف لحد ما المستندات تتقبل، وحسابك ورصيدك بيفضلوا زي ما هم.',
   'verification',jsonb_build_object('driver_id',r.id,'identity_grace',true),'/driver/documents',true,'driver_identity_grace_790:'||r.id
  WHERE NOT EXISTS(SELECT 1 FROM public.notifications WHERE idempotency_key='driver_identity_grace_790:'||r.id);
 END LOOP;
END $grace$;
