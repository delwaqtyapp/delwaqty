-- 525: Area Admin ("مدير المنطقة"), the 4th work-with-us role.
--
-- * work_requests accepts account_type 'area_admin' (+ region, accepted terms version).
--   submit_work_request is NOT changed (it keeps rejecting 'area_admin'); the new
--   submit_area_admin_request does the customer-only checks, region and terms checks.
-- * decide_work_request (owner-only): an approved area_admin becomes a regional admin
--   (users.role 'admin') under the owner with the requested region, scope descendants.
--   Several area admins per region are allowed (owner decision pending; no unique rule).
-- * has_permission: an active area admin gets only MEMBER_VIEW, MERCHANT_VIEW,
--   DRIVER_VIEW, ORDER_VIEW, ANALYTICS_VIEW by default. The default matrix would have
--   given every subordinate admin ADMIN_CREATE, MEMBER_SUSPEND and more. Explicit
--   admin_permission_grants rows still work. Document viewing (405) still needs the
--   explicit MEMBER_VIEW_DOCUMENTS grant, so an area admin cannot read applicants' IDs.
-- * Config, owner-editable, nothing hardcoded in the app: area_admin_terms (base share
--   33.33, cap 50 by default), area_admin_performance_rules, and an append-only ledger
--   area_admin_share_periods. Percentages only; no payout logic. The share inputs are
--   owner-supplied per period (there is no profit or payout data to derive them from).
-- * Background check: area_admin_profiles + owner/self functions; not required at signup.
-- * Retention: purge_area_admin_requests() removes rejected/cancelled area_admin requests
--   after 90 days (weekly cron). Files in storage are NOT touched here.
-- * Suggestions: category 'area' (submit_suggestion + CHECK).
-- All new tables: RLS on, no client grants; clients reach them only through the
-- definer functions below. No BEGIN/COMMIT: the applier wraps the batch.

-- ---------------------------------------------------------------- work_requests
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_account_type_check;
ALTER TABLE public.work_requests ADD CONSTRAINT work_requests_account_type_check
  CHECK (account_type = ANY (ARRAY['merchant'::text, 'provider'::text, 'driver'::text, 'area_admin'::text]));
ALTER TABLE public.work_requests
  ADD COLUMN IF NOT EXISTS region_id uuid REFERENCES public.regions(id),
  ADD COLUMN IF NOT EXISTS terms_version text,
  ADD COLUMN IF NOT EXISTS terms_accepted_at timestamptz;
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_area_admin_fields;
ALTER TABLE public.work_requests ADD CONSTRAINT work_requests_area_admin_fields
  CHECK (account_type <> 'area_admin'
         OR (id_card_path IS NOT NULL AND region_id IS NOT NULL AND terms_accepted_at IS NOT NULL));

-- ---------------------------------------------------------------- config tables
CREATE TABLE IF NOT EXISTS public.area_admin_terms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version integer NOT NULL UNIQUE CHECK (version > 0),
  active boolean NOT NULL DEFAULT false,
  admin_base_share_pct numeric(5,2) NOT NULL DEFAULT 33.33,
  admin_max_share_pct numeric(5,2) NOT NULL DEFAULT 50.00,
  notes_ar text CHECK (notes_ar IS NULL OR char_length(notes_ar) <= 4000),
  background_check_required_from date,
  created_by uuid REFERENCES public.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT area_admin_terms_share_range
    CHECK (admin_base_share_pct >= 0 AND admin_base_share_pct <= admin_max_share_pct AND admin_max_share_pct <= 100)
);
CREATE UNIQUE INDEX IF NOT EXISTS area_admin_terms_one_active ON public.area_admin_terms (active) WHERE active;

CREATE TABLE IF NOT EXISTS public.area_admin_performance_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  metric text NOT NULL UNIQUE
    CHECK (metric IN ('rating','orders_growth','merchants_signed','retention','complaint_rate')),
  weight numeric(6,3) NOT NULL DEFAULT 1 CHECK (weight >= 0 AND weight <= 100),
  threshold_low numeric NOT NULL,
  threshold_high numeric NOT NULL,
  bonus_pct_at_high numeric(5,2) NOT NULL CHECK (bonus_pct_at_high >= 0 AND bonus_pct_at_high <= 100),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT area_admin_rules_range CHECK (threshold_high > threshold_low)
);

CREATE TABLE IF NOT EXISTS public.area_admin_profiles (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  region_id uuid NOT NULL REFERENCES public.regions(id),
  background_check_status text NOT NULL DEFAULT 'not_required'
    CHECK (background_check_status IN ('not_required','required','submitted','verified','rejected')),
  background_check_path text,
  required_from date,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.area_admin_share_periods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  region_id uuid NOT NULL REFERENCES public.regions(id),
  period date NOT NULL CHECK (period = date_trunc('month', period)::date),
  share_pct numeric(5,2) NOT NULL CHECK (share_pct >= 0 AND share_pct <= 100),
  terms_version integer NOT NULL,
  inputs jsonb NOT NULL,
  rules_snapshot jsonb NOT NULL,
  computed_by uuid REFERENCES public.users(id) ON DELETE SET NULL,
  computed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (admin_id, region_id, period)
);

ALTER TABLE public.area_admin_terms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.area_admin_performance_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.area_admin_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.area_admin_share_periods ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.area_admin_terms, public.area_admin_performance_rules,
  public.area_admin_profiles, public.area_admin_share_periods FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------- suggestions
ALTER TABLE public.suggestions DROP CONSTRAINT IF EXISTS suggestions_category_check;
ALTER TABLE public.suggestions ADD CONSTRAINT suggestions_category_check
  CHECK (category = ANY (ARRAY['general'::text, 'app'::text, 'feature'::text, 'payment'::text, 'area'::text, 'other'::text]));

CREATE OR REPLACE FUNCTION public.submit_suggestion(p_subject text, p_description text, p_category text DEFAULT 'general'::text, p_app_role text DEFAULT 'customer'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_subject IS NULL OR char_length(btrim(p_subject)) = 0 THEN
    RAISE EXCEPTION 'subject is required' USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(p_subject)) > 120 THEN
    RAISE EXCEPTION 'subject too long (max 120)' USING ERRCODE = '22023';
  END IF;
  IF p_description IS NULL OR char_length(btrim(p_description)) = 0 THEN
    RAISE EXCEPTION 'description is required' USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(p_description)) > 2000 THEN
    RAISE EXCEPTION 'description too long (max 2000)' USING ERRCODE = '22023';
  END IF;
  IF p_category IS NULL OR p_category NOT IN ('general','app','feature','payment','area','other') THEN
    RAISE EXCEPTION 'invalid category' USING ERRCODE = '22023';
  END IF;
  IF p_app_role IS NULL OR p_app_role NOT IN ('customer','driver','provider','admin') THEN
    RAISE EXCEPTION 'invalid app_role' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('submit_suggestion'), hashtext(v_uid::text));
  IF (SELECT count(*) FROM public.suggestions s
       WHERE s.user_id = v_uid
         AND s.created_at > now() - interval '24 hours') >= 10 THEN
    RAISE EXCEPTION 'too many suggestions; please try again later' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO public.suggestions (user_id, app_role, category, subject, description)
  VALUES (v_uid, p_app_role, p_category, btrim(p_subject), btrim(p_description))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

-- ---------------------------------------------------------------- permissions
CREATE OR REPLACE FUNCTION public.has_permission(p_permission text, p_region_id uuid DEFAULT NULL::uuid, p_target_admin_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_granted boolean;
  v_default_in_scope boolean;
BEGIN
  IF v_actor IS NULL OR p_permission IS NULL OR btrim(p_permission) = '' THEN
    RETURN false;
  END IF;

  -- Owner has absolute, universal authority across every permission
  IF public._is_owner_uid(v_actor) THEN
    RETURN true;
  END IF;

  -- Validate permission vocabulary for non-owner admins
  IF NOT public._valid_permission(p_permission) THEN
    RETURN false;
  END IF;

  IF NOT public._is_active_admin_uid(v_actor) THEN
    RETURN false;
  END IF;

  -- Geographic scope gate
  IF p_region_id IS NOT NULL AND NOT public._region_in_scope(v_actor, p_region_id) THEN
    RETURN false;
  END IF;

  -- Unassigned admins have no regional footprint: with a NULL region there is
  -- nothing to scope-check against, so deny (the owner returned above).
  IF p_region_id IS NULL AND NOT EXISTS (
    SELECT 1 FROM public.admin_region_assignments a WHERE a.admin_id = v_actor
  ) THEN
    RETURN false;
  END IF;

  -- Target-admin gate (ADMIN_* actions are always supervisor-scoped)
  IF p_target_admin_id IS NOT NULL
     AND NOT public.is_supervisor_of(v_actor, p_target_admin_id) THEN
    RETURN false;
  END IF;

  -- Explicit grant check
  SELECT EXISTS (
    SELECT 1 FROM public.admin_permission_grants g
    WHERE g.admin_id = v_actor AND g.permission = p_permission
  ) INTO v_granted;
  IF v_granted THEN
    RETURN true;
  END IF;

  -- Area admins (work-with-us role) get only a narrow read set by default; anything
  -- else needs an explicit admin_permission_grants row from the owner.
  IF EXISTS (SELECT 1 FROM public.area_admin_profiles p
              WHERE p.user_id = v_actor AND p.is_active) THEN
    RETURN p_permission IN ('MEMBER_VIEW','MERCHANT_VIEW','DRIVER_VIEW','ORDER_VIEW','ANALYTICS_VIEW');
  END IF;

  -- Default in-scope matrix for subordinate admins
  SELECT p_permission IN (
    'ADMIN_CREATE','ADMIN_ASSIGN','ADMIN_ROLE_ASSIGN','ADMIN_REGION_ASSIGN',
    'ADMIN_SUPERVISOR_ASSIGN','ADMIN_SUSPEND',
    'MEMBER_VIEW','MEMBER_VIEW_LOCATION','MEMBER_VIEW_CHAT_HISTORY',
    'MEMBER_VIEW_COMPLAINTS','MEMBER_VIEW_TIMELINE',
    'MEMBER_MODERATE','MEMBER_WARN','MEMBER_RESTRICT','MEMBER_SUSPEND',
    'EMERGENCY_VIEW','OFFER_CREATE','OFFER_REVIEW',
    'ORDER_VIEW', 'MERCHANT_VIEW', 'DRIVER_VIEW', 'ANALYTICS_VIEW', 'AUDIT_LOG_VIEW'
  ) INTO v_default_in_scope;
  RETURN v_default_in_scope;
END;
$function$;

-- ---------------------------------------------------------------- requests
CREATE OR REPLACE FUNCTION public.submit_area_admin_request(
  p_display_name text, p_id_card_path text, p_region_id uuid, p_terms_version text,
  p_contact_phone text DEFAULT NULL)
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
  INSERT INTO public.work_requests(user_id, account_type, service, display_name, contact_phone,
         id_card_path, region_id, terms_version, terms_accepted_at)
  VALUES (v_uid, 'area_admin', 'area_admin', v_name, v_phone,
          p_id_card_path, p_region_id, v_terms, now())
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

CREATE OR REPLACE FUNCTION public.set_work_request_region(p_id uuid, p_region_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_region_id IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.regions g
        WHERE g.id = p_region_id AND g.is_active
          AND g.type IN ('village','city','area','markaz','district','new_city')) THEN
    RAISE EXCEPTION 'INVALID_REGION';
  END IF;
  UPDATE public.work_requests SET region_id = p_region_id, updated_at = now()
   WHERE id = p_id AND account_type = 'area_admin' AND status = 'pending';
  IF NOT FOUND THEN RAISE EXCEPTION 'REQUEST_NOT_PENDING'; END IF;
  PERFORM public.write_audit('WORK_REQUEST_REGION_SET', 'work_requests', p_id::text,
    jsonb_build_object('region_id', p_region_id));
END
$function$;

CREATE OR REPLACE FUNCTION public.list_area_admin_requests(p_status text DEFAULT 'pending')
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, display_name text,
               contact_phone text, id_card_path text, region_id uuid, region_name_ar text,
               region_name_en text, terms_version text, terms_accepted_at timestamptz,
               status text, rejection_reason text, created_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT r.id, r.user_id, u.full_name, u.email, r.display_name, r.contact_phone,
         r.id_card_path, r.region_id, g.name_ar, g.name_en, r.terms_version,
         r.terms_accepted_at, r.status, r.rejection_reason, r.created_at
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
    LEFT JOIN public.regions g ON g.id = r.region_id
   WHERE r.account_type = 'area_admin'
     AND (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
     AND auth.uid() IS NOT NULL AND public._is_owner_uid(auth.uid())
   ORDER BY r.created_at DESC
   LIMIT 200;
$function$;

-- decide_work_request: area_admin branch (the other account types are unchanged).
CREATE OR REPLACE FUNCTION public.decide_work_request(p_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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

  IF v_role = 'area_admin' THEN
    -- Area admin: becomes a regional admin under the owner, scoped to the approved
    -- region. Permissions stay narrow through has_permission (area_admin_profiles).
    IF r.region_id IS NULL
       OR NOT EXISTS (SELECT 1 FROM public.regions g WHERE g.id = r.region_id AND g.is_active) THEN
      RAISE EXCEPTION 'REGION_REQUIRED';
    END IF;
    PERFORM public._admin_exec_create(auth.uid(), r.user_id, auth.uid(), r.region_id, 'descendants');
    UPDATE public.users
       SET user_type = 'admin', verification_status = 'approved',
           id_card_url = coalesce(r.id_card_path, id_card_url), updated_at = now()
     WHERE id = r.user_id;
    INSERT INTO public.area_admin_profiles(user_id, region_id, background_check_status, required_from)
    SELECT r.user_id, r.region_id,
           CASE WHEN t.background_check_required_from IS NOT NULL
                 AND t.background_check_required_from <= current_date THEN 'required' ELSE 'not_required' END,
           t.background_check_required_from
      FROM (SELECT 1) x
      LEFT JOIN public.area_admin_terms t ON t.active
    ON CONFLICT (user_id) DO UPDATE SET region_id = EXCLUDED.region_id, is_active = true, updated_at = now();
  ELSE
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
$function$;

-- ---------------------------------------------------------------- terms and share config
CREATE OR REPLACE FUNCTION public.area_admin_terms_active()
 RETURNS TABLE(version integer, admin_base_share_pct numeric, admin_max_share_pct numeric, notes_ar text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT t.version, t.admin_base_share_pct, t.admin_max_share_pct, t.notes_ar
    FROM public.area_admin_terms t
   WHERE t.active AND auth.uid() IS NOT NULL;
$function$;

CREATE OR REPLACE FUNCTION public.owner_set_area_admin_terms(
  p_base numeric DEFAULT 33.33, p_max numeric DEFAULT 50.00, p_notes_ar text DEFAULT NULL,
  p_background_check_from date DEFAULT NULL)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_ver integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_base IS NULL OR p_max IS NULL OR p_base < 0 OR p_base > p_max OR p_max > 100 THEN
    RAISE EXCEPTION 'INVALID_SHARE';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('area_admin_terms'));
  SELECT coalesce(max(version), 0) + 1 INTO v_ver FROM public.area_admin_terms;
  UPDATE public.area_admin_terms SET active = false WHERE active;
  INSERT INTO public.area_admin_terms(version, active, admin_base_share_pct, admin_max_share_pct,
         notes_ar, background_check_required_from, created_by)
  VALUES (v_ver, true, p_base, p_max, nullif(btrim(coalesce(p_notes_ar, '')), ''),
          p_background_check_from, auth.uid());
  PERFORM public.write_audit('AREA_ADMIN_TERMS_SET', 'area_admin_terms', v_ver::text,
    jsonb_build_object('base', p_base, 'max', p_max, 'background_check_from', p_background_check_from));
  RETURN v_ver;
END
$function$;

CREATE OR REPLACE FUNCTION public.owner_upsert_area_admin_rule(
  p_metric text, p_weight numeric, p_low numeric, p_high numeric, p_bonus_pct numeric,
  p_active boolean DEFAULT true)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  INSERT INTO public.area_admin_performance_rules(metric, weight, threshold_low, threshold_high,
         bonus_pct_at_high, is_active)
  VALUES (p_metric, coalesce(p_weight, 1), p_low, p_high, p_bonus_pct, coalesce(p_active, true))
  ON CONFLICT (metric) DO UPDATE
    SET weight = EXCLUDED.weight, threshold_low = EXCLUDED.threshold_low,
        threshold_high = EXCLUDED.threshold_high, bonus_pct_at_high = EXCLUDED.bonus_pct_at_high,
        is_active = EXCLUDED.is_active, updated_at = now()
  RETURNING id INTO v_id;
  PERFORM public.write_audit('AREA_ADMIN_RULE_SET', 'area_admin_performance_rules', v_id::text,
    jsonb_build_object('metric', p_metric, 'weight', p_weight, 'low', p_low, 'high', p_high,
                       'bonus_pct', p_bonus_pct, 'active', p_active));
  RETURN v_id;
END
$function$;

CREATE OR REPLACE FUNCTION public.owner_area_admin_config()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT CASE WHEN auth.uid() IS NOT NULL AND public._is_owner_uid(auth.uid()) THEN
    jsonb_build_object(
      'terms', coalesce((SELECT jsonb_agg(to_jsonb(t) ORDER BY t.version DESC)
                           FROM public.area_admin_terms t), '[]'::jsonb),
      'rules', coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.metric)
                           FROM public.area_admin_performance_rules r), '[]'::jsonb))
  ELSE NULL END;
$function$;

-- Share for one admin and one month. Each active rule adds
--   bonus_pct_at_high * weight * clamp((value - low) / (high - low), 0, 1)
-- (complaint_rate counts inverted: lower is better), the sum is clamped to
-- [0, max - base]. A computed period is never changed afterwards.
CREATE OR REPLACE FUNCTION public.owner_compute_area_admin_share(
  p_admin uuid, p_period date, p_inputs jsonb, p_region uuid DEFAULT NULL)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_t public.area_admin_terms%ROWTYPE;
  v_prof public.area_admin_profiles%ROWTYPE;
  v_region uuid;
  v_period date := date_trunc('month', p_period)::date;
  v_bonus numeric := 0;
  v_share numeric;
  v_rule record;
  v_val numeric;
  v_frac numeric;
  v_snapshot jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_period IS NULL OR p_inputs IS NULL OR jsonb_typeof(p_inputs) <> 'object' THEN
    RAISE EXCEPTION 'INVALID_INPUT';
  END IF;
  SELECT * INTO v_t FROM public.area_admin_terms WHERE active;
  IF NOT FOUND THEN RAISE EXCEPTION 'NO_ACTIVE_TERMS'; END IF;
  SELECT * INTO v_prof FROM public.area_admin_profiles WHERE user_id = p_admin AND is_active;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_AN_AREA_ADMIN'; END IF;
  v_region := coalesce(p_region, v_prof.region_id);
  IF NOT EXISTS (SELECT 1 FROM public.admin_region_assignments a
                  WHERE a.admin_id = p_admin AND a.region_id = v_region) THEN
    RAISE EXCEPTION 'REGION_NOT_ASSIGNED';
  END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.metric), '[]'::jsonb) INTO v_snapshot
    FROM public.area_admin_performance_rules r WHERE r.is_active;
  FOR v_rule IN SELECT * FROM public.area_admin_performance_rules WHERE is_active ORDER BY metric LOOP
    IF p_inputs ? v_rule.metric THEN
      IF jsonb_typeof(p_inputs -> v_rule.metric) <> 'number' THEN
        RAISE EXCEPTION 'INVALID_INPUT';
      END IF;
      v_val := (p_inputs ->> v_rule.metric)::numeric;
      v_frac := least(greatest((v_val - v_rule.threshold_low)
                               / (v_rule.threshold_high - v_rule.threshold_low), 0), 1);
      IF v_rule.metric = 'complaint_rate' THEN v_frac := 1 - v_frac; END IF;
      v_bonus := v_bonus + v_rule.bonus_pct_at_high * v_rule.weight * v_frac;
    END IF;
  END LOOP;
  v_share := round(v_t.admin_base_share_pct
                   + least(greatest(v_bonus, 0), v_t.admin_max_share_pct - v_t.admin_base_share_pct), 2);
  v_share := least(v_share, v_t.admin_max_share_pct);
  BEGIN
    INSERT INTO public.area_admin_share_periods(admin_id, region_id, period, share_pct,
           terms_version, inputs, rules_snapshot, computed_by)
    VALUES (p_admin, v_region, v_period, v_share, v_t.version, p_inputs, v_snapshot, auth.uid());
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'PERIOD_ALREADY_COMPUTED';
  END;
  PERFORM public.write_audit('AREA_ADMIN_SHARE_COMPUTED', 'area_admin_share_periods', p_admin::text,
    jsonb_build_object('period', v_period, 'region_id', v_region, 'share_pct', v_share));
  RETURN v_share;
END
$function$;

CREATE OR REPLACE FUNCTION public.owner_list_area_admin_shares(p_admin uuid DEFAULT NULL)
 RETURNS TABLE(admin_id uuid, region_id uuid, period date, share_pct numeric, terms_version integer,
               inputs jsonb, rules_snapshot jsonb, computed_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT s.admin_id, s.region_id, s.period, s.share_pct, s.terms_version, s.inputs,
         s.rules_snapshot, s.computed_at
    FROM public.area_admin_share_periods s
   WHERE (p_admin IS NULL OR s.admin_id = p_admin)
     AND auth.uid() IS NOT NULL AND public._is_owner_uid(auth.uid())
   ORDER BY s.period DESC, s.computed_at DESC
   LIMIT 200;
$function$;

-- ---------------------------------------------------------------- background check
CREATE OR REPLACE FUNCTION public.my_area_admin_profile()
 RETURNS TABLE(region_id uuid, background_check_status text, required_from date)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT p.region_id, p.background_check_status, p.required_from
    FROM public.area_admin_profiles p
   WHERE p.user_id = auth.uid() AND p.is_active;
$function$;

CREATE OR REPLACE FUNCTION public.submit_area_admin_background_check(p_path text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF NOT (public._work_request_path_ok(p_path, v_uid)
          AND left(p_path, 48) = v_uid::text || '/background/'
          AND public._work_request_file_exists(p_path)) THEN
    RAISE EXCEPTION 'INVALID_DOCUMENT_PATH';
  END IF;
  UPDATE public.area_admin_profiles
     SET background_check_status = 'submitted', background_check_path = p_path, updated_at = now()
   WHERE user_id = v_uid AND is_active AND background_check_status IN ('required','rejected');
  IF NOT FOUND THEN RAISE EXCEPTION 'BACKGROUND_CHECK_NOT_REQUESTED'; END IF;
  PERFORM public.write_audit('AREA_ADMIN_BACKGROUND_SUBMITTED', 'area_admin_profiles', v_uid::text, '{}'::jsonb);
END
$function$;

CREATE OR REPLACE FUNCTION public.owner_decide_area_admin_background_check(p_user uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  UPDATE public.area_admin_profiles
     SET background_check_status = CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END,
         updated_at = now()
   WHERE user_id = p_user AND is_active AND background_check_status = 'submitted';
  IF NOT FOUND THEN RAISE EXCEPTION 'NOTHING_SUBMITTED'; END IF;
  PERFORM public.write_audit('AREA_ADMIN_BACKGROUND_DECIDED', 'area_admin_profiles', p_user::text,
    jsonb_build_object('approved', p_approve));
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (p_user,
          CASE WHEN p_approve THEN 'تم اعتماد الفيش والتشبيه' ELSE 'الفيش والتشبيه محتاج إعادة رفع' END,
          CASE WHEN p_approve THEN 'شكرًا لك. تم اعتماد الفيش والتشبيه.' ELSE 'من فضلك ارفع الفيش والتشبيه مرة تانية.' END,
          'account', jsonb_build_object('area_admin_background', CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END),
          '/profile', 'area-admin-bg-' || p_user || '-' || gen_random_uuid()::text, 'customer', true);
END
$function$;

-- Owner action: set the start date and flip every active area admin that has not
-- submitted yet to 'required' (notified). Dates in the future only record the date.
CREATE OR REPLACE FUNCTION public.owner_require_area_admin_background_check(p_from date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_n integer := 0;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_from IS NULL THEN RAISE EXCEPTION 'INVALID_DATE'; END IF;
  UPDATE public.area_admin_terms SET background_check_required_from = p_from WHERE active;
  IF NOT FOUND THEN RAISE EXCEPTION 'NO_ACTIVE_TERMS'; END IF;
  UPDATE public.area_admin_profiles SET required_from = p_from, updated_at = now()
   WHERE is_active AND background_check_status = 'not_required';
  IF p_from <= current_date THEN
    WITH f AS (
      UPDATE public.area_admin_profiles SET background_check_status = 'required', updated_at = now()
       WHERE is_active AND background_check_status = 'not_required'
       RETURNING user_id)
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
    SELECT f.user_id, 'مطلوب فيش وتشبيه', 'من فضلك ارفع الفيش والتشبيه من صفحة حسابك.',
           'account', jsonb_build_object('area_admin_background', 'required'),
           '/profile', 'area-admin-bg-required-' || f.user_id, 'customer', true
      FROM f
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
  END IF;
  PERFORM public.write_audit('AREA_ADMIN_BACKGROUND_REQUIRED', 'area_admin_terms', p_from::text,
    jsonb_build_object('flipped', v_n));
  RETURN v_n;
END
$function$;

-- ---------------------------------------------------------------- retention
CREATE OR REPLACE FUNCTION public.purge_area_admin_requests()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_n integer;
BEGIN
  DELETE FROM public.work_requests
   WHERE account_type = 'area_admin' AND status IN ('rejected', 'cancelled')
     AND updated_at < now() - interval '90 days';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$function$;

-- ---------------------------------------------------------------- grants
REVOKE ALL ON FUNCTION
  public.purge_area_admin_requests(),
  public.submit_area_admin_request(text, text, uuid, text, text),
  public.set_work_request_region(uuid, uuid),
  public.list_area_admin_requests(text),
  public.area_admin_terms_active(),
  public.owner_set_area_admin_terms(numeric, numeric, text, date),
  public.owner_upsert_area_admin_rule(text, numeric, numeric, numeric, numeric, boolean),
  public.owner_area_admin_config(),
  public.owner_compute_area_admin_share(uuid, date, jsonb, uuid),
  public.owner_list_area_admin_shares(uuid),
  public.my_area_admin_profile(),
  public.submit_area_admin_background_check(text),
  public.owner_decide_area_admin_background_check(uuid, boolean),
  public.owner_require_area_admin_background_check(date)
  FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.purge_area_admin_requests() FROM authenticated;
GRANT EXECUTE ON FUNCTION
  public.submit_area_admin_request(text, text, uuid, text, text),
  public.set_work_request_region(uuid, uuid),
  public.list_area_admin_requests(text),
  public.area_admin_terms_active(),
  public.owner_set_area_admin_terms(numeric, numeric, text, date),
  public.owner_upsert_area_admin_rule(text, numeric, numeric, numeric, numeric, boolean),
  public.owner_area_admin_config(),
  public.owner_compute_area_admin_share(uuid, date, jsonb, uuid),
  public.owner_list_area_admin_shares(uuid),
  public.my_area_admin_profile(),
  public.submit_area_admin_background_check(text),
  public.owner_decide_area_admin_background_check(uuid, boolean),
  public.owner_require_area_admin_background_check(date)
  TO authenticated;

-- ---------------------------------------------------------------- cron
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'area-admin-request-purge';
  PERFORM cron.schedule('area-admin-request-purge', '23 3 * * 0', $cmd$SELECT public.purge_area_admin_requests()$cmd$);
END
$cron$;
