-- 1052_commission_topup_two_decimals.sql
--
-- WHAT THIS IS
--   1032 refuses an amount that carries more than two decimals on the merchant
--   payout pair, and its header names the wallet top-up path as the place the same
--   codebase rounds instead: 533:467 wrote round(p_amount, 2). 535 re-emitted that
--   function with an idempotency key and kept the rounding, so the live body still
--   does it. One of the two paths had to give way; a top-up is money in, and a
--   rounded top-up is a merchant who transferred one figure and was credited
--   another. This file makes the top-up refuse by name, with 1032's code, rather
--   than round.
--
-- WHICH FUNCTION IT PATCHES
--   public.merchant_request_commission_topup(numeric, text, text, uuid, text) -
--   the five-argument form 535 installed at 535:56 after dropping the four-argument
--   one at 535:55. That is the only form in the tree, so a file guarding the
--   four-argument signature would find nothing, abort on its own guard and deliver
--   none of the refusal below. The body is re-emitted whole from 535's, so the
--   merchant resolution, the idempotency replay, the TOO_MANY_PENDING rule, the
--   proof-path ownership check and the owner notification are preserved as they
--   are; the only changes are the refusal, and the two places that wrote
--   round(p_amount, 2) now write the amount, which is the same figure once the
--   refusal has passed.
--
-- THE DRIFT GUARD
--   md5(prosrc) of the live five-argument body as 535 leaves it, measured on a
--   local PostgreSQL 16 by installing the file's own text:
--     5a817bc6e29149d6baab70cccf0a7796  (1974 characters)
--   A body that does not match aborts this file by name before anything is
--   replaced, so a later patch to the same function is a refusal and not a
--   silent overwrite.
--
-- WHY A CHECK AS WELL
--   The function is not the only way in: service_role can insert a row directly.
--   merchant_commission_topups.amount gets a CHECK that it equals its own
--   two-decimal value. It is added NOT VALID because this file cannot read
--   production to know whether an existing row already breaks it, and a VALIDATED
--   constraint that fails on old rows would block the whole chain for a defect
--   that only matters from now on. NOT VALID still enforces every new row and
--   every update; validating it is a separate, deliberate step once someone has
--   read the table.
--
-- Apply order: after 535. Depends on nothing else, changes no signature.
-- Rollback: supabase/rollback/1052_commission_topup_two_decimals_rollback.sql

DO $guard$
DECLARE
  v_md5 text;
BEGIN
  IF to_regprocedure('public.merchant_request_commission_topup(numeric,text,text,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '1052: the five-argument merchant_request_commission_topup is absent; 535 creates it';
  END IF;
  SELECT md5(p.prosrc) INTO v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure;
  IF v_md5 <> '5a817bc6e29149d6baab70cccf0a7796' THEN
    RAISE EXCEPTION '1052 aborted: merchant_request_commission_topup is not the body 535 installed (md5 % is not the pinned 5a817bc6e29149d6baab70cccf0a7796). Patch the body that is there instead of overwriting it.', v_md5;
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.merchant_request_commission_topup(p_amount numeric, p_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL, p_merchant_id uuid DEFAULT NULL, p_idempotency_key text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_m uuid; v_code text; v_id uuid; v_key text := NULLIF(btrim(COALESCE(p_idempotency_key, '')), '');
BEGIN
  SELECT m_id, m_code INTO v_m, v_code FROM public._direct_resolve_merchant(p_merchant_id);
  IF v_m IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', v_code); END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  -- 1052: two decimals, refused rather than rounded. A top-up is money in, so a
  -- rounded top-up is a merchant who transferred one figure and was credited
  -- another. Same code, same reasoning and the same wording as 1032 on the payout
  -- pair: the amount is compared to its own two-decimal value, so 10.005 and
  -- 10.0055 are refused and 10.00 and 10.5 are not.
  IF p_amount <> round(p_amount, 2) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_NOT_TWO_DECIMALS');
  END IF;
  IF v_key IS NOT NULL AND char_length(v_key) NOT BETWEEN 8 AND 64 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KEY');
  END IF;
  IF p_proof_path IS NOT NULL AND p_proof_path <> '' AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
  END IF;
  PERFORM 1 FROM public.merchants WHERE id = v_m FOR UPDATE;
  IF v_key IS NOT NULL THEN
    SELECT id INTO v_id FROM public.merchant_commission_topups WHERE merchant_id = v_m AND idempotency_key = v_key;
    IF v_id IS NOT NULL THEN RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true); END IF;
  END IF;
  IF (SELECT count(*) FROM public.merchant_commission_topups WHERE merchant_id = v_m AND status = 'pending') >= 5 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOO_MANY_PENDING');
  END IF;
  INSERT INTO public.merchant_commission_topups (merchant_id, amount, reference, proof_path, requested_by, idempotency_key)
  VALUES (v_m, p_amount, left(p_reference, 120), left(p_proof_path, 300), auth.uid(), v_key)
  RETURNING id INTO v_id;
  INSERT INTO public.notifications (user_id, title, body, type, data, priority, send_push)
  SELECT u.id, 'طلب شحن رصيد عمولة من تاجر', 'تاجر طلب شحن رصيد العمولة ' || p_amount::text || ' جنيه.',
         'commission_topup_request', jsonb_build_object('topup_id', v_id), 'normal', true
    FROM public.users u WHERE u.role = 'owner';
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

-- the direct-insert door, closed for new rows
DO $chk$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_topups'::regclass
                    AND conname = 'merchant_commission_topups_amount_two_decimals') THEN
    ALTER TABLE public.merchant_commission_topups
      ADD CONSTRAINT merchant_commission_topups_amount_two_decimals
      CHECK (amount = round(amount, 2)) NOT VALID;
  END IF;
END
$chk$;

DO $post$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure) INTO v_def;
  IF position('AMOUNT_NOT_TWO_DECIMALS' in v_def) = 0 THEN
    RAISE EXCEPTION '1052 postcheck: the refusal is not in the installed body';
  END IF;
  IF position('VALUES (v_m, round(p_amount, 2)' in v_def) > 0 THEN
    RAISE EXCEPTION '1052 postcheck: the installed body still rounds the amount on insert';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.merchant_commission_topups'::regclass
                    AND conname = 'merchant_commission_topups_amount_two_decimals') THEN
    RAISE EXCEPTION '1052 postcheck: the two-decimal CHECK is missing';
  END IF;
END
$post$;
