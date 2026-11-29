-- 481: follow-ups from the 477/478 reviews.
--  * #416 (files under <uid>/verification/ stay overwritable) is NOT changed: nearly every
--    account is 'approved' in users.verification_status, so a lock keyed on it would block
--    the provider verification re-upload flow that uses upsert by design.
--  * 478 follow-up: files of a REJECTED work request could be deleted by the member. They are
--    locked together with pending and approved ones (cancelled requests stay deletable).
--  * 477 follow-up: get_verified_badge_status showed the names of missing documents to any
--    active admin. Only the owner or an admin with VERIFICATION_GRANT now sees them; other
--    admins get badge, reviewed and can_grant, and missing_documents/eligible as null.
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.
DO $a0$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public._identity_doc_locked(text)'::regprocedure) <> '481fd5719e1b9102230c9158492b8cb7' THEN
    RAISE EXCEPTION '481: pre-image changed for _identity_doc_locked';
  END IF;
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.get_verified_badge_status(uuid)'::regprocedure) <> 'ebfa4b07556141ead37c0c3be4f03129' THEN
    RAISE EXCEPTION '481: pre-image changed for get_verified_badge_status';
  END IF;
END $a0$;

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
       AND p_name IN (w.id_card_path, w.driving_license_path, w.trade_license_path, w.commercial_register_path));
$f$;

CREATE OR REPLACE FUNCTION public.get_verified_badge_status(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE u public.users%ROWTYPE; v_missing text[]; v_reviewed boolean; v_can boolean;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_active_admin_uid(auth.uid()) THEN RAISE EXCEPTION 'Not authorized'; END IF;
  SELECT * INTO u FROM public.users WHERE id = p_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
  v_can := public._can_grant_verified_badge(auth.uid());
  v_reviewed := u.role IN ('driver', 'merchant', 'provider') AND u.account_status = 'active'
                AND u.verification_status = 'approved' AND u.anonymized_at IS NULL;
  IF v_can THEN
    v_missing := public._badge_missing_docs(p_user_id);
    RETURN jsonb_build_object('badge', u.verified_badge, 'reviewed', v_reviewed,
      'missing_documents', to_jsonb(v_missing),
      'eligible', v_reviewed AND cardinality(v_missing) = 0,
      'can_grant', true);
  END IF;
  RETURN jsonb_build_object('badge', u.verified_badge, 'reviewed', v_reviewed,
    'missing_documents', NULL, 'eligible', NULL, 'can_grant', false);
END
$f$;
