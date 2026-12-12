-- 1360: work_requests.why_text - the applicant's own words, asked once on the
-- fourth "اعمل معنا" door (area admin / مدير تشغيل منطقة).
--
-- The fourth account type itself shipped in 525; nothing here re-creates the
-- CHECK value, the region and terms columns, the decide branch or the type
-- label. This migration adds one nullable column and threads it through the
-- two functions that write and read a request.
--
-- * Nullable on purpose: no existing constraint touches the column, so every
--   row already in the table stays valid and older clients keep working. It is
--   NOT added to work_requests_area_admin_fields (525:36-39): the why is a
--   request, not a requirement, and a stranger must not be locked out by it.
-- * Capped at 600 characters after btrim because it renders inside a Flutter
--   sheet on the reviewer screen - not because anything renders it as markup.
--   Do not "improve" this into a rich-text field.
-- * submit_area_admin_request is DROPPED and recreated with p_why rather than
--   overloaded: with both a five- and a six-argument signature PostgREST
--   refuses a call that omits p_why as ambiguous ("could not choose the best
--   candidate function"), which would break every caller. Its grant did NOT
--   survive the drop: the five-argument function was on Postgres's default,
--   EXECUTE to PUBLIC, which includes anon. The block below issues an explicit
--   REVOKE from PUBLIC and anon and an explicit GRANT to authenticated, so this
--   file TIGHTENS that ACL rather than preserving it. That tightening is
--   intended: a work request is a signed-in action.
-- * get_work_request_detail gains why_text in RETURNS TABLE. A changed return
--   type is a changed function, so it is dropped and recreated, and its
--   REVOKE/GRANT (555:233-234) re-applied - the block below carries both.
-- * submit_work_request is NOT touched: it carries an md5 pre-image pin at
--   555:41-44, and the other three account types do not ask for a why.
-- * Both bodies carry an md5 pre-image pin read from production as
--   md5(pg_get_functiondef(oid)), the shape 555:39-57 uses. A drifted body is
--   refused rather than replaced; a database where this file already ran is
--   skipped with a NOTICE. The guard also stops the migration when the
--   signatures or the region column are missing.
--
-- No BEGIN/COMMIT: the applier wraps the batch.

-- ---------------------------------------------------------------- the column
ALTER TABLE public.work_requests ADD COLUMN IF NOT EXISTS why_text text;
ALTER TABLE public.work_requests DROP CONSTRAINT IF EXISTS work_requests_why_len;
ALTER TABLE public.work_requests ADD CONSTRAINT work_requests_why_len
  CHECK (why_text IS NULL OR char_length(btrim(why_text)) BETWEEN 1 AND 600);

-- ------------------------------------------------------- the pre-image pin
-- Both functions below are DROPPED and recreated from the text this file carries. If either
-- body drifted in production, that replacement silently installs a body nobody reviewed - and
-- the migration still reports success, which is worse than the defect it fixes. These digests
-- were read from production as md5(pg_get_functiondef(oid)), the same shape 555:39-57 uses for
-- submit_work_request, and they are the only thing that says the body being overwritten is the
-- body this file was written against.
--
--   public.submit_area_admin_request(text,text,uuid,text,text)  md5 92b77f5ab1d9662fa1c1e65a6d0e3797  length 3468
--   public.get_work_request_detail(uuid)                        md5 c213bdf4666d06c37c090594c986a72b  length 1149
--
-- Fail-closed by construction: a constant that is empty, malformed or still a placeholder
-- RAISES. There is no branch in which an unfilled pin compares against nothing and passes.
-- A database where this file already ran is skipped with a NOTICE, not re-pinned: the
-- installed body carries the change, so there is nothing left to protect.
DO $g$
DECLARE
  c_area      constant text    := '92b77f5ab1d9662fa1c1e65a6d0e3797';
  c_area_len  constant integer := 3468;
  c_detail    constant text    := 'c213bdf4666d06c37c090594c986a72b';
  c_detail_len constant integer := 1149;
  v_def text;
  v_md5 text;
BEGIN
  IF c_area !~ '^[0-9a-f]{32}$' OR c_detail !~ '^[0-9a-f]{32}$'
     OR c_area_len < 1 OR c_detail_len < 1 THEN
    RAISE EXCEPTION '1360 aborted: the pre-image pin constants are not filled in (% / %, % / %)',
      c_area, c_area_len, c_detail, c_detail_len;
  END IF;

  -- submit_area_admin_request. The five-argument signature is the one 525 created and the one
  -- production serves; the six-argument one exists only after this file has run.
  IF to_regprocedure('public.submit_area_admin_request(text,text,uuid,text,text)') IS NULL THEN
    IF to_regprocedure('public.submit_area_admin_request(text,text,uuid,text,text,text)') IS NOT NULL THEN
      RAISE NOTICE '1360: submit_area_admin_request already carries p_why; pre-image pin skipped';
    ELSE
      RAISE EXCEPTION '1360 aborted: neither signature of submit_area_admin_request exists - 525 has not run';
    END IF;
  ELSE
    v_def := pg_get_functiondef('public.submit_area_admin_request(text,text,uuid,text,text)'::regprocedure);
    IF position('p_why' in v_def) > 0 THEN
      RAISE NOTICE '1360: submit_area_admin_request already carries p_why; pre-image pin skipped';
    ELSE
      v_md5 := md5(v_def);
      IF v_md5 <> c_area OR length(v_def) <> c_area_len THEN
        RAISE EXCEPTION '1360 refused: the installed submit_area_admin_request is not the pinned pre-image (md5 % length %, pinned md5 % length %). Refusing to replace a body this file was not written against.',
          v_md5, length(v_def), c_area, c_area_len;
      END IF;
    END IF;
  END IF;

  -- get_work_request_detail. Its signature does not change, only its RETURNS TABLE, so the
  -- already-applied world is recognised by the column this file adds, not by the signature.
  IF to_regprocedure('public.get_work_request_detail(uuid)') IS NULL THEN
    RAISE EXCEPTION '1360 aborted: get_work_request_detail(uuid) is missing - 555 has not run';
  END IF;
  v_def := pg_get_functiondef('public.get_work_request_detail(uuid)'::regprocedure);
  IF position('why_text' in v_def) > 0 THEN
    RAISE NOTICE '1360: get_work_request_detail already returns why_text; pre-image pin skipped';
  ELSE
    v_md5 := md5(v_def);
    IF v_md5 <> c_detail OR length(v_def) <> c_detail_len THEN
      RAISE EXCEPTION '1360 refused: the installed get_work_request_detail is not the pinned pre-image (md5 % length %, pinned md5 % length %). Refusing to replace a body this file was not written against.',
        v_md5, length(v_def), c_detail, c_detail_len;
    END IF;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'work_requests'
       AND column_name = 'region_id'
  ) THEN
    RAISE EXCEPTION '1360 aborted: work_requests.region_id is missing - 525 has not run';
  END IF;
END
$g$;

-- ------------------------------------------------- submit_area_admin_request
-- Replaced, not overloaded (see the header). Everything except p_why and the
-- why_text column is reproduced from 525:155 and is NOT byte-identical to it in two
-- places, which an earlier version of this header claimed. The terms rule below (:176-181)
-- is not 525:195-198, and the nullif(v_terms, '') at :198 is not 525's plain v_terms at
-- 525:214. Both differences
-- are deliberate and are described in the PR: with no terms version published, 525's rule
-- refuses every submission and blocks a platform that has no published terms yet, while
-- this file applies the strict rule only once a version exists, so the NULL window closes
-- itself the moment one is published. Everything else in the body is 525:155's text.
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
  v_why text := nullif(btrim(coalesce(p_why, '')), '');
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
  -- When none is published there is nothing to accept: a caller may omit the
  -- version (NULL) and the row then records NULL, which is what every reader
  -- already understands as "no terms were in force". A blank string is still
  -- refused, which is the behaviour 525's test pins.
  SELECT version INTO v_active FROM public.area_admin_terms WHERE active;
  IF v_active IS NOT NULL THEN
    IF v_terms = '' OR char_length(v_terms) > 40 OR v_terms <> v_active::text THEN
      RAISE EXCEPTION 'TERMS_REQUIRED';
    END IF;
  ELSIF p_terms_version IS NOT NULL AND (v_terms = '' OR char_length(v_terms) > 40) THEN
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
          p_id_card_path, p_region_id, nullif(v_terms, ''), now(), v_why)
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
  public.submit_area_admin_request(text, text, uuid, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION
  public.submit_area_admin_request(text, text, uuid, text, text, text)
  TO authenticated;

-- --------------------------------------------------- get_work_request_detail
-- A changed RETURNS TABLE is a changed return type, so the function is dropped
-- and recreated. The REVOKE/GRANT pair below is inside the copied block, from
-- 555:233-234.
DROP FUNCTION IF EXISTS public.get_work_request_detail(uuid);

CREATE OR REPLACE FUNCTION public.get_work_request_detail(p_id uuid)
 RETURNS TABLE(id uuid, user_id uuid, full_name text, email text, phone text,
               account_type text, service text, display_name text, contact_phone text,
               id_card_path text, driving_license_path text, trade_license_path text,
               commercial_register_path text, region_id uuid, status text,
               rejection_reason text, why_text text, decided_by uuid,
               decided_at timestamp with time zone,
               created_at timestamp with time zone, updated_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT r.id, r.user_id, u.full_name, u.email, u.phone, r.account_type, r.service,
         r.display_name, r.contact_phone, r.id_card_path, r.driving_license_path,
         r.trade_license_path, r.commercial_register_path, r.region_id, r.status,
         r.rejection_reason, r.why_text, r.decided_by, r.decided_at, r.created_at,
         r.updated_at
    FROM public.work_requests r
    JOIN public.users u ON u.id = r.user_id
   WHERE r.id = p_id
     AND auth.uid() IS NOT NULL
     AND (r.user_id = auth.uid() OR public._can_review_applications(r.region_id));
$f$;
REVOKE ALL ON FUNCTION public.get_work_request_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_work_request_detail(uuid) TO authenticated, service_role;
