-- 1230_verification_reversal_reason_rollback.sql
--
-- NUMBER 1230, ALLOCATED: the keeper's ledger holds 1230 for this branch and it is
-- above master's top (1228 on 2026-12-09). It was carried as 1230 in draft. See the
-- migration header for why a file numbered below the top is silently refused.
--
-- Restores public.decide_user_verification to the body 803 installed, verbatim:
-- no reversal-reason requirement, the notification's data carrying p_reason on
-- every decision, and the VERIFICATION_DECIDED payload back to
-- {decision, reason, had_documents} with no prior_status, prior_rejection_reason
-- or reversal_reason.
--
-- It restores 803 and not 361 on purpose. 803 is the last migration before this
-- one that defines the function, so 803's body is what this file replaces, and a
-- rollback that restored an older body would ratchet 803's explicit-grant
-- requirement and account-region resolver back out while looking like a clean
-- revert. The body below is copied from
-- supabase/migrations/803_exec_grant_and_write_gates.sql, not retyped.
--
-- Signature, volatility, SECURITY DEFINER, search_path and ACL are untouched by
-- either direction: CREATE OR REPLACE keeps them.

CREATE OR REPLACE FUNCTION public.decide_user_verification(p_user_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_current text;
  v_new text;
  v_has_docs boolean;
BEGIN
  -- 803: the owner is not an admin_management row, so admit him explicitly.
  IF NOT (public.is_admin() OR public._is_owner_uid(auth.uid())) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;
  IF p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'Invalid decision';
  END IF;
  IF p_decision = 'reject'
     AND btrim(COALESCE(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Rejection requires a reason';
  END IF;

  -- 803: verification decides payout eligibility, so only an explicit grant
  -- counts; the default MEMBER_MODERATE matrix does not. The region comes from
  -- the one resolver, so a member with no region on file is country scope
  -- instead of being refused for having no region.
  IF NOT (public._is_owner_uid(auth.uid())
          OR public._has_explicit_grant(auth.uid(), 'MEMBER_MODERATE',
               public._account_region_id(p_user_id))) THEN
    RAISE EXCEPTION 'Not authorized' USING ERRCODE = '42501';
  END IF;

  SELECT verification_status,
         id_card_url IS NOT NULL AND profile_photo_url IS NOT NULL
    INTO v_current, v_has_docs
    FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;

  IF v_current NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'Verification already decided';
  END IF;

  v_new := CASE WHEN p_decision = 'approve' THEN 'approved' ELSE 'rejected' END;

  UPDATE public.users
    SET verification_status = v_new,
        rejection_reason = CASE
          WHEN p_decision = 'reject' THEN btrim(p_reason)
          ELSE NULL
        END,
        rejection_reason_at = CASE
          WHEN p_decision = 'reject' THEN now()
          ELSE NULL
        END,
        updated_at = now()
    WHERE id = p_user_id;

  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key)
  VALUES (
    p_user_id,
    CASE WHEN p_decision = 'approve' THEN 'Verification approved'
         ELSE 'Verification rejected' END,
    CASE WHEN p_decision = 'approve'
         THEN 'You can now use the platform.'
         ELSE COALESCE(btrim(p_reason), 'Please review your documents.') END,
    'verification',
    jsonb_build_object(
      'status', v_new,
      'reason', p_reason
    ),
    CASE WHEN p_decision = 'approve' THEN '/profile' ELSE '/pending-verification' END,
    'verification-decide-' || p_user_id::text || '-' || gen_random_uuid()::text
  );

  PERFORM public.write_audit(
    'VERIFICATION_DECIDED',
    'users',
    p_user_id::text,
    jsonb_build_object(
      'decision', p_decision,
      'reason', p_reason,
      'had_documents', v_has_docs
    )
  );
END;
$function$;
