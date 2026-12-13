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
--   are; the changes are the refusal, the two places that wrote round(p_amount, 2)
--   now writing the amount (the same figure once the refusal has passed), and the
--   replay lookup moving ahead of the amount checks for the reason below.
--
-- THE DRIFT GUARD
--   md5(prosrc) of the live five-argument body as 535 leaves it, measured on a
--   local PostgreSQL 16 by installing the file's own text:
--     5a817bc6e29149d6baab70cccf0a7796  (1974 characters)
--   A body that does not match aborts this file by name before anything is
--   replaced, so a later patch to the same function is a refusal and not a
--   silent overwrite.
--
--   For the next file that patches this body, what this file installs, measured the
--   same way by installing it:
--     36e8fe16bd61c8951bffce9802feacc7  (2888 characters)
--
-- THE DIRECT-INSERT DOOR, AND WHY THIS FILE ADDS NO CHECK ON IT
--   The function is not the only way in: service_role can insert a row directly,
--   and an earlier draft of this file closed that door with
--   CHECK (amount = round(amount, 2)) NOT VALID on merchant_commission_topups.amount.
--   That constraint cannot refuse anything, because 533:83 declares the column
--   numeric(12,2) and PostgreSQL applies the column's type before it evaluates any
--   constraint on that column. Measured on a local PostgreSQL 16 against the
--   column as 533 declares it, with that CHECK in place:
--     insert 10.005   -> no error, stored 10.01
--     insert 10.004   -> no error, stored 10.00
--     insert 10.006   -> no error, stored 10.01
--     insert 10.0055  -> no error, stored 10.01
--     rows in the table where amount <> round(amount, 2): 0, and no insert can
--     ever produce one, because the type has already made it false.
--   The same CHECK on a bare numeric column raises 23514 for 10.005, which is what
--   made the earlier draft look correct on a harness that had built the column as
--   bare numeric. The shipping column is numeric(12,2), so the CHECK was a promise
--   the type keeps for it: decoration, and it said "refused" where the truth is
--   "rounded". It is not added here. What this file does instead:
--     * the refusal lives in the function, which compares the caller's own value
--       to its two-decimal form before the column can coerce it;
--     * the column carries a COMMENT stating that it rounds and where the refusal
--       lives, so the fact is in the database and not only in this header.
--   A CHECK that genuinely refuses at that door would need the raw text of the
--   caller's value, which means a text column with an explicit cast or a change to
--   the column's type. Both are redesigns of a live money column, and neither is
--   what this file is for. If that refusal is ever wanted, it is its own migration
--   and it starts by reading the table.
--
-- THE REPLAY, DECIDED
--   The idempotency lookup now runs before the amount checks. A key that was
--   accepted before this file existed may sit on a row whose amount arrived with
--   three decimals and was rounded by the column; a client retrying that request
--   must get the stored row back, not AMOUNT_NOT_TWO_DECIMALS. Two reasons: the
--   stored row is the answer to a request that was accepted, and the rule this file
--   adds governs what may be created, not what may be read back; and a replay that
--   answers with a refusal is a replay that invites the client to send the request
--   again under a fresh key, which is how one transfer becomes two pending requests
--   and, on approval, two credits. Idempotency keys exist to make replays safe, so
--   the replay wins. The merchant row is locked before the lookup, as in 535, so two
--   concurrent replays still serialize instead of both inserting.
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
  IF v_key IS NOT NULL AND char_length(v_key) NOT BETWEEN 8 AND 64 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_KEY');
  END IF;
  -- the lock and the replay come before the amount checks: a key that was accepted
  -- before this file existed answers with its stored row, not with a refusal, so a
  -- retry cannot turn one transfer into two pending requests (see the header).
  PERFORM 1 FROM public.merchants WHERE id = v_m FOR UPDATE;
  IF v_key IS NOT NULL THEN
    SELECT id INTO v_id FROM public.merchant_commission_topups WHERE merchant_id = v_m AND idempotency_key = v_key;
    IF v_id IS NOT NULL THEN RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true); END IF;
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount > 1000000 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  -- 1052: two decimals, refused rather than rounded. A top-up is money in, so a
  -- rounded top-up is a merchant who transferred one figure and was credited
  -- another. Same code, same reasoning and the same wording as 1032 on the payout
  -- pair: the amount is compared to its own two-decimal value, so 10.005 and
  -- 10.0055 are refused and 10.00 and 10.5 are not. This comparison sees the
  -- caller's value; merchant_commission_topups.amount cannot, because it is
  -- numeric(12,2) and the type rounds before any constraint on it is evaluated.
  IF p_amount <> round(p_amount, 2) THEN
    -- The code travels with the sentence. 1032 refuses the same figure from
    -- merchant_request_payout with the same code and a message, and a screen that gets the
    -- code alone has nothing to show but a generic failure. Two shapes of one refusal is how
    -- the next person copies the wrong one.
    RETURN jsonb_build_object('ok', false, 'code', 'AMOUNT_NOT_TWO_DECIMALS',
      'message', 'Amounts are in piastres: the amount must have at most two decimal places.');
  END IF;
  IF p_proof_path IS NOT NULL AND p_proof_path <> '' AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM auth.uid()::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_PROOF');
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

-- the direct-insert door: the type is what acts there, so the column says so
COMMENT ON COLUMN public.merchant_commission_topups.amount IS
$c$1052: numeric(12,2) rounds an over-precision value on the way in, before any constraint on this column can see it - a direct insert of 10.005 is stored as 10.01 and raises nothing. That is a rounding, not a refusal, and no CHECK on this column can change it; 1052 deliberately adds none. The refusal for clients lives in public.merchant_request_commission_topup, which compares the caller's amount to its own two-decimal form (AMOUNT_NOT_TWO_DECIMALS) before the column coerces it. A direct service_role insert is rounded.$c$;

DO $post$
DECLARE
  v_def text;
BEGIN
  SELECT pg_get_functiondef('public.merchant_request_commission_topup(numeric,text,text,uuid,text)'::regprocedure) INTO v_def;
  IF position('AMOUNT_NOT_TWO_DECIMALS' in v_def) = 0 THEN
    RAISE EXCEPTION '1052 postcheck: the refusal is not in the installed body';
  END IF;
  -- The code alone leaves a screen with nothing to show, and 1032 answers the same figure
  -- with the same code and a sentence. A body that returns the code bare is the older shape.
  IF position('the amount must have at most two decimal places' in v_def) = 0 THEN
    RAISE EXCEPTION '1052 postcheck: the amount refusal returns a code with no message; 1032 returns the same code with a sentence and a screen showing this one has nothing to display';
  END IF;
  IF position('VALUES (v_m, round(p_amount, 2)' in v_def) > 0 THEN
    RAISE EXCEPTION '1052 postcheck: the installed body still rounds the amount on insert';
  END IF;
  IF position('AMOUNT_NOT_TWO_DECIMALS' in v_def) < position('''duplicate''' in v_def) THEN
    RAISE EXCEPTION '1052 postcheck: the amount refusal is evaluated before the idempotency replay; a retry of an accepted key would be refused instead of answered with its stored row';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_attribute a
                  WHERE a.attrelid = 'public.merchant_commission_topups'::regclass
                    AND a.attname = 'amount'
                    AND a.atttypid = 'numeric'::regtype
                    AND a.atttypmod = ((12 << 16) | 2) + 4) THEN
    RAISE EXCEPTION '1052 postcheck: merchant_commission_topups.amount is no longer numeric(12,2). This file documents that the column type is what rounds a direct insert, so a widened column changes the answer and the direct-insert door needs re-reading.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_description d
                   JOIN pg_attribute a ON a.attrelid = d.objoid AND a.attnum = d.objsubid
                  WHERE d.objoid = 'public.merchant_commission_topups'::regclass
                    AND a.attname = 'amount'
                    AND position('1052' in d.description) > 0) THEN
    RAISE EXCEPTION '1052 postcheck: the amount column carries no comment saying that the type rounds and where the refusal lives';
  END IF;
END
$post$;
