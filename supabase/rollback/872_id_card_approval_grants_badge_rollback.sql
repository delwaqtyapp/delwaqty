-- 872 rollback: restore the 611 set_verified_badge, the 578
-- decide_id_verification and the 496 notify_user_account_changes bodies verbatim.
--
-- This returns an approved ID card to "the row says verified and nothing else
-- changes", which is the state 872 was written to correct. Apply only to undo
-- 872; it grants and revokes nothing.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- Each restore runs inside the same block as the check that the live body is
-- the 872 one and the check that the restored body is the pre-872 one: a raise
-- on its own would not stop the restore when the file runs without ON_ERROR_STOP.

-- set_verified_badge: the customer case comes back out, the 611 refusal stays.
DO $r872a$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.set_verified_badge(uuid,boolean,text)') IS NULL THEN
    RAISE EXCEPTION 'r872a: public.set_verified_badge(uuid,boolean,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.set_verified_badge(uuid,boolean,text)'::regprocedure);
  IF position('customer_id_verifications' in v_def) = 0 THEN
    RAISE EXCEPTION 'r872a: the live body is not the one this rollback undoes (no % in it), nothing restored', 'customer_id_verifications';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.set_verified_badge(p_user_id uuid, p_grant boolean, p_note text DEFAULT NULL::text)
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
$ddl$;
  v_def := pg_get_functiondef('public.set_verified_badge(uuid,boolean,text)'::regprocedure);
  IF position('customer_id_verifications' in v_def) > 0 THEN
    RAISE EXCEPTION 'r872a postcheck: the restored body still carries %', 'customer_id_verifications';
  END IF;
  IF position('REVIEW_INCOMPLETE' in v_def) = 0 THEN
    RAISE EXCEPTION 'r872a postcheck: the restored body lost %', 'REVIEW_INCOMPLETE';
  END IF;
END $r872a$;

-- decide_id_verification: the approval stops writing the badge, its own notice stays.
DO $r872b$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.decide_id_verification(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION 'r872b: public.decide_id_verification(uuid,text,text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.decide_id_verification(uuid,text,text)'::regprocedure);
  IF position('set_verified_badge' in v_def) = 0 THEN
    RAISE EXCEPTION 'r872b: the live body is not the one this rollback undoes (no % in it), nothing restored', 'set_verified_badge';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.decide_id_verification(p_id uuid, p_decision text, p_reason text DEFAULT NULL::text)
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
$ddl$;
  v_def := pg_get_functiondef('public.decide_id_verification(uuid,text,text)'::regprocedure);
  IF position('set_verified_badge' in v_def) > 0 THEN
    RAISE EXCEPTION 'r872b postcheck: the restored body still carries %', 'set_verified_badge';
  END IF;
  IF position('ID_VERIFICATION_VERIFIED' in v_def) = 0 THEN
    RAISE EXCEPTION 'r872b postcheck: the restored body lost %', 'ID_VERIFICATION_VERIFIED';
  END IF;
END $r872b$;

-- notify_user_account_changes: the suppression goes, the generic badge notice stays.
DO $r872c$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.notify_user_account_changes()') IS NULL THEN
    RAISE EXCEPTION 'r872c: public.notify_user_account_changes() is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.notify_user_account_changes()'::regprocedure);
  IF position('app.suppress_badge_notification' in v_def) = 0 THEN
    RAISE EXCEPTION 'r872c: the live body is not the one this rollback undoes (no % in it), nothing restored', 'app.suppress_badge_notification';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.notify_user_account_changes() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  v_stamp text := to_char(clock_timestamp(), 'YYYYMMDDHH24MISSUS');
BEGIN
  BEGIN
    IF NEW.anonymized_at IS NOT NULL OR NEW.account_status IS DISTINCT FROM 'active' THEN
      RETURN NEW;
    END IF;
    IF NEW.role IS DISTINCT FROM OLD.role AND NEW.role IS NOT NULL
       AND NOT (OLD.role = 'customer' AND EXISTS (
             SELECT 1 FROM public.work_requests w
              WHERE w.user_id = NEW.id AND w.status = 'pending' AND w.account_type = NEW.role)) THEN
      -- (an approved work request already sends its own notice)
      PERFORM public._notify_user(NEW.id,
        U&'\062A\0645 \062A\063A\064A\064A\0631 \0646\0648\0639 \062D\0633\0627\0628\0643',
        U&'\0646\0648\0639 \062D\0633\0627\0628\0643 \0627\0644\0622\0646: ' || CASE NEW.role
      WHEN 'customer' THEN U&'\0639\0645\064A\0644'
      WHEN 'merchant' THEN U&'\062A\0627\062C\0631'
      WHEN 'driver' THEN U&'\0633\0627\0626\0642'
      WHEN 'provider' THEN U&'\0645\0632\0648\062F \062E\062F\0645\0629'
      WHEN 'delivery' THEN U&'\0645\0646\062F\0648\0628 \062A\0648\0635\064A\0644'
      WHEN 'admin' THEN U&'\0645\0634\0631\0641'
      WHEN 'owner' THEN U&'\0645\0627\0644\0643'
      ELSE U&'\062C\062F\064A\062F' END || U&'.',
        U&'Your account type changed',
        'Your account type is now: ' || CASE NEW.role
      WHEN 'customer' THEN U&'customer'
      WHEN 'merchant' THEN U&'merchant'
      WHEN 'driver' THEN U&'driver'
      WHEN 'provider' THEN U&'service provider'
      WHEN 'delivery' THEN U&'delivery courier'
      WHEN 'admin' THEN U&'admin'
      WHEN 'owner' THEN U&'owner'
      ELSE 'new' END || '.',
        'account', 'user', NEW.id, 'role_changed', NULL, 'acct-role-' || NEW.id::text || '-' || v_stamp);
    END IF;
    IF NEW.verified_badge IS DISTINCT FROM OLD.verified_badge THEN
      IF COALESCE(NEW.verified_badge, false) THEN
        PERFORM public._notify_user(NEW.id,
          U&'\0645\0628\0631\0648\0643\060C \062D\0633\0627\0628\0643 \0645\0648\062B\0651\0642 \2705', U&'\062A\0645 \0645\0646\062D\0643 \0639\0644\0627\0645\0629 \0627\0644\062A\0648\062B\064A\0642 \0639\0644\0649 \062D\0633\0627\0628\0643.',
          U&'Congratulations, you are verified \2705', 'The verified badge was added to your account.',
          'account', 'user', NEW.id, 'badge_granted', NULL, 'acct-badge-on-' || NEW.id::text || '-' || v_stamp);
      ELSIF COALESCE(OLD.verified_badge, false) THEN
        PERFORM public._notify_user(NEW.id,
          U&'\062A\0645 \0625\0632\0627\0644\0629 \0639\0644\0627\0645\0629 \0627\0644\062A\0648\062B\064A\0642', U&'\062A\0645 \0625\0632\0627\0644\0629 \0639\0644\0627\0645\0629 \0627\0644\062A\0648\062B\064A\0642 \0645\0646 \062D\0633\0627\0628\0643. \0631\0627\062C\0639 \0645\0633\062A\0646\062F\0627\062A\0643 \0623\0648 \062A\0648\0627\0635\0644 \0645\0639 \0627\0644\062F\0639\0645.',
          U&'Verified badge removed', 'The verified badge was removed from your account. Review your documents or contact support.',
          'account', 'user', NEW.id, 'badge_revoked', NULL, 'acct-badge-off-' || NEW.id::text || '-' || v_stamp);
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  RETURN NEW;
END $$;
$ddl$;
  v_def := pg_get_functiondef('public.notify_user_account_changes()'::regprocedure);
  IF position('app.suppress_badge_notification' in v_def) > 0 THEN
    RAISE EXCEPTION 'r872c postcheck: the restored body still carries %', 'app.suppress_badge_notification';
  END IF;
  IF position('acct-badge-on-' in v_def) = 0 THEN
    RAISE EXCEPTION 'r872c postcheck: the restored body lost %', 'acct-badge-on-';
  END IF;
END $r872c$;
