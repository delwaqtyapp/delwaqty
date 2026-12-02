-- 599: the verified badge could never be granted on prod. _badge_missing_docs
-- (477) only credited documents from an approved work_request whose files still
-- exist in storage.identity-documents, but members are verified through the
-- users-table document flow (id_card_url / driving_license_url /
-- trade_license_url reviewed via decide_user_verification), so every member
-- reported every required document missing.
-- Now a required document is satisfied by EITHER of:
--   * the approved work_request path with the file still in storage (477, kept);
--   * the member's own users-table document column being non-empty
--     (commercial_register has no users column: work_request path only).
-- verification_status = 'approved' alone does NOT satisfy the document check
-- (review #1140/#1141): an approved member with no document columns and no
-- work_request files still reports missing documents, which keeps the owner
-- bypass below reachable and audited.
-- And, per the owner (owner request via WhatsApp 2026-12-02, to be
-- reconfirmed by owner): when the PLATFORM OWNER grants the badge,
-- missing documents do not block the grant. Owner only - other admins keep the
-- document check. A doc-less owner grant records
-- granted_without_documents_by_owner in its audit details.
-- Precondition pins both live bodies (md5 of prosrc), so drift aborts the
-- migration. Re-runnable. No top-level BEGIN/COMMIT.
DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._badge_missing_docs(uuid)'::regprocedure))
       <> 'bc302b88e66e2cdea86f66e475afd12d'
     AND position('599:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public._badge_missing_docs(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '599 A0: _badge_missing_docs changed since review';
  END IF;
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.set_verified_badge(uuid,boolean,text)'::regprocedure))
       <> 'fa528148b344391d3e8e4010a4fb0b3d'
     AND position('599:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.set_verified_badge(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '599 A0: set_verified_badge changed since review';
  END IF;
END $a0$;

CREATE OR REPLACE FUNCTION public._badge_missing_docs(p_user_id uuid)
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  -- 599: a required document is satisfied by the approved work_request path
  -- with the file still in storage (477), OR by the member's own users-table
  -- document column (commercial_register has none). An approved
  -- verification_status alone does not satisfy a required document
  -- (review #1140/#1141).
  WITH u AS (SELECT id, role, verification_status,
                    id_card_url, driving_license_url, trade_license_url
               FROM public.users WHERE id = p_user_id),
       w AS (SELECT * FROM public.work_requests WHERE user_id = p_user_id AND status = 'approved'
              ORDER BY decided_at DESC NULLS LAST LIMIT 1)
  SELECT coalesce(array_agg(r.doc_key ORDER BY r.doc_key), '{}'::text[])
    FROM u
    JOIN public.document_requirements r ON r.account_type = u.role AND r.required_for_badge
   WHERE NOT (CASE r.doc_key
                WHEN 'id_card' THEN btrim(coalesce(u.id_card_url, '')) <> ''
                WHEN 'driving_license' THEN btrim(coalesce(u.driving_license_url, '')) <> ''
                WHEN 'trade_license' THEN btrim(coalesce(u.trade_license_url, '')) <> ''
                ELSE false END)
     AND NOT EXISTS (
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
$function$;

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
    -- 599: missing documents block everyone except the platform owner, whose
    -- doc-less grant is audited as granted_without_documents_by_owner.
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
