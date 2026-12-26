-- Rollback for 1432: puts the three functions back to their pre-1432 shapes.
--
-- 1432 added work_requests.why_text and gave it a reader: submit_area_admin_request
-- gained p_why (a new argument list), and list_work_requests / get_work_request_detail
-- each gained why_text as a last column (a new return type). CREATE OR REPLACE cannot
-- change a return type, so each of those two has to be dropped first; the third is
-- dropped because the five-argument and six-argument forms would otherwise both be
-- callable, and the five-argument one inserts an area_admin row with no reason.
--
-- THE COLUMN AND ITS LENGTH CONSTRAINT STAY; THE AREA_ADMIN REQUIREMENT DOES NOT.
-- why_text is nullable and leaving it costs nothing, while dropping it destroys text a
-- real person typed into a form. work_requests_area_admin_why is a different thing: it
-- demands a non-empty why_text on every area_admin row, and the five-argument function
-- this rollback restores inserts an area_admin row without one. NOT VALID does not save
-- it - PostgreSQL enforces a NOT VALID constraint against subsequent inserts and updates
-- - so keeping it would make every "اعمل معنا" submission fail on a check violation,
-- which the client renders as its generic upload failure. A rollback that leaves the
-- feature broken is not a rollback: the column stays, and the constraint that makes the
-- restored function impossible does not.
--
-- Each DROP and its CREATE sit inside one DO block as two EXECUTEs: under plain psql a
-- top-level DROP commits on its own, and a CREATE that failed afterwards would leave the
-- function gone with nothing to put it back. 659 is the worked example of the shape.
--
-- Run as the migration owner (postgres), through scripts/run_rollback.sh. No top-level
-- BEGIN/COMMIT, no psql meta-commands.

-- ------------------------------------------------------------------ pre-state
DO $a0$
BEGIN
  ASSERT to_regprocedure('public.submit_area_admin_request(text, text, uuid, text, text, text)') IS NOT NULL,
    'rollback: 1432 is not applied - the six-argument submit_area_admin_request is missing';
  ASSERT position('why_text' in
           pg_get_function_result('public.list_work_requests(text)'::regprocedure)) > 0,
    'rollback: 1432 is not applied - list_work_requests does not return why_text';
  ASSERT position('why_text' in
           pg_get_function_result('public.get_work_request_detail(uuid)'::regprocedure)) > 0,
    'rollback: 1432 is not applied - get_work_request_detail does not return why_text';
END
$a0$;

-- --------------------------------------------- does anything still call them?
-- docs/DEFINITION_DRIFT.md section 5: PostgreSQL does not record a PL/pgSQL body's
-- dependency on another function (pg_proc.prosrc is text), so a DROP has nothing to
-- check against and a body outside this file would survive it and break at runtime.
-- A dependency check by name is the only check available; it reads comments as code,
-- so a false positive means reading the caller rather than trusting this line.
DO $callers$
DECLARE
  v_callers text;
BEGIN
  SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY p.oid::regprocedure::text)
    INTO v_callers
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname NOT IN ('submit_area_admin_request', 'list_work_requests', 'get_work_request_detail')
     AND (p.prosrc ILIKE '%submit_area_admin_request%'
       OR p.prosrc ILIKE '%list_work_requests%'
       OR p.prosrc ILIKE '%get_work_request_detail%');
  IF v_callers IS NOT NULL THEN
    RAISE EXCEPTION 'rollback 1432 refused: these functions still name one this rollback drops: %. '
      'Nothing records that dependency in pg_proc, so they would break at runtime after the drop. '
      'The migration that created them has to be rolled back first.', v_callers;
  END IF;
END
$callers$;

-- -------------------------- the constraint the restored function cannot satisfy
-- Dropped before the function comes back, so there is no window in which the five-argument
-- function exists and the constraint refuses what it writes. The length constraint is a
-- different constraint and stays: it bounds what a person typed, and nothing the restored
-- functions write can violate it.
DO $whycheck$
BEGIN
  EXECUTE 'ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_area_admin_why';
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.work_requests'::regclass
                AND conname = 'work_requests_area_admin_why') THEN
    RAISE EXCEPTION '1432 rollback: work_requests_area_admin_why survived the drop';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.work_requests'::regclass
                    AND conname = 'work_requests_why_text_length') THEN
    RAISE EXCEPTION '1432 rollback: work_requests_why_text_length is gone; it is meant to stay';
  END IF;
END
$whycheck$;

-- --------------------------------------------------- submit_area_admin_request
DO $a1$
BEGIN
  EXECUTE 'DROP FUNCTION public.submit_area_admin_request(text, text, uuid, text, text, text)';
  EXECUTE $c$
CREATE FUNCTION public.submit_area_admin_request(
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
  $c$;
END
$a1$;

-- ------------------------------------------------------- list_work_requests
DO $a2$
BEGIN
  EXECUTE 'DROP FUNCTION public.list_work_requests(text)';
  EXECUTE $c$
CREATE FUNCTION public.list_work_requests(p_status text DEFAULT 'pending')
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
  $c$;
END
$a2$;

-- -------------------------------------------------- get_work_request_detail
DO $a3$
BEGIN
  EXECUTE 'DROP FUNCTION public.get_work_request_detail(uuid)';
  EXECUTE $c$
CREATE FUNCTION public.get_work_request_detail(p_id uuid)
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
  $c$;
END
$a3$;

-- ------------------------------------------------------------------- grants
REVOKE ALL ON FUNCTION public.submit_area_admin_request(text, text, uuid, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_area_admin_request(text, text, uuid, text, text)
  TO authenticated;

REVOKE ALL ON FUNCTION public.list_work_requests(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_work_requests(text) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.get_work_request_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_work_request_detail(uuid) TO authenticated, service_role;

-- ---------------------------------------------------------------- postcheck
DO $post$
BEGIN
  IF to_regprocedure('public.submit_area_admin_request(text, text, uuid, text, text)') IS NULL THEN
    RAISE EXCEPTION '1432 rollback: the five-argument submit_area_admin_request did not come back';
  END IF;
  IF to_regprocedure('public.submit_area_admin_request(text, text, uuid, text, text, text)') IS NOT NULL THEN
    RAISE EXCEPTION '1432 rollback: the six-argument submit_area_admin_request is still callable';
  END IF;
  IF position('why_text' in pg_get_function_result('public.list_work_requests(text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1432 rollback: list_work_requests still returns why_text';
  END IF;
  IF position('why_text' in pg_get_function_result('public.get_work_request_detail(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1432 rollback: get_work_request_detail still returns why_text';
  END IF;
  -- the data stays: the column is nullable and dropping it would destroy what people wrote
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'work_requests' AND column_name = 'why_text') THEN
    RAISE EXCEPTION '1432 rollback: why_text was dropped; it is meant to stay';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.work_requests'::regclass
                AND conname = 'work_requests_area_admin_why') THEN
    RAISE EXCEPTION '1432 rollback: work_requests_area_admin_why is still there; the restored five-argument function cannot insert an area_admin row past it';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.work_requests'::regclass
                    AND conname = 'work_requests_why_text_length') THEN
    RAISE EXCEPTION '1432 rollback: work_requests_why_text_length is gone; it is meant to stay';
  END IF;

  -- AND WRITE A ROW THE WAY THE RESTORED FUNCTION WRITES ONE. A postcheck that asserts a
  -- signature came back tests the shape of the restore, not the restore: this file passed
  -- check_rollback_file.py and its own postcheck while every submission would have failed
  -- on a check constraint. The probe below performs the exact INSERT the restored function
  -- performs - an area_admin row with no why_text - inside a subtransaction that is always
  -- rolled back, and a check violation is fatal.
  --
  -- It probes the INSERT rather than calling the function because the function cannot reach
  -- its INSERT in this session: it raises 'Not authorized' when auth.uid() is null, which is
  -- true for the migration owner, so a call would only ever prove that the authorization
  -- guard runs. The write is what the constraint decides, so the write is what is probed.
  BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.users
                    WHERE role = 'customer' AND account_status = 'active')
       OR NOT EXISTS (SELECT 1 FROM public.regions WHERE is_active) THEN
      RAISE NOTICE '1432 rollback: the probe could not run - this database has no active customer or no active region, so this run proves the constraint is absent but not that the write lands';
    ELSE
      INSERT INTO public.work_requests (user_id, account_type, service, display_name,
               id_card_path, region_id, terms_version, terms_accepted_at)
      SELECT u.id, 'area_admin', 'area_admin', 'rollback probe', 'probe/none.png',
             g.id, 'probe', now()
        FROM (SELECT id FROM public.users
               WHERE role = 'customer' AND account_status = 'active' LIMIT 1) u,
             (SELECT id FROM public.regions WHERE is_active LIMIT 1) g;
      IF NOT FOUND THEN
        -- cannot happen once the EXISTS guard above passes, and it is here because a probe
        -- that reports success without writing is the defect this postcheck exists to catch
        RAISE NOTICE '1432 rollback: the probe wrote no row although an active customer and an active region exist - the write is not proven';
      ELSE
        RAISE EXCEPTION 'rollback_probe_done' USING ERRCODE = 'PZ001';
      END IF;
    END IF;
  EXCEPTION
    WHEN check_violation THEN
      RAISE EXCEPTION '1432 rollback: an area_admin row with no why_text is refused by a check constraint; the rollback has left the submission path broken';
    WHEN SQLSTATE 'PZ001' THEN
      RAISE NOTICE '1432 rollback: an area_admin row with no why_text was written and accepted, as the restored five-argument function needs';
    WHEN OTHERS THEN
      RAISE NOTICE '1432 rollback: the probe insert did not complete (SQLSTATE %: %), so this run proves the constraint is absent but not that the write lands', SQLSTATE, SQLERRM;
  END;
END
$post$;

-- ------------------------------------------------------------------- record
-- The registry row for 1432 stays after this rollback, so this table is the only
-- place that says the change is gone. why_text stays on purpose (see the header).
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1432', 'rolled back 1432: the three pre-1432 function signatures are restored, work_requests.why_text and its length constraint are kept so no applicant text is destroyed, and work_requests_area_admin_why is dropped because the restored five-argument function cannot insert an area_admin row past it')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
