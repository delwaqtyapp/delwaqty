-- 611: the verified badge grant fails for every member on prod because real
-- members rarely satisfy 477's work_request + storage document path, and
-- DOCUMENTS_INCOMPLETE blocks the grant. Per the owner (owner request via
-- WhatsApp 2026-12-02, reconfirmed by owner): when the PLATFORM OWNER grants
-- the badge, missing documents do not block the grant. Owner only - other
-- admins keep 477's document rule unchanged (_badge_missing_docs is NOT
-- touched; review #1157). A doc-less owner grant records
-- granted_without_documents_by_owner in its audit details.
-- The drawer/web decided-state guards ship in the same PR (client only).
-- Precondition pins the live set_verified_badge body (md5 of prosrc), so
-- drift aborts the migration. Re-runnable. No top-level BEGIN/COMMIT.
DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.set_verified_badge(uuid,boolean,text)'::regprocedure))
       <> 'fa528148b344391d3e8e4010a4fb0b3d'
     AND position('611:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.set_verified_badge(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '611 A0: set_verified_badge changed since review';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public.set_verified_badge(p_user_id uuid, p_grant boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE u public.users%ROWTYPE; v_missing text[]; v_without_docs boolean := false;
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
    -- 611: missing documents block everyone except the platform owner, whose
    -- doc-less grant is audited as granted_without_documents_by_owner (owner
    -- request via WhatsApp 2026-12-02, reconfirmed by owner).
    IF cardinality(v_missing) > 0 THEN
      IF NOT public._is_owner_uid(auth.uid()) THEN
        RAISE EXCEPTION 'DOCUMENTS_INCOMPLETE';
      END IF;
      v_without_docs := true;
    END IF;
  END IF;
  UPDATE public.users
     SET verified_badge = p_grant,
         verified_badge_by = CASE WHEN p_grant THEN auth.uid() ELSE NULL END,
         verified_badge_at = CASE WHEN p_grant THEN now() ELSE NULL END
   WHERE id = p_user_id;
  PERFORM public.write_audit(CASE WHEN p_grant THEN 'VERIFIED_BADGE_GRANTED' ELSE 'VERIFIED_BADGE_REVOKED' END,
    'users', p_user_id::text,
    jsonb_build_object('note', left(coalesce(p_note, ''), 200))
    || CASE WHEN p_grant AND v_without_docs THEN
         jsonb_build_object('granted_without_documents_by_owner', true,
                            'detail', 'granted without documents by owner',
                            'missing_documents', to_jsonb(v_missing))
       ELSE '{}'::jsonb END);
END
$function$;
