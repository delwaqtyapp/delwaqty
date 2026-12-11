-- Rollback for 1346: put create_topup_request's one-line amount guard back.
--
-- 1266 installed the NaN/Infinity predicate and 1346 carries it; the rollback restores the body
-- 1266 replaced, which is 000_baseline.sql:7255-7355 and nothing after it. The text below is
-- 1266's own rollback verbatim, because the body it restores and the body it refuses to run on
-- are the same two bodies here: 1346 installs 1266's post-image (stripped length 4589, md5
-- 0a048a545c7ef0b2547711941024eec5) and restores the pre-1266 body (raw length 4069, stripped md5
-- 1f92b3307d4ac0e5b7191a9b091e6285) on both paths, the fresh chain and production.
--
-- READ THIS BEFORE RUNNING IT. After it commits, a caller can create a top-up request with
-- amount = NaN and the row is written: the owner is then asked to approve a request for an amount
-- that is not a number. That is the pre-1266 state, deliberately, and it is a hole.
--
-- Idempotent. No top-level BEGIN/COMMIT.

SET LOCAL lock_timeout = '10s';

-- The body this rollback replaces, pinned: the one 1266 installs. A rollback that runs on
-- some other body would overwrite whatever that body was with the pre-1266 one, so it
-- refuses instead. Both numbers are taken from the stripped body, which is the shape the
-- migration's own post-image pin uses.
DO $pin$
DECLARE v_len int; v_md5 text;
BEGIN
  SELECT length(rtrim(p.prosrc, E'\n')), md5(rtrim(p.prosrc, E'\n')) INTO v_len, v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_len IS DISTINCT FROM 4589 OR v_md5 IS DISTINCT FROM '0a048a545c7ef0b2547711941024eec5' THEN
    RAISE EXCEPTION '1266 rollback pins the installed body at stripped length 4589, md5 0a048a545c7ef0b2547711941024eec5 (what 1266 writes); the installed body is stripped length %, md5 %. Read the difference before rolling back.', v_len, v_md5;
  END IF;
END $pin$;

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
  IF p_amount IS NULL OR p_amount <= 0 THEN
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
DO $post$
DECLARE v_len int; v_md5 text;
BEGIN
  SELECT length(rtrim(p.prosrc, E'\n')), md5(rtrim(p.prosrc, E'\n')) INTO v_len, v_md5
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_len IS DISTINCT FROM 4068 OR v_md5 IS DISTINCT FROM '1f92b3307d4ac0e5b7191a9b091e6285' THEN
    RAISE EXCEPTION '1266 rollback: the restored body is stripped length %, md5 %, not the pre-1266 body (4068, 1f92b3307d4ac0e5b7191a9b091e6285)', v_len, v_md5;
  END IF;
  IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in (
       SELECT p.prosrc FROM pg_proc p
        WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1266 rollback: the one-line guard did not come back';
  END IF;
  RAISE WARNING '1266 rollback: a top-up request can carry a NaN amount again. This is the pre-1266 state, deliberately.';
END
$post$;
