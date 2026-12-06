-- 873: only a customer can submit an ID-card verification.
--
-- WHY. submit_customer_id_verification (578) checks that the caller is an active
-- account and nothing else, so a merchant, provider or captain could queue an ID
-- photo into the owner's verification queue. The flow is the CUSTOMER account
-- verification; a merchant or provider is verified by their operating review
-- (users.verification_status through the document review), and a captain by the
-- 790 onboarding. A non-customer submission therefore produced a decision the
-- owner could only reject: 872 grants the badge to customers only, so the
-- approval would verify the row and change nothing on the account.
--
-- WHAT. One guard, mirroring submit_work_request's eligibility check: the caller
-- must be role='customer' and user_type='customer'. Everything else in the
-- function is the 578 body unchanged - the path checks, the file existence
-- check, one pending per customer, the ALREADY_VERIFIED refusal, the owner
-- notification, the audit row.
--
-- WHO CAN REACH IT, BEFORE AND AFTER. Narrowing only. Before: any active account
-- could call it. After: only an active customer. Nobody gains anything, and no
-- new code path or grant appears. A merchant, provider or captain who already
-- has a pending row is not touched by this migration; only new submissions are
-- refused.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regprocedure('public.submit_customer_id_verification(text)') IS NULL
     OR to_regclass('public.customer_id_verifications') IS NULL THEN
    RAISE EXCEPTION '873 aborted: 578 objects missing';
  END IF;
  IF position('only customer accounts can verify'
              in pg_get_functiondef('public.submit_customer_id_verification(text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '873 aborted: submit_customer_id_verification already carries the 873 guard';
  END IF;
  IF position('ALREADY_VERIFIED'
              in pg_get_functiondef('public.submit_customer_id_verification(text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '873 aborted: submit_customer_id_verification is not the 578 body';
  END IF;
END
$a0$;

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
  -- 873: this flow verifies a CUSTOMER account. A merchant, provider or captain
  -- has their own operating review; letting them queue an ID photo here only put
  -- a decision in front of the owner that could grant nothing.
  IF NOT EXISTS (SELECT 1 FROM public.users
                  WHERE id = v_uid AND role = 'customer' AND user_type = 'customer') THEN
    RAISE EXCEPTION 'NOT_ELIGIBLE: only customer accounts can verify by ID card';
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
