-- 477: verified badge ("موثق") is separate from "allowed to operate".
-- Operating gates (drivers.is_verified, users.verification_status, provider
-- is_verified for the app invitation) are UNCHANGED, so approved captains,
-- merchants and providers keep working. The badge is a new flag that only the
-- owner, or an admin the owner gave VERIFICATION_GRANT, can set, and only when
-- the required documents are on file and the account review is approved.
--   * users.verified_badge (+ by/at), writable only through set_verified_badge
--   * VERIFICATION_GRANT permission: explicit grant only, assignable by the owner only
--   * document_requirements: per account type and document, flip a row (or set
--     enforce_from for a grace date) to require it later, no rewrite
--   * submit_work_request reads document_requirements instead of hardcoding
--   * the provider listing view shows the badge in its is_verified column
-- Existing accounts start WITHOUT the badge (owner decision 2026-11-29).
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- Pre-image pins (prod, 2026-11-29)
DO $a0$
BEGIN
  IF md5(pg_get_functiondef('public._valid_permission(text)'::regprocedure)) <> 'a1d98d2a78df6a6bd96580200ab438a2' THEN
    RAISE EXCEPTION '477 precondition failed: _valid_permission changed since review';
  END IF;
  IF md5(pg_get_functiondef('public.submit_work_request(text,text,text,text,text,text,text,text)'::regprocedure)) <> 'a4ddd4859caa3b32bd157f44cda49766' THEN
    RAISE EXCEPTION '477 precondition failed: submit_work_request changed since review';
  END IF;
  IF md5(pg_get_viewdef('public.service_providers_with_effective_pricing'::regclass)) <> '2909115bcb5f8eae1f5510a24a0eee21' THEN
    RAISE EXCEPTION '477 precondition failed: service_providers_with_effective_pricing changed since review';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='users' AND column_name='verified_badge')
     OR to_regclass('public.document_requirements') IS NOT NULL THEN
    RAISE EXCEPTION '477 precondition failed: objects already exist';
  END IF;
  IF to_regprocedure('public._is_owner_uid(uuid)') IS NULL OR to_regprocedure('public._is_active_admin_uid(uuid)') IS NULL
     OR to_regprocedure('public.write_audit(text,text,text,jsonb)') IS NULL OR to_regclass('public.admin_permission_grants') IS NULL THEN
    RAISE EXCEPTION '477 precondition failed: required objects missing';
  END IF;
END
$a0$;

-- 1. badge columns
ALTER TABLE public.users
  ADD COLUMN verified_badge boolean NOT NULL DEFAULT false,
  ADD COLUMN verified_badge_by uuid,
  ADD COLUMN verified_badge_at timestamptz;

CREATE OR REPLACE FUNCTION public.users_guard_verified_badge()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF TG_OP = 'INSERT' THEN
      IF NEW.verified_badge IS DISTINCT FROM false OR NEW.verified_badge_by IS NOT NULL OR NEW.verified_badge_at IS NOT NULL THEN
        RAISE EXCEPTION 'The verified badge is managed by set_verified_badge';
      END IF;
    ELSIF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge
       OR NEW.verified_badge_by IS DISTINCT FROM OLD.verified_badge_by
       OR NEW.verified_badge_at IS DISTINCT FROM OLD.verified_badge_at THEN
      RAISE EXCEPTION 'The verified badge is managed by set_verified_badge';
    END IF;
  END IF;
  RETURN NEW;
END
$f$;
REVOKE ALL ON FUNCTION public.users_guard_verified_badge() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER users_guard_verified_badge BEFORE INSERT OR UPDATE ON public.users
  FOR EACH ROW EXECUTE FUNCTION public.users_guard_verified_badge();

CREATE OR REPLACE FUNCTION public._user_verified_badge(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT coalesce((SELECT verified_badge FROM public.users WHERE id = p_user_id), false);
$f$;
REVOKE ALL ON FUNCTION public._user_verified_badge(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._user_verified_badge(uuid) TO anon, authenticated, service_role;

-- 2. VERIFICATION_GRANT permission, owner-only to assign
CREATE OR REPLACE FUNCTION public._valid_permission(p_permission text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p_permission IN (
    'ADMIN_CREATE', 'ADMIN_ASSIGN', 'ADMIN_ROLE_ASSIGN', 'ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN', 'ADMIN_SUSPEND',
    'MEMBER_VIEW', 'MEMBER_VIEW_LOCATION', 'MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS', 'MEMBER_VIEW_TIMELINE', 'MEMBER_VIEW_DOCUMENTS',
    'MEMBER_MODERATE', 'MEMBER_WARN', 'MEMBER_RESTRICT', 'MEMBER_SUSPEND',
    'MEMBER_BAN', 'MEMBER_DELETE',
    'EMERGENCY_VIEW', 'EMERGENCY_AUDIO',
    'OFFER_CREATE', 'OFFER_REVIEW', 'OFFER_APPROVE', 'OFFER_PUBLISH',
    'PLATFORM_REVENUE',
    'FINANCIAL_VIEW', 'FINANCIAL_SETTLEMENT_APPROVE', 'FINANCIAL_TOPUP_APPROVE', 'FINANCIAL_WALLET_MANAGE', 'FINANCIAL_COLLECT',
    'ORDER_VIEW', 'ORDER_MANAGE', 'ORDER_DISPATCH', 'ORDER_CANCEL',
    'MERCHANT_VIEW', 'MERCHANT_APPROVE', 'MERCHANT_SUSPEND', 'MERCHANT_EDIT',
    'DRIVER_VIEW', 'DRIVER_APPROVE', 'DRIVER_VERIFY', 'DRIVER_SUSPEND',
    'ESCALATION_VIEW', 'ESCALATION_RESOLVE',
    'SETTINGS_VIEW', 'SETTINGS_EDIT',
    'AUDIT_LOG_VIEW', 'ANALYTICS_VIEW',
    'VERIFICATION_GRANT'
  );
$function$;

CREATE OR REPLACE FUNCTION public.admin_permission_grants_owner_only_verification()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  -- also on UPDATE of an existing VERIFICATION_GRANT row (OLD), so it cannot be renamed away
  IF (NEW.permission = 'VERIFICATION_GRANT' OR (TG_OP = 'UPDATE' AND OLD.permission = 'VERIFICATION_GRANT'))
     AND auth.uid() IS NOT NULL
     AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the owner can assign the verification permission' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END
$f$;
REVOKE ALL ON FUNCTION public.admin_permission_grants_owner_only_verification() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER admin_permission_grants_owner_only_verification
  BEFORE INSERT OR UPDATE ON public.admin_permission_grants
  FOR EACH ROW EXECUTE FUNCTION public.admin_permission_grants_owner_only_verification();

-- Removing it is owner-only too (a supervisor must not strip it silently).
-- Documented consequence: a non-owner admin who edits or removes an admin that holds
-- VERIFICATION_GRANT (admin_promote_and_configure_member rewriting its grants, or an admin
-- deletion that cascades the grant row) gets a 42501 error and nothing changes. Only the owner
-- manages those admins. Service role / migrations (auth.uid() NULL) are unaffected.
CREATE OR REPLACE FUNCTION public.admin_permission_grants_owner_only_verification_del()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  IF OLD.permission = 'VERIFICATION_GRANT'
     AND auth.uid() IS NOT NULL
     AND NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Only the owner can remove the verification permission' USING ERRCODE = '42501';
  END IF;
  RETURN OLD;
END
$f$;
REVOKE ALL ON FUNCTION public.admin_permission_grants_owner_only_verification_del() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER admin_permission_grants_owner_only_verification_del
  BEFORE DELETE ON public.admin_permission_grants
  FOR EACH ROW EXECUTE FUNCTION public.admin_permission_grants_owner_only_verification_del();

-- 3. document requirements
CREATE TABLE public.document_requirements (
  account_type text NOT NULL CHECK (account_type IN ('merchant', 'provider', 'driver')),
  doc_key text NOT NULL CHECK (doc_key IN ('id_card', 'driving_license', 'trade_license', 'commercial_register')),
  required_to_operate boolean NOT NULL DEFAULT false,
  required_for_badge boolean NOT NULL DEFAULT true,
  enforce_from timestamptz,
  PRIMARY KEY (account_type, doc_key)
);
ALTER TABLE public.document_requirements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.document_requirements FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.document_requirements TO authenticated;
GRANT ALL ON TABLE public.document_requirements TO service_role;
CREATE POLICY document_requirements_read ON public.document_requirements
  FOR SELECT TO authenticated USING (true);
INSERT INTO public.document_requirements(account_type, doc_key, required_to_operate, required_for_badge) VALUES
  ('driver',   'id_card',             true,  true),
  ('driver',   'driving_license',     false, true),
  ('merchant', 'id_card',             true,  true),
  ('merchant', 'trade_license',       false, true),
  ('merchant', 'commercial_register', false, true),
  ('provider', 'id_card',             false, true);

-- a requirement to operate applies once enforce_from (grace date) has passed
CREATE OR REPLACE FUNCTION public._doc_required_now(p_account_type text, p_doc_key text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT coalesce((SELECT r.required_to_operate AND (r.enforce_from IS NULL OR now() >= r.enforce_from)
                     FROM public.document_requirements r
                    WHERE r.account_type = p_account_type AND r.doc_key = p_doc_key), false);
$f$;
REVOKE ALL ON FUNCTION public._doc_required_now(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._doc_required_now(text, text) TO service_role;

-- 4. submit_work_request: requirements come from the table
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
  PERFORM public.write_audit('WORK_REQUEST_SUBMITTED', 'work_requests', v_id::text,
    jsonb_build_object('account_type', p_account_type, 'service', v_service));
  RETURN v_id;
END
$f$;
REVOKE ALL ON FUNCTION public.submit_work_request(text,text,text,text,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_work_request(text,text,text,text,text,text,text,text) TO authenticated, service_role;
-- the table-level CHECK hard-coded the ID rule; the RPC (no direct client writes) owns it now
ALTER TABLE public.work_requests DROP CONSTRAINT work_requests_id_card_required;

-- 5. badge eligibility and the grant RPC
-- Documents on file: ONLY the paths of the latest approved work request (checked at submit,
-- inside the member's own folder), and the file must still exist in storage. The users.*_url
-- columns are member-writable, so they are never trusted here. Accounts approved before work
-- requests existed show their documents as missing (they start without the badge anyway).
CREATE OR REPLACE FUNCTION public._badge_missing_docs(p_user_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  WITH u AS (SELECT id, role FROM public.users WHERE id = p_user_id),
       w AS (SELECT * FROM public.work_requests WHERE user_id = p_user_id AND status = 'approved'
              ORDER BY decided_at DESC NULLS LAST LIMIT 1)
  SELECT coalesce(array_agg(r.doc_key ORDER BY r.doc_key), '{}'::text[])
    FROM u
    JOIN public.document_requirements r ON r.account_type = u.role AND r.required_for_badge
   WHERE NOT EXISTS (
     SELECT 1 FROM w
      WHERE public._work_request_path_ok(CASE r.doc_key
              WHEN 'id_card' THEN w.id_card_path
              WHEN 'driving_license' THEN w.driving_license_path
              WHEN 'trade_license' THEN w.trade_license_path
              WHEN 'commercial_register' THEN w.commercial_register_path END, u.id)
        AND public._work_request_file_exists(CASE r.doc_key
              WHEN 'id_card' THEN w.id_card_path
              WHEN 'driving_license' THEN w.driving_license_path
              WHEN 'trade_license' THEN w.trade_license_path
              WHEN 'commercial_register' THEN w.commercial_register_path END));
$f$;
REVOKE ALL ON FUNCTION public._badge_missing_docs(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._badge_missing_docs(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public._can_grant_verified_badge(p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT p_uid IS NOT NULL AND (
    public._is_owner_uid(p_uid)
    OR (public._is_active_admin_uid(p_uid)
        AND EXISTS (SELECT 1 FROM public.admin_permission_grants g
                     WHERE g.admin_id = p_uid AND g.permission = 'VERIFICATION_GRANT')));
$f$;
REVOKE ALL ON FUNCTION public._can_grant_verified_badge(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._can_grant_verified_badge(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.can_grant_verified_badge()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$ SELECT public._can_grant_verified_badge(auth.uid()); $f$;
REVOKE ALL ON FUNCTION public.can_grant_verified_badge() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_grant_verified_badge() TO authenticated, service_role;

-- Status for the admin screen: badge, whether the account is eligible, what is missing.
CREATE OR REPLACE FUNCTION public.get_verified_badge_status(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE u public.users%ROWTYPE; v_missing text[]; v_reviewed boolean;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_active_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  SELECT * INTO u FROM public.users WHERE id = p_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
  v_missing := public._badge_missing_docs(p_user_id);
  v_reviewed := u.role IN ('driver', 'merchant', 'provider') AND u.account_status = 'active'
                AND u.verification_status = 'approved' AND u.anonymized_at IS NULL;
  RETURN jsonb_build_object('badge', u.verified_badge, 'reviewed', v_reviewed,
    'missing_documents', to_jsonb(v_missing),
    'eligible', v_reviewed AND cardinality(v_missing) = 0,
    'can_grant', public._can_grant_verified_badge(auth.uid()));
END
$f$;
REVOKE ALL ON FUNCTION public.get_verified_badge_status(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_verified_badge_status(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_verified_badge(p_user_id uuid, p_grant boolean, p_note text DEFAULT NULL)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE u public.users%ROWTYPE; v_missing text[];
BEGIN
  IF auth.uid() IS NULL OR NOT public._can_grant_verified_badge(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_grant IS NULL THEN RAISE EXCEPTION 'Invalid request'; END IF;
  SELECT * INTO u FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
  IF p_grant THEN
    IF u.role NOT IN ('driver', 'merchant', 'provider') OR u.account_status <> 'active'
       OR u.anonymized_at IS NOT NULL OR u.verification_status <> 'approved' THEN
      RAISE EXCEPTION 'REVIEW_INCOMPLETE';
    END IF;
    v_missing := public._badge_missing_docs(p_user_id);
    IF cardinality(v_missing) > 0 THEN
      RAISE EXCEPTION 'DOCUMENTS_INCOMPLETE';
    END IF;
  END IF;
  UPDATE public.users
     SET verified_badge = p_grant,
         verified_badge_by = CASE WHEN p_grant THEN auth.uid() ELSE NULL END,
         verified_badge_at = CASE WHEN p_grant THEN now() ELSE NULL END
   WHERE id = p_user_id;
  PERFORM public.write_audit(CASE WHEN p_grant THEN 'VERIFIED_BADGE_GRANTED' ELSE 'VERIFIED_BADGE_REVOKED' END,
    'users', p_user_id::text, jsonb_build_object('note', left(coalesce(p_note, ''), 200)));
END
$f$;
REVOKE ALL ON FUNCTION public.set_verified_badge(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_verified_badge(uuid, boolean, text) TO authenticated, service_role;

-- 6. the provider listing shows the badge in is_verified (operating flag untouched)
CREATE OR REPLACE VIEW public.service_providers_with_effective_pricing AS
 SELECT sp.id,
    sp.name,
    sp.category_type,
    sp.description,
    sp.profile_image_url,
    sp.rating,
    sp.rating_count,
    public._user_verified_badge(sp.user_id) AS is_verified,
    sp.is_available,
    sp.hourly_rate,
    sp.fixed_price_min,
    sp.fixed_price_max,
    sp.city,
    round((sp.latitude)::numeric, 2) AS latitude,
    round((sp.longitude)::numeric, 2) AS longitude,
    sp.tags,
    sp.created_at,
    sp.updated_at,
    ((eff.p ->> 'hourly_rate'::text))::numeric AS effective_hourly_rate,
    ((eff.p ->> 'fixed_price_min'::text))::numeric AS effective_fixed_price_min,
    ((eff.p ->> 'fixed_price_max'::text))::numeric AS effective_fixed_price_max,
    (eff.p ->> 'hourly_source'::text) AS hourly_source,
    (eff.p ->> 'fixed_source'::text) AS fixed_source,
    (eff.p ->> 'currency'::text) AS pricing_currency
   FROM (service_providers sp
     CROSS JOIN LATERAL ( SELECT service_provider_effective_pricing(sp.id) AS p) eff)
  WHERE ((sp.is_available = true) OR (sp.user_id = auth.uid()));
