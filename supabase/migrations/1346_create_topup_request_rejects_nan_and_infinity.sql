-- 1346: create_topup_request refuses a NaN or infinite amount, carried from 1266.
--
-- WHY THIS FILE EXISTS. 1266 is on master and has never run on production: production's registry
-- high-water is 1290 and 1266 has no row there, so the applier will never select it again. The
-- keeper measured the object and not the filename, and found that the body production runs is
-- 4069 characters and carries no NaN or infinity test at all. A top-up request for 'NaN' or
-- 'Infinity' is accepted there today.
--
-- WHAT IS ABSENT ON PRODUCTION: the predicate, and only the predicate. The function exists, from
-- the baseline, so nothing above the high-water fails for want of it and the absence is silent.
-- The same shape as the rest of the eight.
--
-- THE ONE EDIT TO 1266, and it is idempotence, not behaviour. 1266's guard has three branches:
-- refuse a body that is not the pinned pre-image, refuse a body that already carries the
-- predicate ("nothing to do"), and otherwise install. The second branch is right for a file that
-- applies once and wrong for a carrier, which also runs on databases where 1266 already applied.
-- Here that branch is a skip: the body already carries the predicate, so the carrier prints what
-- it found and writes nothing at all. The first branch is unchanged, so a body that is neither
-- the pre-image nor the applied body still refuses with the measured length and md5 instead of
-- being overwritten.
--
-- The replace sits inside the DO block that decides, in the shape 1242 uses for a body it
-- rewrites through EXECUTE. That is what makes "skip" mean no write rather than a
-- CREATE OR REPLACE of identical text. Everything inside it is 1266's text verbatim: the
-- function, its attributes, and the postcheck that follows, which pins the installed body at
-- stripped length 4589 / md5 0a048a545c7ef0b2547711941024eec5 on both paths.
--
-- WHAT IT DOES NOT DO: it changes no signature, grant, SECURITY DEFINER flag, search_path,
-- proof-path ownership check, idempotency path, owner notification or EXCEPTION handler. 1266
-- added three comparisons to one guard, and this file carries that and nothing else.
--
-- 1266 is the last writer of this body in the tree: `tool/sqlbody.py chain` reports it leaves
-- installed e30a03a2dbe09c41aeb3e2c7c0e88f1e / 4590, which is 1266's own post-image (stripped
-- 0a048a545c7ef0b2547711941024eec5 / 4589). So there is no later body for this carrier to
-- overwrite, and the two numbers in the postcheck are the two the chain already holds.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1346_create_topup_request_rejects_nan_and_infinity_rollback.sql

SET LOCAL lock_timeout = '10s';

DO $carrier1346$
DECLARE
  v_src text;
  v_len int;
  v_md5 text;
BEGIN
  SELECT p.prosrc INTO v_src
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1346: create_topup_request(numeric,text,text,text,text,text) is missing';
  END IF;

  -- State 2: 1266 applied here. The predicate is in the body, so there is nothing to deliver and
  -- this carrier writes nothing. A body carrying both the predicate and the old one-line guard is
  -- not a state either file can produce, so it is refused rather than waved through.
  IF position('-Infinity' in v_src) > 0 THEN
    IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_src) > 0 THEN
      RAISE EXCEPTION '1346: the body carries both the NaN/Infinity predicate and the one-line guard, which is not a state 1266 can leave. Read the body before applying this carrier';
    END IF;
    RAISE NOTICE '1346: create_topup_request already refuses NaN and both infinities (stripped length %, md5 %). 1266 applied on this database; this carrier installs nothing.',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
    RETURN;
  END IF;

  -- State 1: the body 1266 was written against. Same pin, same tolerance, same message as 1266,
  -- because it is the same body.
  v_len := length(v_src);
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1346 pre-image: length %, md5 %', v_len, v_md5;

  IF v_len NOT BETWEEN 4069 AND 4071 OR v_md5 <> '1f92b3307d4ac0e5b7191a9b091e6285' THEN
    RAISE EXCEPTION '1346: create_topup_request is not the body this carrier was written against (live length %, md5 %) - re-pin', v_len, v_md5;
  END IF;
  IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_src) = 0 THEN
    RAISE EXCEPTION '1346: the guard this carrier replaces is not in the body - re-pin';
  END IF;

  EXECUTE $install1346$
CREATE OR REPLACE FUNCTION public.create_topup_request(p_amount numeric, p_payment_method text DEFAULT 'instapay'::text, p_transfer_reference text DEFAULT NULL::text, p_proof_path text DEFAULT NULL::text, p_message text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid    uuid := auth.uid();
  v_region uuid;
  v_snap   jsonb;
  v_id     uuid;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 1266: numeric has two values that are neither null nor <= 0, so the old
  -- one-line guard could not fire on them. 'NaN' <= 0 is FALSE, not NULL: NaN sorts
  -- above every number, so the comparison is false and the guard does not fire.
  -- 'Infinity' <= 0 is false for the same reason, and only the numeric(12,2) column
  -- refuses it, as a raw column error out of a SECURITY DEFINER function.
  IF p_amount IS NULL
     OR p_amount = 'NaN'::numeric
     OR p_amount = 'Infinity'::numeric
     OR p_amount = '-Infinity'::numeric
     OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_payment_method NOT IN ('instapay','vodafone_cash','bank_transfer','cash','other') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_METHOD');
  END IF;

  -- Proof-path ownership: a requester may only reference a proof object in their
  -- OWN folder (first path segment == auth.uid()). This prevents attaching
  -- another user's (or a non-existent) transfer proof to your own request and
  -- presenting it to the Owner as evidence of YOUR deposit.
  IF p_proof_path IS NOT NULL AND p_proof_path <> ''
     AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM v_uid::text THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PROOF_PATH_FORBIDDEN');
  END IF;

  -- Idempotency: reuse an existing pending request with the same key instead of
  -- creating a duplicate (protects against double-tap / client retry).
  IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
    SELECT id INTO v_existing
      FROM public.topup_requests
     WHERE account_id = v_uid AND idempotency_key = p_idempotency_key
       AND status = 'pending'
     LIMIT 1;
    IF v_existing IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_EXISTS', 'id', v_existing, 'status', 'pending');
    END IF;
  END IF;

  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = v_uid LIMIT 1;

  -- Snapshot the Owner-managed platform receivers as the where-to-send
  -- reference on the request.
  SELECT receiver_data INTO v_snap FROM (
    SELECT jsonb_build_object('source', 'platform', 'receivers',
      COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'id', a.id, 'method_type', a.method_type, 'display_name', a.display_name,
        'account_name', a.account_name, 'account_number', a.account_number,
        'wallet_number', a.wallet_number)) FROM public.platform_receiving_accounts a
        WHERE a.is_active), '[]'::jsonb)) AS receiver_data
  ) sub;

  INSERT INTO public.topup_requests
    (account_id, region_id, amount, currency, receiver_admin_id,
     receiver_wallet_snapshot, payment_method, transfer_reference, proof_path, message,
     idempotency_key)
  VALUES
    (v_uid, v_region, p_amount, 'EGP', NULL, v_snap,
     p_payment_method, p_transfer_reference, p_proof_path, p_message,
     p_idempotency_key)
  RETURNING id INTO v_id;

  -- Notify every Owner that a new top-up request is pending approval (the Owner
  -- is the only actor who can approve). Without this the Owner would only learn
  -- of new requests by manually refreshing an admin page.
  INSERT INTO public.notifications (user_id, title, body, type, data)
  SELECT u.id, 'New top-up request', 'A top-up request for ' || p_amount::text
           || ' ' || 'EGP' || ' is pending your approval.',
         'topup_request_pending',
         jsonb_build_object('topup_request_id', v_id, 'amount', p_amount,
           'account_id', v_uid, 'deep_link', '/admin/wallet/topups')
    FROM public.users u
   WHERE u.role = 'owner';

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'id', v_id, 'status', 'pending');
EXCEPTION
  WHEN unique_violation THEN
    -- A concurrent identical submission won the race. Reuse the existing row
    -- instead of failing — atomic dedup (double-tap / concurrent retry).
    IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
      SELECT id INTO v_existing
        FROM public.topup_requests
       WHERE account_id = v_uid AND idempotency_key = p_idempotency_key
       ORDER BY created_at ASC
       LIMIT 1;
      IF v_existing IS NOT NULL THEN
        RETURN jsonb_build_object('ok', true, 'code', 'ALREADY_EXISTS',
          'id', v_existing, 'status', 'pending');
      END IF;
    END IF;
    RAISE;
END;
$function$;
$install1346$;
  RAISE NOTICE '1346: installed 1266''s predicate: NULL, NaN, +Infinity, -Infinity and <= 0 are refused with INVALID_AMOUNT';
END
$carrier1346$;

DO $post$
DECLARE
  v_prosrc text;
  v_secdef boolean;
  v_cfg    text[];
BEGIN
  SELECT p.prosrc, p.prosecdef, p.proconfig
    INTO v_prosrc, v_secdef, v_cfg
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1266: the function is gone after the replace';
  END IF;
  IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '1266: the old guard is still in the body';
  END IF;
  IF position('NaN' in v_prosrc) = 0 OR position('-Infinity' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1266: the NaN/Infinity predicate is not in the body';
  END IF;
  IF NOT v_secdef THEN
    RAISE EXCEPTION '1266: create_topup_request lost SECURITY DEFINER';
  END IF;
  IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE c LIKE 'search_path=%') THEN
    RAISE EXCEPTION '1266: create_topup_request lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_topup_request(numeric,text,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1266: authenticated lost EXECUTE - this file changes no grant';
  END IF;

  -- Both sides pinned, the way 1246 does it: the body this file installs is named by its own
  -- digest, so a replace that ran and wrote something else fails here instead of being
  -- certified by the NOTICE below. Both numbers are taken from the stripped body, the shape
  -- the pre-image pin uses: measuring length on the raw body and the digest on the stripped
  -- one is how the first head of this file came to refuse the body it was written against.
  IF length(rtrim(v_prosrc, E'\n')) <> 4589
     OR md5(rtrim(v_prosrc, E'\n')) <> '0a048a545c7ef0b2547711941024eec5' THEN
    RAISE EXCEPTION '1266 postcheck: the installed body is stripped length %, md5 %, not 4589 / 0a048a545c7ef0b2547711941024eec5',
      length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n'));
  END IF;
  RAISE NOTICE '1266 post-image: stripped length %, md5 % (raw prosrc length %)',
    length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n')), length(v_prosrc);
  RAISE NOTICE '1266: create_topup_request refuses NULL, NaN, +Infinity, -Infinity and <= 0 with INVALID_AMOUNT';
END
$post$;
