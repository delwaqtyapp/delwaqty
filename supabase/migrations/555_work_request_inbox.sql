-- 555: application inbox. A merchant application sat unseen: nothing
-- notified the owner, no badge counted it, and the review list was readable
-- by nobody but the owner. This migration:
--   * submit_work_request now also inserts a high-priority push notification
--     for every active owner the moment a request lands, deep-linked to
--     /admin/work-requests?id=<request id> (idempotent per request per owner).
--   * _can_review_applications(region_id): the single read gate for the
--     review queue - the owner, or an active admin with an EXPLICIT
--     admin_permission_grants row for MEMBER_MODERATE (request region NULL,
--     or the grant region NULL, or both regions equal). has_permission() is
--     deliberately NOT used: its default in-scope matrix contains
--     MEMBER_MODERATE, which would open review to any regional admin with no
--     grant at all. Until a grant row exists, only the owner reads the
--     queue. MEMBER_MODERATE is granted to NOBODY here; granting it later
--     via grant_admin_permission is the exact switch that opens review.
--     Region scoping is inert while work_requests.region_id is NULL (the
--     normal case for a pending application): a grant holder sees all
--     pending applications until region is filled at submit - regional
--     review is a later 536 step. Reviewing the uploaded documents also
--     needs MEMBER_VIEW_DOCUMENTS (the 405 storage gate, unchanged): grant
--     both when opening regional review. Decisions stay owner-only
--     (decide_work_request is untouched).
--   * list_work_requests, get_work_request_detail and
--     pending_work_request_counts read through that gate. The work_requests
--     SELECT policies are UNCHANGED (owner + own-row): direct table reads
--     stay closed to reviewers, who read only through these SECURITY
--     DEFINER RPCs, because the gate is executable by service_role alone.
--   * get_work_request_detail(id): every submitted field and every document
--     path (ID card, driving licence, trade licence, commercial register),
--     for reviewers and for the applicant viewing their own request.
--   * pending_work_request_counts(): pending counts grouped by account_type,
--     feeding the admin badges and the quick-actions urgent boxes.
--
-- Pre-image md5 of pg_get_functiondef on prod BEFORE this migration:
--   ef756c1dfe4643ecc3cba374d191d215  submit_work_request(text,text,text,text,text,text,text,text)
--   6f4fb860e4ba48f4158d9f54fd30aafb  list_work_requests(text)
-- The DO guard refuses to run against any other pre-image.

DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public.submit_work_request(text,text,text,text,text,text,text,text)'::regprocedure))
     <> 'ef756c1dfe4643ecc3cba374d191d215' THEN
    RAISE EXCEPTION '555 aborted: submit_work_request pre-image md5 mismatch - re-pin from prod before applying';
  END IF;
  IF md5(pg_get_functiondef('public.list_work_requests(text)'::regprocedure))
     <> '6f4fb860e4ba48f4158d9f54fd30aafb' THEN
    RAISE EXCEPTION '555 aborted: list_work_requests pre-image md5 mismatch - re-pin from prod before applying';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'work_requests'
       AND policyname = 'work_requests_select_owner'
  ) THEN
    RAISE EXCEPTION '555 aborted: work_requests_select_owner policy missing';
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public._can_review_applications(p_region_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT auth.uid() IS NOT NULL
     AND (public._is_owner_uid(auth.uid())
          OR EXISTS (
            SELECT 1
              FROM public.admin_permission_grants g
              JOIN public.admin_management m
                ON m.admin_id = g.admin_id AND m.is_active
             WHERE g.admin_id = auth.uid()
               AND g.permission = 'MEMBER_MODERATE'
               AND (p_region_id IS NULL
                    OR g.region_id IS NULL
                    OR g.region_id = p_region_id)
          ));
$f$;
REVOKE ALL ON FUNCTION public._can_review_applications(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._can_review_applications(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.submit_work_request(p_account_type text, p_service text, p_display_name text, p_id_card_path text DEFAULT NULL::text, p_driving_license_path text DEFAULT NULL::text, p_trade_license_path text DEFAULT NULL::text, p_commercial_register_path text DEFAULT NULL::text, p_contact_phone text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_u record;
  v_phone text;
  v_id uuid;
  v_name text := btrim(coalesce(p_display_name, ''));
  v_service text := btrim(coalesce(p_service, ''));
  -- 555: owner inbox notification.
  v_owner uuid;
  v_type_label text := CASE p_account_type
    WHEN 'merchant' THEN 'تاجر'
    WHEN 'provider' THEN 'مقدم خدمة'
    WHEN 'driver' THEN 'كابتن توصيل'
    ELSE p_account_type END;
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
     ('restaurant','cafe','bakery','sweets','grocery','supermarket','fashion','electronics','advertising','general') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  ELSIF p_account_type = 'provider' AND v_service NOT IN
     ('plumbing','electrical','cleaning','handyman','carpentry','ac_maintenance','painting',
      'pest_control','appliance_repair','doctor','clinic','home_services','other') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  ELSIF p_account_type = 'driver' AND v_service NOT IN ('motorcycle','tuk_tuk','tricycle','car') THEN
    RAISE EXCEPTION 'INVALID_SERVICE';
  END IF;
  -- required documents come from document_requirements (flip a row to change a rule)
  IF public._doc_required_now(p_account_type, 'id_card')
     AND (NOT public._work_request_path_ok(p_id_card_path, v_uid)
          OR NOT public._work_request_file_exists(p_id_card_path)) THEN
    RAISE EXCEPTION 'ID_CARD_REQUIRED';
  END IF;
  IF (public._doc_required_now(p_account_type, 'driving_license') AND p_driving_license_path IS NULL)
     OR (public._doc_required_now(p_account_type, 'trade_license') AND p_trade_license_path IS NULL)
     OR (public._doc_required_now(p_account_type, 'commercial_register') AND p_commercial_register_path IS NULL) THEN
    RAISE EXCEPTION 'DOCUMENT_REQUIRED';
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
  -- 555: tell every active owner the moment an application arrives, with a
  -- push and a deep link straight into that request's detail sheet.
  FOR v_owner IN
    SELECT u.id FROM public.users u
     WHERE u.role = 'owner' AND u.account_status = 'active'
  LOOP
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
    VALUES (v_owner, 'طلب "اعمل معنا" جديد',
            'وصل طلب جديد من ' || v_name || ' (' || v_type_label || ') ومحتاج مراجعتك.',
            'account',
            jsonb_build_object('work_request_id', v_id, 'account_type', p_account_type, 'status', 'pending'),
            '/admin/work-requests?id=' || v_id::text,
            'work-request-new-' || v_id::text || '-' || v_owner::text,
            v_uid, 'high', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END LOOP;
  PERFORM public.write_audit('WORK_REQUEST_SUBMITTED', 'work_requests', v_id::text,
    jsonb_build_object('account_type', p_account_type, 'service', v_service));
  RETURN v_id;
END
$function$;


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
     AND auth.uid() IS NOT NULL AND public._can_review_applications(r.region_id)
   ORDER BY r.created_at DESC
   LIMIT 200;
$f$;


CREATE OR REPLACE FUNCTION public.get_work_request_detail(p_id uuid)
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, phone text,
               account_type text, service text, display_name text, contact_phone text,
               id_card_path text, driving_license_path text, trade_license_path text,
               commercial_register_path text, region_id uuid, status text,
               rejection_reason text, decided_by uuid, decided_at timestamp with time zone,
               created_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, u.phone, r.account_type, r.service,
         r.display_name, r.contact_phone, r.id_card_path, r.driving_license_path,
         r.trade_license_path, r.commercial_register_path, r.region_id, r.status,
         r.rejection_reason, r.decided_by, r.decided_at, r.created_at, r.updated_at
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE r.id = p_id
     AND auth.uid() IS NOT NULL
     AND (r.user_id = auth.uid() OR public._can_review_applications(r.region_id));
$f$;
REVOKE ALL ON FUNCTION public.get_work_request_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_work_request_detail(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.pending_work_request_counts()
 RETURNS TABLE(account_type text, pending bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.account_type, count(*)
    FROM public.work_requests r
   WHERE r.status = 'pending'
     AND auth.uid() IS NOT NULL
     AND public._can_review_applications(r.region_id)
   GROUP BY r.account_type;
$f$;
REVOKE ALL ON FUNCTION public.pending_work_request_counts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pending_work_request_counts() TO authenticated, service_role;

