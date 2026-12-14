-- 1380 rollback: restore the 1266 body of create_topup_request, the
-- 798 topup_owner_insert policy and the authenticated INSERT grant
-- verbatim - the exact pre-1380 state, lifting the customer refusal
-- on both doors. Use only together with the client flag flip
-- (kWalletTopUpEnabled) and the wallet debit landing - rolling this
-- back alone reopens the server doors while the client still hides
-- every entry.
--
-- The restored body is pinned to the 1266 post-image: stripped length
-- 4589, md5 0a048a545c7ef0b2547711941024eec5.

SET LOCAL lock_timeout = '10s';

DO $guard$
DECLARE
  v_prosrc text;
  v_pol    text;
BEGIN
  SELECT p.prosrc INTO v_prosrc
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1380 rollback: create_topup_request(numeric,text,text,text,text,text) is missing';
  END IF;
  IF position('TOPUP_DISABLED' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1380 rollback: the customer refusal is not in the body - nothing to roll back';
  END IF;
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NOT NULL THEN
    RAISE EXCEPTION '1380 rollback: topup_owner_insert exists (%) - the 1380 closed state is not live; nothing to roll back', v_pol;
  END IF;
  IF has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '1380 rollback: authenticated holds INSERT on topup_requests - the 1380 closed state is not live; nothing to roll back';
  END IF;
END
$guard$;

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

-- The 798 policy verbatim, and the INSERT grant 798's pre-image held
-- (798 header: authenticated holds INSERT on all columns).
CREATE POLICY topup_owner_insert ON public.topup_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    account_id = auth.uid()
    AND status = 'pending'
    AND reviewed_at IS NULL
    AND reviewed_by IS NULL
    AND receiver_admin_id IS NULL
    AND receiver_wallet_snapshot IS NULL
    AND rejection_reason IS NULL
  );
GRANT INSERT ON public.topup_requests TO authenticated;

DO $post$
DECLARE
  v_prosrc text;
  v_pol    text;
BEGIN
  SELECT p.prosrc INTO v_prosrc
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1380 rollback: the function is gone after the replace';
  END IF;
  IF position('TOPUP_DISABLED' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '1380 rollback: the customer refusal is still in the body';
  END IF;
  IF length(rtrim(v_prosrc, E'\n')) <> 4589
     OR md5(rtrim(v_prosrc, E'\n')) <> '0a048a545c7ef0b2547711941024eec5' THEN
    RAISE EXCEPTION '1380 rollback postcheck: the restored body is stripped length %, md5 %, not the 1266 post-image 4589 / 0a048a545c7ef0b2547711941024eec5',
      length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n'));
  END IF;
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NULL
     OR position('pending' in v_pol) = 0
     OR position('reviewed_by' in v_pol) = 0
     OR position('receiver_wallet_snapshot' in v_pol) = 0
     OR position('auth.uid()' in v_pol) = 0 THEN
    RAISE EXCEPTION '1380 rollback postcheck: topup_owner_insert is not the restored 798 form: %', coalesce(v_pol, '<missing>');
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '1380 rollback postcheck: authenticated did not regain INSERT on topup_requests';
  END IF;
  RAISE NOTICE '1380 rollback: the 1266 body, the 798 policy and the authenticated INSERT grant are restored verbatim';
END
$post$;
