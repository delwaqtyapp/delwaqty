-- 1181_verification_reversal_reason.sql
--
-- NUMBER IS PROVISIONAL: 1181 IS A LOCAL HANDLE, NOT THE NUMBER THAT SHIPS.
-- The number is assigned at merge, above the target registry's current top. The
-- applier's gate is that registry's high-water, not the newest file in the tree,
-- and a file numbered below it is refused while the applier still reports
-- success - migration 906 has sat on master for weeks never having run. Master's
-- top on 2026-12-08 is 1207 (1169, 1171, 1174, 1175, 1190, 1207), so a file
-- numbered 1181 is 26 below it and would be refused and look applied. 1207
-- itself arrived by being re-cut above the top at merge; this one is re-cut the
-- same way. Do not push this file under 1181.
--
-- The number 1181 is reserved in the ledger and checked free across all 1,310
-- remote refs (no tree claims it); 1176-1180 are each claimed on branches.
--
-- WHAT THIS FILE IS. 803's body, and only 803's body, with three additions
-- marked "1181:" below. Every migration in this tree that defines
-- public.decide_user_verification, listed before a line of it was written:
--
--   000_baseline.sql                       (the baseline body)
--   361_lab_f06_f07_f08_regional_isolation.sql:1029
--   448_db_hardening_anon_surface.sql
--   610_admin_sweep_leftovers.sql
--   803_exec_grant_and_write_gates.sql     <- the last re-emission, and the base
--
-- 803 is the authority on this function, and an earlier draft of this file was
-- built from 361's body instead: it replaced 803's explicit-grant requirement
-- with a default MEMBER_MODERATE permission check, replaced the account-region
-- resolver with the member's latest region preference, dropped the owner
-- admission at the top gate and dropped ERRCODE 42501. That is a downgrade on a
-- path that decides payout eligibility, and it is why the four authority lines
-- below are copied from 803 unchanged. A preference is not authority, and a
-- default role matrix is not an explicit grant.
--
-- WHY THIS EXISTS. Refusing a customer is a state, not a decision, and that is
-- deliberate: decide_user_verification accepts a new decision while the row is
-- 'pending' OR 'rejected' and refuses one only once it is 'approved'. A customer
-- who fixes their documents has to be approvable, and the alternative - refusing
-- to allow the reversal - would leave a direct database write as the only way to
-- undo a refusal, which is worse than the reversal.
--
-- What was missing is the "why". The refusal path requires a reason
-- ('Rejection requires a reason') and stores it; the approval path requires
-- nothing, and on approval it clears users.rejection_reason and
-- users.rejection_reason_at. So a reversal recorded who acted (the audit row's
-- actor) and when (its timestamp) and nothing about why the refusal was
-- overturned.
--
-- THE THREE ADDITIONS.
--   1. When the current status is 'rejected' and the decision is 'approve', a
--      non-empty p_reason is required and refused by name otherwise.
--   2. The VERIFICATION_DECIDED audit payload gains three keys:
--        prior_status           - 'rejected' for a reversal, 'pending' otherwise
--        prior_rejection_reason - the reason being overturned, read before the UPDATE
--        reversal_reason        - the reason given for the reversal
--   3. On approve, the notification's data carries the status only. The reversal
--      reason is an admin's explanation of why a refusal was overturned and it
--      belongs in activity_logs, not in the customer's notification row. The
--      'reason' key in that object is 803's, unchanged for a refusal, where the
--      reason is the customer-facing text; before this file an approve never
--      carried one, so that line was unreachable on the approve path until now.
--
-- A member refused before rejection_reason existed carries a NULL there. That is
-- a null in the payload, not a raised exception: the reversal must stay possible
-- for those rows, and the rule this file adds is about the reason being given
-- now, not about the reason being recoverable from the past.
--
-- WHAT IT DOES NOT DO. It does not touch the authority rule: owner admission,
-- the explicit MEMBER_MODERATE grant, the account-region resolver and ERRCODE
-- 42501 are 803's, verbatim. It still clears users.rejection_reason on approval,
-- because that field is customer-facing and an approved customer must not be
-- shown a refusal on their own profile; the history lives in activity_logs. It
-- does not require a reason for approving a customer who was never refused -
-- asking there would train admins to type "." into the box. Signature, volatility,
-- SECURITY DEFINER, search_path and grants are unchanged: CREATE OR REPLACE keeps them.
--
-- KNOWN AND UNFIXED: THE PRIOR STATE IS NOT VERSIONED. The member row is locked
-- (SELECT ... FOR UPDATE) and the status and the rejection reason are read under
-- that lock, so the audit pairs the reason given now with a refusal that is
-- accurate at write time. The lock serialises two decisions; it does not version
-- them. An approval submitted against the state the admin saw is indistinguishable
-- from one submitted after a newer refusal landed in between, so the refusal this
-- approval clears need not be the refusal the reason was written for, and the
-- record then reads as a reversal of the newer refusal explained by the older one.
-- Raised against this file by CodeRabbit on PR #1348 (2026-12-08 09:21Z); the
-- security review lane could not find the item in its own record and declined to
-- supply wording for it, so the finding is the bot's and this note is mine.
-- The fix is a compare-and-swap, not a longer lock: carry the observed prior status
-- or a version token into the call, compare it under the lock, and refuse with a
-- distinct code on mismatch so the drawer can refresh instead of retrying. That is
-- a signature change, so it is a design decision and a separate commit. The
-- approval behaviour predates this file; what this file adds is the audit pairing
-- that makes the mismatch legible. Untested: no test in this tree exercises it.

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
  v_prior_reason text;  -- 1181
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
         id_card_url IS NOT NULL AND profile_photo_url IS NOT NULL,
         rejection_reason                                   -- 1181
    INTO v_current, v_has_docs, v_prior_reason              -- 1181
    FROM public.users WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Member not found';
  END IF;

  IF v_current NOT IN ('pending', 'rejected') THEN
    RAISE EXCEPTION 'Verification already decided';
  END IF;

  -- 1181: a reversal carries a reason, the same way a refusal does. Only a
  -- reversal: an ordinary approval of a never-refused member asks for nothing.
  IF p_decision = 'approve'
     AND v_current = 'rejected'
     AND btrim(COALESCE(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'Reversing a refusal requires a reason';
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
      -- 1181: the refusal reason is the customer's to see; a reversal reason is not.
      'reason', CASE WHEN p_decision = 'reject' THEN p_reason END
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
      'had_documents', v_has_docs,
      -- 1181
      'prior_status', v_current,
      'prior_rejection_reason', CASE WHEN v_current = 'rejected' THEN v_prior_reason END,
      'reversal_reason', CASE WHEN p_decision = 'approve' AND v_current = 'rejected'
                              THEN btrim(p_reason) END
    )
  );
END;
$function$;
