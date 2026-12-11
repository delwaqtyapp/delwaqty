-- Rollback for 1360: work_requests.why_text.
--
-- The column is dropped and both replaced functions go back to their 525 and
-- 555 bodies. Nothing else is touched: the fourth account type, the region and
-- terms columns, the decide branch and every other function are 525's and are
-- not this migration's to undo.
--
-- DATA LOSS: dropping why_text discards every applicant's own words. Take a
-- copy first if the requests are still worth reading:
--   \copy (SELECT id, why_text FROM public.work_requests WHERE why_text IS NOT NULL) TO 'why_text.csv' CSV
--
-- The functions are dropped rather than replaced for the same reason 1360
-- drops them: a changed argument list would leave both signatures behind, and
-- a changed RETURNS TABLE is a changed return type. Grants are re-applied.
--
-- No BEGIN/COMMIT: the applier wraps the batch.

-- ------------------------------------------------ back to five arguments
DROP FUNCTION IF EXISTS public.submit_area_admin_request(text, text, uuid, text, text, text);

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
  IF EXISTS (SELECT 1 FROM public.area_admin_profiles WHERE user_id = v_uid AND is_active) THEN
    RAISE EXCEPTION 'ALREADY_AREA_ADMIN';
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

REVOKE ALL ON FUNCTION
  public.submit_area_admin_request(text, text, uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.submit_area_admin_request(text, text, uuid, text, text)
  TO authenticated;

-- ------------------------------------------------ detail without why_text
DROP FUNCTION IF EXISTS public.get_work_request_detail(uuid);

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

-- ------------------------------------------------ and the column itself
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_why_len;
ALTER TABLE public.work_requests DROP COLUMN IF EXISTS why_text;

-- ------------------------------------------------ the 6-argument shim, last
-- This rollback restores the five-argument function, and the app this migration ships
-- sends p_why. PostgREST answers a named parameter the function does not have with
-- "could not find the function in the schema cache", so a database rollback with the app
-- still deployed would break every submission with an error that names nothing. The shim
-- is a six-argument function that ignores p_why and calls the five-argument one.
--
-- It is created LAST, and the order is not cosmetic. The shim is LANGUAGE sql and its body
-- calls the five-argument function, so PostgreSQL validates that call when the shim is
-- created (check_function_bodies is on by default and nothing in this tree turns it off -
-- scripts/run_rollback.sh runs plain psql with ON_ERROR_STOP=1). Above the restore, the
-- five-argument function does not exist, so the CREATE fails and ON_ERROR_STOP aborts the
-- whole file: the rollback would not run at all. Above the DROP, the shim would be dropped
-- by it, which is the state the shim exists to prevent. After both, it is created against
-- a function that exists and nothing later removes.
CREATE OR REPLACE FUNCTION public.submit_area_admin_request(
  p_display_name text, p_id_card_path text, p_region_id uuid, p_terms_version text,
  p_contact_phone text DEFAULT NULL, p_why text DEFAULT NULL)
 RETURNS uuid
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $shim$
  SELECT public.submit_area_admin_request(p_display_name, p_id_card_path, p_region_id,
                                          p_terms_version, p_contact_phone);
$shim$;
REVOKE ALL ON FUNCTION public.submit_area_admin_request(text, text, uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_area_admin_request(text, text, uuid, text, text, text) TO authenticated;
