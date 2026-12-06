-- 872: approving an ID card actually verifies the account.
--
-- WHY. decide_id_verification (578) sets customer_id_verifications.status to
-- 'verified' and notifies the customer "حسابك اتوثق", and nothing else changes.
-- The badge the app draws is users.verified_badge (app_shell.dart:537 and :749,
-- read from the row at supabase_profile_data_source.dart:28-36), and no path
-- could set it for a customer: set_verified_badge (611 body) requires
-- role IN ('driver','merchant','provider'). So an approved customer was told he
-- was verified while his profile stayed exactly as it was.
--
-- WHAT.
--   1. set_verified_badge accepts one more case: a customer whose
--      customer_id_verifications row is 'verified'. Nothing else about the
--      function moves - the owner/VERIFICATION_GRANT gate, the active and
--      non-anonymized and verification_status='approved' conditions, the
--      document rule and its 611 owner exception, the audit row, all unchanged.
--   2. decide_id_verification (578 body, owner-only) grants the badge through
--      set_verified_badge when the applicant is a customer, after the row is
--      verified. If the grant raises, the decision rolls back with it.
--   3. notify_user_account_changes (496) skips the generic badge notification
--      when app.suppress_badge_notification is 'on', so one approval does not
--      send two notifications. The decision's own "حسابك اتوثق" stays the
--      customer-facing message; no new string is added anywhere.
--
-- users.verification_status IS NOT TOUCHED. For a customer it is 'approved' from
-- signup (469:63-67), so writing it would be a no-op; for a merchant or provider
-- it is the operating gate (835:102 makes the auto-created store active and open
-- when it is approved, 391:170 provisions a provider, 389:34-53 the app
-- invitations), so writing it from an ID approval would hand operating access to
-- an account whose document review is still pending. A write that can only do
-- nothing or do damage does not belong here.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Before: no customer could hold the badge
-- through any path. After: exactly a customer whose ID card an owner approved,
-- and only while the row stays 'verified' and the account stays active, approved
-- and non-anonymized (480 clears the badge when any of those moves). Nobody else
-- gains anything: the set of accounts that can be badged grows by one narrow
-- case, and the set of people who can badge does not change at all -
-- decide_id_verification is still owner-only, and routing the write through
-- set_verified_badge keeps _can_grant_verified_badge (owner, or an active admin
-- holding an explicit VERIFICATION_GRANT) in front of it. If the decision is
-- ever widened to admins, that gate comes with it.
--
-- NOT CHANGED, reported separately: submit_customer_id_verification does not
-- check the role, so a merchant or provider can submit a customer ID
-- verification today. With this migration such a decision verifies the row and
-- grants no badge, which is today's behaviour for them.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public.set_verified_badge(uuid,boolean,text)') IS NULL
     OR to_regprocedure('public.decide_id_verification(uuid,text,text)') IS NULL
     OR to_regprocedure('public.notify_user_account_changes()') IS NULL
     OR to_regclass('public.customer_id_verifications') IS NULL THEN
    RAISE EXCEPTION '872 aborted: required objects missing';
  END IF;
  IF position('customer_id_verifications'
              in pg_get_functiondef('public.set_verified_badge(uuid,boolean,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '872 aborted: set_verified_badge already carries the 872 case';
  END IF;
  IF position('REVIEW_INCOMPLETE'
              in pg_get_functiondef('public.set_verified_badge(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '872 aborted: set_verified_badge is not the 611 body';
  END IF;
  IF position('app.suppress_badge_notification'
              in pg_get_functiondef('public.notify_user_account_changes()'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '872 aborted: the 496 trigger already carries the suppression';
  END IF;
END
$a0$;

-- 1. set_verified_badge: the one customer case, patched in place so the 611 body
--    cannot drift from what this migration reviewed.
DO $b0$
DECLARE
  v_def text := pg_get_functiondef('public.set_verified_badge(uuid,boolean,text)'::regprocedure);
  v_old text := $q$    IF u.role NOT IN ('driver', 'merchant', 'provider') OR u.account_status <> 'active'
       OR u.anonymized_at IS NOT NULL OR u.verification_status <> 'approved' THEN
      RAISE EXCEPTION 'REVIEW_INCOMPLETE';
    END IF;$q$;
  v_new text := $q$    -- 872: a customer is eligible once his ID card is verified; the operating
    -- roles keep the 611 rule unchanged.
    IF NOT (
         (u.role IN ('driver', 'merchant', 'provider') AND u.account_status = 'active'
          AND u.anonymized_at IS NULL AND u.verification_status = 'approved')
         OR (u.role = 'customer' AND u.account_status = 'active'
             AND u.anonymized_at IS NULL AND u.verification_status = 'approved'
             AND EXISTS (SELECT 1 FROM public.customer_id_verifications v
                          WHERE v.user_id = u.id AND v.status = 'verified'))
       ) THEN
      RAISE EXCEPTION 'REVIEW_INCOMPLETE';
    END IF;$q$;
  n int;
BEGIN
  n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF n <> 1 THEN
    RAISE EXCEPTION '872 aborted: the eligibility block appears % times in set_verified_badge (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END
$b0$;

-- 2. decide_id_verification: the approval is what verifies the account.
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
  -- 872: an approved ID card is what verifies a customer's account. The badge is
  -- written by set_verified_badge, so it keeps one gate, one writer and one audit
  -- row (VERIFIED_BADGE_GRANTED next to this decision's ID_VERIFICATION_VERIFIED).
  -- Customers only: a merchant, provider or captain who reaches this flow keeps
  -- today's behaviour, because their badge is gated by their operating review
  -- (users.verification_status), not by an ID photo. If set_verified_badge raises,
  -- the whole decision rolls back: no verified row without a badge.
  IF EXISTS (SELECT 1 FROM public.users u WHERE u.id = v.user_id AND u.role = 'customer') THEN
    -- this decision already sends its own notification; suppress the generic one
    PERFORM set_config('app.suppress_badge_notification', 'on', true);
    PERFORM public.set_verified_badge(v.user_id, true, 'ID verification ' || v.id::text);
    PERFORM set_config('app.suppress_badge_notification', '', true);
  END IF;
  INSERT INTO public.notifications(user_id, title, body, type, data, deep_link, idempotency_key, audience, send_push)
  VALUES (v.user_id, 'حسابك اتوثق', 'بطاقتك اتقبلت وحسابك بقى موثق.', 'account',
          jsonb_build_object('verification_id', v.id, 'status', 'verified'),
          '/profile', 'id-verification-decided-' || v.id::text, 'customer', true);
  PERFORM public.write_audit('ID_VERIFICATION_VERIFIED', 'customer_id_verifications', v.id::text,
    jsonb_build_object('user', v.user_id::text));
END;
$function$;

-- 3. one approval, one notification: the 496 trigger skips the generic badge
--    message while the decision sends its own.
DO $c0$
DECLARE
  v_def text := pg_get_functiondef('public.notify_user_account_changes()'::regprocedure);
  v_old text := $q$    IF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge THEN$q$;
  v_new text := $q$    IF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge
       AND coalesce(current_setting('app.suppress_badge_notification', true), '') <> 'on' THEN$q$;
  n int;
BEGIN
  n := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF n <> 1 THEN
    RAISE EXCEPTION '872 aborted: the badge branch appears % times in notify_user_account_changes (expected 1)', n;
  END IF;
  EXECUTE replace(v_def, v_old, v_new);
END
$c0$;
