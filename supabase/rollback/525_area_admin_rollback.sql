-- Rollback for 525 (area admin). Restores decide_work_request and submit_suggestion to their
-- pre-525 bodies and drops everything 525 added. It deletes area_admin work requests, area
-- admin profiles, terms, rules and the share ledger (data loss by design). 525 creates no
-- admin rows and changes no users.role, so there is nothing to deactivate in admin tables.
DELETE FROM public.work_requests WHERE account_type = 'area_admin';
UPDATE public.suggestions SET category = 'other' WHERE category = 'area';
DO $cron$
BEGIN
  PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'area-admin-request-purge';
END
$cron$;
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
$function$;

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
  IF p_category IS NULL OR p_category NOT IN ('general','app','feature','payment','other') THEN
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

DROP FUNCTION IF EXISTS public.purge_area_admin_requests();
DROP FUNCTION IF EXISTS public.submit_area_admin_request(text, text, uuid, text, text);
DROP FUNCTION IF EXISTS public.set_work_request_region(uuid, uuid);
DROP FUNCTION IF EXISTS public.list_area_admin_requests(text);
DROP FUNCTION IF EXISTS public.area_admin_terms_active();
DROP FUNCTION IF EXISTS public.owner_set_area_admin_terms(numeric, numeric, text, date, integer);
DROP FUNCTION IF EXISTS public.owner_upsert_area_admin_rule(text, numeric, numeric, numeric, numeric, boolean);
DROP FUNCTION IF EXISTS public.owner_area_admin_config();
DROP FUNCTION IF EXISTS public.owner_compute_area_admin_share(uuid, date, jsonb);
DROP FUNCTION IF EXISTS public.owner_list_area_admin_shares(uuid);
DROP FUNCTION IF EXISTS public.my_area_admin_profile();
DROP FUNCTION IF EXISTS public.submit_area_admin_background_check(text);
DROP FUNCTION IF EXISTS public.owner_decide_area_admin_background_check(uuid, boolean);
DROP FUNCTION IF EXISTS public.owner_require_area_admin_background_check(date);
DROP FUNCTION IF EXISTS public.owner_deactivate_area_admin(uuid, text);
DROP TABLE IF EXISTS public.area_admin_share_periods;
DROP TABLE IF EXISTS public.area_admin_profiles;
DROP TABLE IF EXISTS public.area_admin_performance_rules;
DROP TABLE IF EXISTS public.area_admin_terms;
ALTER TABLE public.suggestions DROP CONSTRAINT IF EXISTS suggestions_category_check;
ALTER TABLE public.suggestions ADD CONSTRAINT suggestions_category_check
  CHECK (category = ANY (ARRAY['general'::text, 'app'::text, 'feature'::text, 'payment'::text, 'other'::text]));
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_area_admin_fields;
ALTER TABLE public.work_requests DROP COLUMN IF EXISTS region_id, DROP COLUMN IF EXISTS terms_version,
  DROP COLUMN IF EXISTS terms_accepted_at;
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_account_type_check;
ALTER TABLE public.work_requests ADD CONSTRAINT work_requests_account_type_check
  CHECK (account_type = ANY (ARRAY['merchant'::text, 'provider'::text, 'driver'::text]));
