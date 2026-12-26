-- 1432: "اعمل معنا" asks the applicant why they want to work with us.
--
-- The owner's sentence for the fourth option is that the applicant states why
-- they want to work with us, and until now work_requests had no column to hold
-- that answer: submit_area_admin_request took display_name, id_card_path,
-- region_id, terms_version and contact_phone only. A form that asked for the
-- reason and dropped it would answer half of what he asked for.
--
--   * work_requests.why_text           free text, at most 1000 characters
--   * submit_area_admin_request(..., p_why)  refuses an empty answer
--   * the area_admin row must carry it (NOT VALID: rows written before this
--     migration are not rewritten, and there is no honest way to invent them)
--
-- The parameter is appended after p_contact_phone so every positional caller
-- keeps its meaning; the client passes it by name. Dropping the old five-argument
-- function first is deliberate: CREATE OR REPLACE with a new parameter would
-- leave both signatures callable and the old one would still insert a row with
-- no reason.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- ---------------------------------------------------------------- column
ALTER TABLE public.work_requests ADD COLUMN IF NOT EXISTS why_text text;

ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_why_text_length;
ALTER TABLE public.work_requests ADD CONSTRAINT work_requests_why_text_length
  CHECK (why_text IS NULL OR char_length(btrim(why_text)) BETWEEN 2 AND 1000);

-- Existing area_admin rows predate the question, so this one is NOT VALID:
-- it governs every new write and leaves the rows already decided alone.
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_area_admin_why;
ALTER TABLE public.work_requests ADD CONSTRAINT work_requests_area_admin_why
  CHECK (account_type <> 'area_admin' OR (why_text IS NOT NULL AND btrim(why_text) <> ''))
  NOT VALID;

-- ---------------------------------------------------------------- submit
DROP FUNCTION IF EXISTS public.submit_area_admin_request(text, text, uuid, text, text);

CREATE OR REPLACE FUNCTION public.submit_area_admin_request(
  p_display_name text, p_id_card_path text, p_region_id uuid, p_terms_version text,
  p_contact_phone text DEFAULT NULL, p_why text DEFAULT NULL)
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
  v_terms text := btrim(coalesce(p_terms_version, ''));
  v_why text := btrim(coalesce(p_why, ''));
  v_active integer;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  SELECT role, user_type, account_status, anonymized_at, phone, contact_phone
    INTO v_u FROM public.users WHERE id = v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
  IF v_u.role <> 'customer' OR v_u.user_type <> 'customer'
     OR v_u.account_status <> 'active' OR v_u.anonymized_at IS NOT NULL THEN
    RAISE EXCEPTION 'NOT_ELIGIBLE: only active customer accounts can send a work request';
  END IF;
  IF char_length(v_name) < 2 OR char_length(v_name) > 80 THEN
    RAISE EXCEPTION 'INVALID_NAME';
  END IF;
  -- The reason is his requirement for this role, not an optional note.
  IF char_length(v_why) < 2 THEN
    RAISE EXCEPTION 'WHY_REQUIRED';
  END IF;
  IF char_length(v_why) > 1000 THEN
    RAISE EXCEPTION 'WHY_TOO_LONG';
  END IF;
  IF NOT (public._work_request_path_ok(p_id_card_path, v_uid)
          AND public._work_request_file_exists(p_id_card_path)) THEN
    RAISE EXCEPTION 'ID_CARD_REQUIRED';
  END IF;
  IF p_region_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.regions g
        WHERE g.id = p_region_id AND g.is_active
          AND g.type IN ('village','city','area','markaz','district','new_city')) THEN
    RAISE EXCEPTION 'INVALID_REGION';
  END IF;
  -- The accepted version must be the active one when terms are published.
  SELECT version INTO v_active FROM public.area_admin_terms WHERE active;
  IF v_terms = '' OR char_length(v_terms) > 40
     OR (v_active IS NOT NULL AND v_terms <> v_active::text) THEN
    RAISE EXCEPTION 'TERMS_REQUIRED';
  END IF;
  v_phone := NULLIF(public._normalize_egypt_phone(coalesce(p_contact_phone, v_u.contact_phone, v_u.phone, '')), '');
  IF v_phone IS NOT NULL AND v_phone !~ '^\+201[0-9]{9}$' THEN v_phone := NULL; END IF;
  IF (SELECT count(*) FROM public.work_requests
       WHERE user_id = v_uid AND created_at > now() - interval '24 hours') >= 5 THEN
    RAISE EXCEPTION 'RATE_LIMITED';
  END IF;
  IF EXISTS (SELECT 1 FROM public.work_requests WHERE user_id = v_uid AND status = 'pending') THEN
    RAISE EXCEPTION 'REQUEST_ALREADY_PENDING';
  END IF;
  IF EXISTS (SELECT 1 FROM public.area_admin_profiles WHERE user_id = v_uid AND is_active) THEN
    RAISE EXCEPTION 'ALREADY_AREA_ADMIN';
  END IF;
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, contact_phone,
         id_card_path, region_id, terms_version, terms_accepted_at, why_text)
  VALUES (v_uid, 'area_admin', 'area_admin', v_name, v_phone,
          p_id_card_path, p_region_id, v_terms, now(), v_why)
  RETURNING id INTO v_id;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (v_uid, 'وصل طلبك', 'استلمنا طلب "اعمل معنا" وهنراجعه، وهيوصلك إشعار أول ما الإدارة تقرر.',
          'account', jsonb_build_object('work_request_id', v_id, 'status', 'pending'),
          '/profile', 'work-request-submitted-' || v_id, 'customer', false);
  PERFORM public.write_audit('WORK_REQUEST_SUBMITTED', 'work_requests', v_id::text,
    jsonb_build_object('account_type', 'area_admin', 'region_id', p_region_id, 'terms_version', v_terms));
  RETURN v_id;
END
$function$;

-- Same exposure as 525: signed-in customers call it, nobody else.
REVOKE ALL ON FUNCTION public.submit_area_admin_request(text, text, uuid, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_area_admin_request(text, text, uuid, text, text, text)
  TO authenticated;

-- ---------------------------------------------------------------- postcheck
DO $post$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'work_requests' AND column_name = 'why_text') THEN
    RAISE EXCEPTION '1432 postcheck: work_requests.why_text is missing';
  END IF;
  IF to_regprocedure('public.submit_area_admin_request(text, text, uuid, text, text, text)') IS NULL THEN
    RAISE EXCEPTION '1432 postcheck: submit_area_admin_request does not take the reason';
  END IF;
  IF to_regprocedure('public.submit_area_admin_request(text, text, uuid, text, text)') IS NOT NULL THEN
    RAISE EXCEPTION '1432 postcheck: the five-argument submit_area_admin_request is still callable';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conname = 'work_requests_area_admin_why' AND conrelid = 'public.work_requests'::regclass) THEN
    RAISE EXCEPTION '1432 postcheck: the area_admin reason constraint is missing';
  END IF;
END
$post$;

-- ---------------------------------------------------------------- the reader
-- The reason is asked for the office, so the office has to be able to read it.
-- Both inbox functions gain why_text as their last column; the return type
-- changes, so each is dropped and recreated with its body unchanged and its
-- grants restored in the same statement block.
DROP FUNCTION IF EXISTS public.list_work_requests(text);
CREATE OR REPLACE FUNCTION public.list_work_requests(p_status text DEFAULT 'pending')
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, account_type text, service text,
               display_name text, contact_phone text, has_id_card boolean, has_driving_license boolean,
               has_trade_license boolean, has_commercial_register boolean, id_card_path text,
               status text, rejection_reason text, created_at timestamptz, why_text text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, r.account_type, r.service, r.display_name,
         r.contact_phone, r.id_card_path IS NOT NULL, r.driving_license_path IS NOT NULL,
         r.trade_license_path IS NOT NULL, r.commercial_register_path IS NOT NULL,
         r.id_card_path, r.status, r.rejection_reason, r.created_at, r.why_text
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
     AND auth.uid() IS NOT NULL AND public._can_review_applications(r.region_id)
   ORDER BY r.created_at DESC
   LIMIT 200;
$f$;
REVOKE ALL ON FUNCTION public.list_work_requests(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_work_requests(text) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.get_work_request_detail(uuid);
CREATE OR REPLACE FUNCTION public.get_work_request_detail(p_id uuid)
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, phone text,
               account_type text, service text, display_name text, contact_phone text,
               id_card_path text, driving_license_path text, trade_license_path text,
               commercial_register_path text, region_id uuid, status text,
               rejection_reason text, decided_by uuid, decided_at timestamp with time zone,
               created_at timestamp with time zone, updated_at timestamp with time zone,
               why_text text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, u.phone, r.account_type, r.service,
         r.display_name, r.contact_phone, r.id_card_path, r.driving_license_path,
         r.trade_license_path, r.commercial_register_path, r.region_id, r.status,
         r.rejection_reason, r.decided_by, r.decided_at, r.created_at, r.updated_at,
         r.why_text
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE r.id = p_id
     AND auth.uid() IS NOT NULL
     AND (r.user_id = auth.uid() OR public._can_review_applications(r.region_id));
$f$;
REVOKE ALL ON FUNCTION public.get_work_request_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_work_request_detail(uuid) TO authenticated, service_role;

-- Resolved through regprocedure, which matches on argument TYPES: identity
-- arguments carry parameter names ('p_status text') and omit defaults, so a
-- predicate against the bare type string never matches - it failed closed on
-- the from-scratch chain job, refusing a function that was in fact correct.
DO $post2$
DECLARE
  v_result text;
BEGIN
  v_result := pg_get_function_result('public.list_work_requests(text)'::regprocedure);
  IF position('why_text' in v_result) = 0 THEN
    RAISE EXCEPTION '1432 postcheck: list_work_requests does not return why_text (result: %)', v_result;
  END IF;
  v_result := pg_get_function_result('public.get_work_request_detail(uuid)'::regprocedure);
  IF position('why_text' in v_result) = 0 THEN
    RAISE EXCEPTION '1432 postcheck: get_work_request_detail does not return why_text (result: %)', v_result;
  END IF;
END
$post2$;
