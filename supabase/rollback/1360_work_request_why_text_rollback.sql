-- Rollback for 1360: work_requests.why_text.
--
-- WHAT THIS FILE DOES: it puts the two functions 1360 replaced back to their 525 and 555
-- bodies. Nothing else.
--
-- WHAT IT DELIBERATELY DOES NOT DO: it does not drop work_requests.why_text. The released
-- client selects that column. WorkRequestRepository.latest() reads
-- `id, account_type, service, display_name, status, rejection_reason, why_text` from
-- public.work_requests, and that one call feeds the "work with us" form, the pending and
-- cancel views and the approval popup. Dropping the column makes that select a 42703 and
-- those four screens stop loading for every member until a new build reaches the stores, and
-- a released build cannot be uninstalled. An orphan column nothing reads is harmless; a
-- dropped one is a broken read path. So the column, its CHECK constraint and every value in
-- it stay.
--
-- THE HONEST CONSEQUENCE: the schema is therefore not returned to its pre-1360 shape. This is
-- a partial undo. That is the right direction to be partial in - re-adding a column later is a
-- no-op, dropping one is the change nobody can take back.
--
-- THE LOUD FAILURE IS DELIBERATE. The build that ships with 1360 sends `p_why`. After this
-- file runs, submit_area_admin_request takes five arguments again, and PostgREST answers a
-- named parameter the function does not have with "could not find the function in the schema
-- cache" (PGRST202), so submissions from that build fail immediately and visibly instead of
-- being accepted and silently discarded. A rollback may fail loudly; it may never fail
-- silently. An earlier draft of this file carried a six-argument shim that accepted p_why and
-- dropped it, which would have told the applicant their answer was recorded when it was not.
--
-- THIS ROLLBACK IS ONLY VALID BEFORE THE BUILD THAT SENDS p_why SHIPS. Once that build is in
-- the stores, this file would leave every submission failing: the database cannot be brought
-- back under a client that asks for an argument the restored function does not take. After
-- that point the way to undo 1360 is a forward migration that keeps accepting p_why, not this
-- file.
--
-- THE RESTORED STATE IS THE PRE-1360 STATE: one signature, not two. Two overloads with
-- identical types in the non-defaulted positions make every call that does not supply all six
-- arguments ambiguous. Measured on PostgreSQL 16 with both signatures present: a four-argument
-- call and a five-argument call each raise "function ... is not unique" (42725), and only a
-- six-argument call resolves. A six-argument shim cannot even be created against the restored
-- five-argument function, because its own body's five-argument call is the ambiguous one and
-- validation fails. The four-argument shape is the one supabase/tests/525_area_admin_test.sql
-- uses, so a rollback that restored both signatures would leave a database that suite cannot
-- run against. The six-argument signature is therefore dropped and not recreated, and a call
-- that omits contact_phone resolves exactly as it did before 1360.
--
-- The functions are dropped rather than replaced for the same reason 1360 drops them: a
-- changed argument list would leave both signatures behind, and a changed RETURNS TABLE is a
-- changed return type. Grants are re-applied.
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

-- ------------------------------- the detail function: the 555 body, which does not return why_text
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
