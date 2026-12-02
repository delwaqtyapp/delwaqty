CREATE OR REPLACE FUNCTION public._badge_missing_docs(p_user_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.set_verified_badge(p_user_id uuid, p_grant boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$
;
