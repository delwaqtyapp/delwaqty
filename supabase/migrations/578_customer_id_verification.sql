-- 578 (PR4 DB): a customer attaches their national ID photo to verify the
-- account. Optional, one active request per customer, with a clear status:
-- no row = not submitted, pending = under review, verified, rejected (with a
-- reason, resubmission allowed). Reuses the private identity-documents bucket
-- (<uid>/verification/... uploads), the existing own-folder storage policies
-- and the admin review area of the work-with-us applications.
--
--   * customer_id_verifications: the request rows. RLS on, all client access
--     through the RPCs below; the customer sees only their own row.
--   * submit_customer_id_verification(path): validates the path is the
--     caller's own folder and the file really exists in the private bucket,
--     refuses a second pending request or a resubmit after verified, and
--     notifies every active owner (high priority, deep-linked to the review
--     area), like 555 does for work requests.
--   * my_id_verification(): the caller's latest row (drives the status item).
--   * list_id_verifications / get_id_verification_detail: the review list,
--     gated per-customer region + MEMBER_VIEW_DOCUMENTS (parity with the
--     identity_documents_admin_scoped_read storage policy on the image).
--     Every admin-side detail open writes an ID_VERIFICATION_VIEWED audit.
--   * decide_id_verification: owner-only for now (mirrors decide_work_request;
--     widening later is one line). Reject requires a reason. Both decisions
--     notify the customer and write an audit row.
--   * _identity_doc_locked now also locks a file referenced by a pending or
--     verified verification, so a member cannot delete or overwrite the photo
--     while it is under review or accepted (478 extended; note the marker).
--
-- A0: table absent, helpers present, _identity_doc_locked is the 481 shape.

DO $a0$
DECLARE
  v_md5 text;
BEGIN
  SELECT md5(prosrc) INTO v_md5 FROM pg_proc
   WHERE oid = to_regprocedure('public._identity_doc_locked(text)');
  IF to_regclass('public.customer_id_verifications') IS NOT NULL THEN
    RAISE EXCEPTION '578 aborted: customer_id_verifications already exists';
  END IF;
  IF to_regclass('public.work_requests') IS NULL
     OR to_regprocedure('public._work_request_path_ok(text,uuid)') IS NULL
     OR to_regprocedure('public._work_request_file_exists(text)') IS NULL
     OR to_regprocedure('public._storage_doc_admin_scope(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '578 aborted: work-request/scope helpers missing (405/474/555 not applied?)';
  END IF;
  IF position($s$'pending', 'approved', 'rejected'$s$ in pg_get_functiondef('public._identity_doc_locked(text)'::regprocedure)) = 0
     OR position('customer_id_verifications' in pg_get_functiondef('public._identity_doc_locked(text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '578 aborted: _identity_doc_locked is not the 481 shape; md5(prosrc)=%', v_md5;
  END IF;
END
$a0$;

CREATE TABLE public.customer_id_verifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  id_card_path text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'rejected', 'cancelled')),
  rejection_reason text,
  decided_by uuid,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT customer_id_verifications_reject_reason
    CHECK (status <> 'rejected' OR btrim(coalesce(rejection_reason, '')) <> '')
);
CREATE UNIQUE INDEX customer_id_verifications_one_pending_per_user
  ON public.customer_id_verifications (user_id) WHERE status = 'pending';
CREATE INDEX customer_id_verifications_status_created
  ON public.customer_id_verifications (status, created_at DESC);
COMMENT ON TABLE public.customer_id_verifications IS
  '578: customer account verification by national ID photo. Optional; the customer sees only their own row.';

ALTER TABLE public.customer_id_verifications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customer_id_verifications FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.customer_id_verifications TO service_role;

-- 478 extended: a pending or verified verification locks its file too.
CREATE OR REPLACE FUNCTION public._identity_doc_locked(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT EXISTS (
    SELECT 1 FROM public.work_requests w
     WHERE w.user_id = auth.uid()
       AND w.status IN ('pending', 'approved', 'rejected')
       AND p_name IN (w.id_card_path, w.driving_license_path, w.trade_license_path, w.commercial_register_path))
  OR EXISTS ( -- 578
    SELECT 1 FROM public.customer_id_verifications v
     WHERE v.user_id = auth.uid()
       AND v.status IN ('pending', 'verified')
       AND v.id_card_path = p_name);
$f$;
REVOKE ALL ON FUNCTION public._identity_doc_locked(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._identity_doc_locked(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.submit_customer_id_verification(p_id_card_path text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
  v_owner uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users
                  WHERE id = v_uid AND account_status = 'active' AND anonymized_at IS NULL) THEN
    RAISE EXCEPTION 'NOT_ELIGIBLE: only active accounts can verify';
  END IF;
  IF NOT public._work_request_path_ok(p_id_card_path, v_uid)
     OR substring(p_id_card_path from 38) NOT LIKE 'verification/%' THEN
    RAISE EXCEPTION 'INVALID_PATH';
  END IF;
  IF NOT public._work_request_file_exists(p_id_card_path) THEN
    RAISE EXCEPTION 'FILE_NOT_FOUND';
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_id_verifications
              WHERE user_id = v_uid AND status = 'verified') THEN
    RAISE EXCEPTION 'ALREADY_VERIFIED';
  END IF;
  BEGIN
    INSERT INTO public.customer_id_verifications(user_id, id_card_path)
    VALUES (v_uid, p_id_card_path)
    RETURNING id INTO v_id;
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'ALREADY_PENDING: a verification is already under review';
  END;

  FOR v_owner IN
    SELECT u.id FROM public.users u
     WHERE u.role = 'owner' AND u.account_status = 'active'
  LOOP
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, sender_id, priority, send_push)
    VALUES (v_owner, 'طلب توثيق حساب جديد',
            'عميل عايز يوثق حسابه ببطاقته ومحتاج مراجعتك.',
            'account',
            jsonb_build_object('verification_id', v_id, 'status', 'pending'),
            '/admin/work-requests?tab=id-verifications&id=' || v_id::text,
            'id-verification-new-' || v_id::text || '-' || v_owner::text,
            v_uid, 'high', true)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END LOOP;

  RETURN v_id;
END;
$function$;
REVOKE ALL ON FUNCTION public.submit_customer_id_verification(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_customer_id_verification(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.my_id_verification()
 RETURNS TABLE(status text, rejection_reason text, created_at timestamptz, decided_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT v.status, v.rejection_reason, v.created_at, v.decided_at
    FROM public.customer_id_verifications v
   WHERE v.user_id = auth.uid()
   ORDER BY v.created_at DESC
   LIMIT 1;
$f$;
REVOKE ALL ON FUNCTION public.my_id_verification() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_id_verification() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.list_id_verifications(p_status text DEFAULT 'pending')
 RETURNS TABLE(id uuid, user_id uuid, full_name text, phone text, id_card_path text,
               status text, rejection_reason text, created_at timestamptz)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT v.id, v.user_id, u.full_name, u.phone, v.id_card_path,
         v.status, v.rejection_reason, v.created_at
    FROM public.customer_id_verifications v
    JOIN public.users u ON u.id = v.user_id
   WHERE (p_status IS NULL OR p_status = 'all' OR v.status = p_status)
     AND public._storage_doc_admin_scope(v.user_id, 'MEMBER_VIEW_DOCUMENTS')
   ORDER BY v.created_at DESC
   LIMIT 200;
$f$;
REVOKE ALL ON FUNCTION public.list_id_verifications(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_id_verifications(text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_id_verification_detail(p_id uuid)
 RETURNS TABLE(id uuid, user_id uuid, full_name text, phone text, id_card_path text,
               status text, rejection_reason text, decided_by uuid,
               decided_at timestamptz, created_at timestamptz)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
BEGIN
  SELECT v.user_id INTO v_owner
    FROM public.customer_id_verifications v
   WHERE v.id = p_id;
  -- Audit every admin-side open of an ID detail (the image itself is behind
  -- the same gate in storage); the customer's own opens stay unaudited.
  IF v_owner IS NOT NULL AND v_owner <> auth.uid()
     AND public._storage_doc_admin_scope(v_owner, 'MEMBER_VIEW_DOCUMENTS') THEN
    PERFORM public.write_audit('ID_VERIFICATION_VIEWED', 'customer_id_verifications',
      p_id::text, jsonb_build_object('user', v_owner::text));
  END IF;
  RETURN QUERY
  SELECT v.id, v.user_id, u.full_name, u.phone, v.id_card_path, v.status,
         v.rejection_reason, v.decided_by, v.decided_at, v.created_at
    FROM public.customer_id_verifications v
    JOIN public.users u ON u.id = v.user_id
   WHERE v.id = p_id
     AND (v.user_id = auth.uid()
          OR public._storage_doc_admin_scope(v.user_id, 'MEMBER_VIEW_DOCUMENTS'));
END;
$function$;
REVOKE ALL ON FUNCTION public.get_id_verification_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_id_verification_detail(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.decide_id_verification(p_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v public.customer_id_verifications%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN RAISE EXCEPTION 'Invalid decision'; END IF;
  IF p_decision = 'reject' AND btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;
  SELECT * INTO v FROM public.customer_id_verifications WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Verification not found'; END IF;
  -- Decisions are owner-only for now, mirroring decide_work_request.
  IF NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  IF v.status <> 'pending' THEN RAISE EXCEPTION 'Verification already decided'; END IF;

  IF p_decision = 'reject' THEN
    UPDATE public.customer_id_verifications
       SET status = 'rejected', rejection_reason = btrim(p_reason),
           decided_by = auth.uid(), decided_at = now(), updated_at = now()
     WHERE id = v.id;
    INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
    VALUES (v.user_id, 'تعذر توثيق حسابك', btrim(p_reason), 'account',
            jsonb_build_object('verification_id', v.id, 'status', 'rejected'),
            '/profile', 'id-verification-decided-' || v.id::text, 'customer', true);
    PERFORM public.write_audit('ID_VERIFICATION_REJECTED', 'customer_id_verifications', v.id::text,
      jsonb_build_object('reason', btrim(p_reason)));
    RETURN;
  END IF;

  UPDATE public.customer_id_verifications
     SET status = 'verified', decided_by = auth.uid(), decided_at = now(), updated_at = now()
   WHERE id = v.id;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (v.user_id, 'حسابك اتوثق', 'بطاقتك اتقبلت وحسابك بقى موثق.', 'account',
          jsonb_build_object('verification_id', v.id, 'status', 'verified'),
          '/profile', 'id-verification-decided-' || v.id::text, 'customer', true);
  PERFORM public.write_audit('ID_VERIFICATION_VERIFIED', 'customer_id_verifications', v.id::text,
    jsonb_build_object('user', v.user_id::text));
END;
$function$;
REVOKE ALL ON FUNCTION public.decide_id_verification(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decide_id_verification(uuid, text, text) TO authenticated, service_role;
