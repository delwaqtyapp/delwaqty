-- 873 rollback: restore the 578 submit_customer_id_verification body verbatim.
--
-- This returns the flow to "any active account can queue an ID photo", which is
-- the state 873 was written to correct. Apply only to undo 873.
--
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

-- The restore runs inside the same block as the check that the live body is the
-- 873 one and the check that the restored body is the 578 one.

-- submit_customer_id_verification: the customer-only guard comes back out.
DO $r873$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public.submit_customer_id_verification(text)') IS NULL THEN
    RAISE EXCEPTION 'r873: public.submit_customer_id_verification(text) is missing, nothing restored';
  END IF;
  v_def := pg_get_functiondef('public.submit_customer_id_verification(text)'::regprocedure);
  IF position('only customer accounts can verify' in v_def) = 0 THEN
    RAISE EXCEPTION 'r873: the live body is not the one this rollback undoes (no % in it), nothing restored', 'only customer accounts can verify';
  END IF;
  EXECUTE $ddl$CREATE OR REPLACE FUNCTION public.submit_customer_id_verification(p_id_card_path text)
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
$ddl$;
  v_def := pg_get_functiondef('public.submit_customer_id_verification(text)'::regprocedure);
  IF position('only customer accounts can verify' in v_def) > 0 THEN
    RAISE EXCEPTION 'r873 postcheck: the restored body still carries %', 'only customer accounts can verify';
  END IF;
  IF position('NOT_ELIGIBLE: only active accounts can verify' in v_def) = 0 THEN
    RAISE EXCEPTION 'r873 postcheck: the restored body lost %', 'NOT_ELIGIBLE: only active accounts can verify';
  END IF;
END $r873$;
