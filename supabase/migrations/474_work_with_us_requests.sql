-- 474: "اعمل معنا" (work with us). Every account starts as a customer. From the
-- customer profile a member asks to become a merchant, a service provider or a
-- delivery captain; an admin approves or rejects; approval provisions the
-- role and the existing app-invitation triggers send the "download your app"
-- notification. NEW objects only, no existing function or policy is replaced.
--   * public.work_requests            one row per request, no direct client writes
--   * submit_work_request(...)        customer only, validated, rate limited
--   * cancel_work_request(uuid)       owner cancels a pending request
--   * list_work_requests(text)        OWNER-only for now (same as decide)
--   * decide_work_request(uuid,text,text)   OWNER-only approve/reject, provisions on approve
-- Documents: the national ID photo is REQUIRED for driver and merchant requests
-- (the platform must know who handles money and orders). Driving licence, trade
-- licence and commercial register are OPTIONAL. All files live in the existing
-- private identity-documents bucket under <uid>/..., whose owner/admin-scope
-- policies already cover them; requests store only the storage path.
-- Provider requests need no documents.
-- Eligibility for the app invitation is untouched: it still needs the real
-- merchants / drivers / service_providers row, which only approval creates.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- Pre-image pin (prod, 2026-11-28): _provision_business_target (438 version) md5
--    dca21b5c4058f0922a35b426308b2312. Providers are provisioned through it.
DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public._provision_business_target(uuid,text,text)'::regprocedure))
       <> 'dca21b5c4058f0922a35b426308b2312' THEN
    RAISE EXCEPTION '474 precondition failed: _provision_business_target changed since review';
  END IF;
  IF to_regclass('public.work_requests') IS NOT NULL THEN
    RAISE EXCEPTION '474 precondition failed: work_requests already exists';
  END IF;
  IF to_regclass('public.users') IS NULL OR to_regclass('public.merchants') IS NULL
     OR to_regclass('public.drivers') IS NULL OR to_regclass('public.service_providers') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL
     OR to_regprocedure('public._is_owner_uid(uuid)') IS NULL
     OR to_regprocedure('public.has_permission(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public._ops_scope_region(uuid)') IS NULL
     OR to_regprocedure('public._provision_business_target(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '474 precondition failed: required objects missing';
  END IF;
END
$a0$;

CREATE TABLE public.work_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  account_type text NOT NULL CHECK (account_type IN ('merchant', 'provider', 'driver')),
  service text NOT NULL CHECK (char_length(service) BETWEEN 2 AND 40),
  display_name text NOT NULL CHECK (char_length(btrim(display_name)) BETWEEN 2 AND 80),
  contact_phone text CHECK (contact_phone IS NULL OR contact_phone ~ '^\+201[0-9]{9}$'),
  id_card_path text,
  driving_license_path text,
  trade_license_path text,
  commercial_register_path text,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
  rejection_reason text,
  decided_by uuid,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  -- national ID photo is mandatory for the two roles that handle money and orders
  CONSTRAINT work_requests_id_card_required
    CHECK (account_type = 'provider' OR id_card_path IS NOT NULL),
  CONSTRAINT work_requests_reject_reason
    CHECK (status <> 'rejected' OR btrim(coalesce(rejection_reason, '')) <> '')
);
CREATE UNIQUE INDEX work_requests_one_pending_per_user
  ON public.work_requests (user_id) WHERE status = 'pending';
CREATE INDEX work_requests_status_created ON public.work_requests (status, created_at DESC);

ALTER TABLE public.work_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.work_requests FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.work_requests TO authenticated;
GRANT ALL ON TABLE public.work_requests TO service_role;

CREATE POLICY work_requests_select_own ON public.work_requests
  FOR SELECT TO authenticated USING (user_id = auth.uid());
-- Owner-only for now, matching decide_work_request (widen both together later).
CREATE POLICY work_requests_select_owner ON public.work_requests
  FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL AND public._is_owner_uid(auth.uid()));

-- Storage paths must sit in the caller's own folder of identity-documents.
CREATE OR REPLACE FUNCTION public._work_request_path_ok(p_path text, p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT p_path IS NOT NULL
     AND char_length(p_path) BETWEEN 38 AND 300
     AND left(p_path, 37) = p_uid::text || '/'
     AND position('..' IN p_path) = 0
     AND p_path !~ '[[:cntrl:]\\]';
$f$;
REVOKE ALL ON FUNCTION public._work_request_path_ok(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._work_request_path_ok(text, uuid) TO service_role;

-- The file must really exist in the private identity-documents bucket.
CREATE OR REPLACE FUNCTION public._work_request_file_exists(p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'storage', 'pg_temp'
AS $f$
  SELECT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'identity-documents' AND name = p_path);
$f$;
REVOKE ALL ON FUNCTION public._work_request_file_exists(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._work_request_file_exists(text) TO service_role;

CREATE OR REPLACE FUNCTION public.submit_work_request(
  p_account_type text,
  p_service text,
  p_display_name text,
  p_id_card_path text DEFAULT NULL,
  p_driving_license_path text DEFAULT NULL,
  p_trade_license_path text DEFAULT NULL,
  p_commercial_register_path text DEFAULT NULL,
  p_contact_phone text DEFAULT NULL)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  v_uid uuid := auth.uid();
  v_u record;
  v_phone text;
  v_id uuid;
  v_name text := btrim(coalesce(p_display_name, ''));
  v_service text := btrim(coalesce(p_service, ''));
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  SELECT role, user_type, account_status, status, anonymized_at, phone, contact_phone
    INTO v_u FROM public.users WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
  IF v_u.role <> 'customer' OR v_u.user_type <> 'customer'
     OR v_u.account_status <> 'active' OR v_u.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'NOT_ELIGIBLE: only active customer accounts can send a work request';
  END IF;
  IF p_account_type NOT IN ('merchant', 'provider', 'driver') THEN
    RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE';
  END IF;
  IF char_length(v_name) < 2 OR char_length(v_name) > 80 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;
  IF p_account_type = 'merchant' AND v_service NOT IN
     ('restaurant','cafe','bakery','sweets','grocery','supermarket','fashion','electronics','general') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  ELSIF p_account_type = 'provider' AND v_service NOT IN
     ('plumbing','electrical','cleaning','handyman','carpentry','ac_maintenance','painting',
      'pest_control','appliance_repair','doctor','clinic','home_services','other') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  ELSIF p_account_type = 'driver' AND v_service NOT IN ('motorcycle','tuk_tuk','tricycle','car') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  END IF;
  -- national ID photo: mandatory for driver and merchant, and it must exist in storage
  IF p_account_type IN ('driver', 'merchant')
     AND (NOT public._work_request_path_ok(p_id_card_path, v_uid)
          OR NOT public._work_request_file_exists(p_id_card_path)) THEN
    RAISE EXCEPTION 'ID_CARD_REQUIRED';
  END IF;
  IF p_id_card_path IS NOT NULL AND (NOT public._work_request_path_ok(p_id_card_path, v_uid)
                                     OR NOT public._work_request_file_exists(p_id_card_path)) THEN
    RAISE EXCEPTION 'INVALID_DOCUMENT_PATH';
  END IF;
  -- optional documents: when present they must be in the caller's folder and exist
  IF (p_driving_license_path IS NOT NULL AND NOT (public._work_request_path_ok(p_driving_license_path, v_uid) AND public._work_request_file_exists(p_driving_license_path)))
     OR (p_trade_license_path IS NOT NULL AND NOT (public._work_request_path_ok(p_trade_license_path, v_uid) AND public._work_request_file_exists(p_trade_license_path)))
     OR (p_commercial_register_path IS NOT NULL AND NOT (public._work_request_path_ok(p_commercial_register_path, v_uid) AND public._work_request_file_exists(p_commercial_register_path))) THEN
    RAISE EXCEPTION 'INVALID_DOCUMENT_PATH';
  END IF;
  v_phone := NULLIF(public._normalize_egypt_phone(coalesce(p_contact_phone, v_u.contact_phone, v_u.phone, '')), '');
  IF v_phone IS NOT NULL AND v_phone !~ '^\+201[0-9]{9}$' THEN v_phone := NULL; END IF;
  -- at most 5 requests per day
  IF (SELECT count(*) FROM public.work_requests
       WHERE user_id = v_uid AND created_at > now() - interval '24 hours') >= 5 THEN
    RAISE EXCEPTION 'RATE_LIMITED';
  END IF;
  IF EXISTS (SELECT 1 FROM public.work_requests WHERE user_id = v_uid AND status = 'pending') THEN
    RAISE EXCEPTION 'REQUEST_ALREADY_PENDING';
  END IF;
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, contact_phone,
         id_card_path, driving_license_path, trade_license_path, commercial_register_path)
  VALUES (v_uid, p_account_type, v_service, v_name, v_phone,
          p_id_card_path, p_driving_license_path, p_trade_license_path, p_commercial_register_path)
  RETURNING id INTO v_id;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (v_uid, 'وصل طلبك', 'استلمنا طلب "اعمل معنا" وهنراجعه، وهيوصلك إشعار أول ما الإدارة تقرر.',
          'account', jsonb_build_object('work_request_id', v_id, 'status', 'pending'),
          '/profile', 'work-request-submitted-' || v_id, 'customer', false);
  PERFORM public.write_audit('WORK_REQUEST_SUBMITTED', 'work_requests', v_id::text,
    jsonb_build_object('account_type', p_account_type, 'service', v_service));
  RETURN v_id;
END
$f$;

CREATE OR REPLACE FUNCTION public.cancel_work_request(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  UPDATE public.work_requests SET status = 'cancelled', updated_at = now()
   WHERE id = p_id AND user_id = v_uid AND status = 'pending';
  IF NOT FOUND THEN RAISE EXCEPTION 'REQUEST_NOT_PENDING'; END IF;
END
$f$;

CREATE OR REPLACE FUNCTION public.list_work_requests(p_status text DEFAULT 'pending')
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, account_type text, service text,
               display_name text, contact_phone text, has_id_card boolean, has_driving_license boolean,
               has_trade_license boolean, has_commercial_register boolean, id_card_path text,
               status text, rejection_reason text, created_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, r.account_type, r.service, r.display_name,
         r.contact_phone, r.id_card_path IS NOT NULL, r.driving_license_path IS NOT NULL,
         r.trade_license_path IS NOT NULL, r.commercial_register_path IS NOT NULL,
         r.id_card_path, r.status, r.rejection_reason, r.created_at
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
     AND auth.uid() IS NOT NULL AND public._is_owner_uid(auth.uid())
   ORDER BY r.created_at DESC
   LIMIT 200;
$f$;

CREATE OR REPLACE FUNCTION public.decide_work_request(p_id uuid, p_decision text, p_reason text DEFAULT NULL)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE
  r public.work_requests%ROWTYPE;
  u public.users%ROWTYPE;
  v_role text;
  v_prov jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN RAISE EXCEPTION 'Invalid decision'; END IF;
  IF p_decision = 'reject' AND btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;
  SELECT * INTO r FROM public.work_requests WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Request not found'; END IF;
  -- Decisions are owner-only for now (no regional MEMBER_MODERATE promotion).
  -- Widening later is one line here; list_work_requests keeps the wider scope.
  IF NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF r.status <> 'pending' THEN RAISE EXCEPTION 'Request already decided'; END IF;

  IF p_decision = 'reject' THEN
    UPDATE public.work_requests
       SET status = 'rejected', rejection_reason = btrim(p_reason),
           decided_by = auth.uid(), decided_at = now(), updated_at = now()
     WHERE id = r.id;
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
    VALUES (r.user_id, 'تعذر قبول طلبك', btrim(p_reason), 'account',
            jsonb_build_object('work_request_id', r.id, 'status', 'rejected'),
            '/profile', 'work-request-decided-' || r.id, 'customer', true);
    PERFORM public.write_audit('WORK_REQUEST_REJECTED', 'work_requests', r.id::text,
      jsonb_build_object('account_type', r.account_type, 'reason', p_reason));
    RETURN;
  END IF;

  SELECT * INTO u FROM public.users WHERE id = r.user_id FOR UPDATE;
  IF NOT FOUND OR u.account_status <> 'active' OR u.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'Member is not active';
  END IF;
  IF u.role <> 'customer' THEN RAISE EXCEPTION 'Member is no longer a customer'; END IF;
  v_role := r.account_type;

  UPDATE public.users
     SET role = v_role, user_type = v_role, verification_status = 'approved',
         id_card_url = coalesce(r.id_card_path, id_card_url),
         driving_license_url = coalesce(r.driving_license_path, driving_license_url),
         trade_license_url = coalesce(r.trade_license_path, trade_license_url),
         updated_at = now()
   WHERE id = r.user_id;

  IF v_role = 'driver' THEN
    IF NOT EXISTS (SELECT 1 FROM public.drivers WHERE user_id = r.user_id) THEN
      INSERT INTO public.drivers(user_id, full_name, phone, vehicle_type, is_verified,
                                 verification_status, is_active, status)
      VALUES (r.user_id, r.display_name, coalesce(r.contact_phone, u.phone), r.service, true,
              'verified', true, 'offline');
    END IF;
  ELSIF v_role = 'merchant' THEN
    -- Direct insert on purpose: merchants must never go through the category
    -- router of _provision_business_target (names like 'other' route to providers).
    IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = r.user_id) THEN
      INSERT INTO public.merchants(owner_user_id, name, email, phone, type, status, is_open,
                                   delivery_fee, min_order, delivery_time_min, rating)
      VALUES (r.user_id, r.display_name, coalesce(u.email, ''), coalesce(r.contact_phone, u.phone),
              r.service, 'active', true, 15, 0, 30, 5.0);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = r.user_id) THEN
      RAISE EXCEPTION 'Provisioning failed';
    END IF;
  ELSE
    -- providers use the same provisioning as the admin approval path: canonical
    -- category spelling (service_categories.type), rating 5.0, available.
    v_prov := public._provision_business_target(r.user_id, r.service, r.display_name);
    IF v_prov->>'service_provider_id' IS NULL THEN
      RAISE EXCEPTION 'Provisioning failed';
    END IF;
  END IF;

  UPDATE public.work_requests
     SET status = 'approved', decided_by = auth.uid(), decided_at = now(), updated_at = now()
   WHERE id = r.id;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (r.user_id, 'تم قبول طلبك', 'مبروك! اتقبل طلبك. حمّل التطبيق المناسب وسجّل دخولك بنفس الحساب.',
          'account', jsonb_build_object('work_request_id', r.id, 'status', 'approved', 'account_type', v_role),
          '/profile/app-invitations', 'work-request-decided-' || r.id, 'customer', true);
  PERFORM public.write_audit('WORK_REQUEST_APPROVED', 'work_requests', r.id::text,
    jsonb_build_object('account_type', v_role, 'service', r.service));
END
$f$;

REVOKE ALL ON FUNCTION public.submit_work_request(text,text,text,text,text,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.cancel_work_request(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.list_work_requests(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.decide_work_request(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_work_request(text,text,text,text,text,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.cancel_work_request(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.list_work_requests(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.decide_work_request(uuid,text,text) TO authenticated, service_role;
