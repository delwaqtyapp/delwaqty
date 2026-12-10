-- 1315_money_rpcs_reject_nan_and_infinity_rollback.sql
-- Restores the three money bodies 1315 replaced and drops the two constraints it added.
--
-- IT REFUSES ON A BODY IT DID NOT INSTALL. The precheck below requires each function to be the
-- body 1315 writes, by digest. If a later file has replaced one of them, this rollback stops
-- rather than writing a third body over it: the live body is then whatever the chain last wrote,
-- and putting an older one back is a decision, not a rollback.
--
-- THE BODIES IT RESTORES ARE THE ONES IT FOUND, carried verbatim, not re-typed. For
-- create_topup_request there are two acceptable pre-images (production carries the baseline body
-- because 1266 landed below the applied high-water; a chain build carries 1266's output), and
-- the body restored here is the baseline one. On a chain build that means this rollback puts back
-- a body 1266 wrote and then 1315 replaced, so 1266's guard is not reinstated. That is stated
-- here rather than discovered: re-running 1266 is what reinstates its exact text, and it will
-- refuse, because its own pre-image pin no longer matches. A rollback that leaves the guard gone
-- is the honest reverse of a file that replaced the guard.
--
-- THE CONSTRAINTS ARE DROPPED, NOT DISABLED. NOT VALID constraints still enforce on every new
-- row, so leaving them would mean the rollback restored the bodies and kept the rule.

DO $rpre$
DECLARE
  v_md5 text;
  v_bad text;
BEGIN
  SELECT md5(rtrim(prosrc, E'\n')) INTO v_md5 FROM pg_proc WHERE oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1d7a896918b960e9d2f986e56113c581' THEN
    RAISE EXCEPTION 'ROLLBACK_1315_REFUSED: create_topup_request is md5 %, not the body 1315 installed (1d7a896918b960e9d2f986e56113c581) - a later file has replaced it, and restoring an older body over it is a decision rather than a rollback', v_md5;
  END IF;
  SELECT md5(rtrim(prosrc, E'\n')) INTO v_md5 FROM pg_proc WHERE oid = 'public.approve_topup_request(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM '1c80b2330ba5bfbb37a5ca60e2d2322d' THEN
    RAISE EXCEPTION 'ROLLBACK_1315_REFUSED: approve_topup_request is md5 %, not the body 1315 installed (1c80b2330ba5bfbb37a5ca60e2d2322d) - a later file has replaced it', v_md5;
  END IF;
  SELECT md5(rtrim(prosrc, E'\n')) INTO v_md5 FROM pg_proc WHERE oid = 'public.approve_wallet_funding_request(uuid)'::regprocedure;
  IF v_md5 IS DISTINCT FROM 'cb3fb56f520ef22f8a0019c0ed8b4cea' THEN
    RAISE EXCEPTION 'ROLLBACK_1315_REFUSED: approve_wallet_funding_request is md5 %, not the body 1315 installed (cb3fb56f520ef22f8a0019c0ed8b4cea) - a later file has replaced it', v_md5;
  END IF;
  SELECT string_agg(c.conname, ', ') INTO v_bad FROM pg_constraint c
   WHERE c.conrelid IN ('public.topup_requests'::regclass, 'public.wallet_funding_requests'::regclass)
     AND c.conname IN ('topup_requests_amount_finite', 'wallet_funding_requests_amount_finite')
     AND c.convalidated IS TRUE;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1315_REFUSED: constraint(s) % are VALIDATED, so something ran validate on them after 1315; this rollback restores the NOT VALID state it found, and that state is gone', v_bad;
  END IF;
  RAISE NOTICE '1315 rollback precheck: all three bodies are the ones 1315 installed, both constraints still NOT VALID';
END
$rpre$;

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

CREATE OR REPLACE FUNCTION public.approve_topup_request(p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  r          public.topup_requests;
  v_wallet_id uuid;
  v_balance  numeric;
  v_after    numeric;
  v_coll_id  uuid;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 687: the owner passes; a delegate must hold FINANCIAL_TOPUP_APPROVE
  -- (in any region — the request's region is checked after the row loads).
  IF auth.uid() IS NULL OR NOT (public._is_owner_uid(auth.uid())
     OR public.has_permission('FINANCIAL_TOPUP_APPROVE', NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;

  SELECT * INTO r FROM public.topup_requests
   WHERE id = p_request_id FOR UPDATE;
  IF r IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  -- 687: a delegate approves only requests in regions their grant covers.
  IF NOT public._is_owner_uid(auth.uid())
     AND NOT public.has_permission('FINANCIAL_TOPUP_APPROVE',
           public._ops_scope_region(r.region_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_OWNER_ONLY');
  END IF;
  IF r.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', r.status);
  END IF;
  -- Owner cannot approve their own request (an Owner account filing for itself).
  IF r.account_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_APPROVAL');
  END IF;

  -- Hard idempotency: the ledger row is the single source of truth. If a credit
  -- already exists for this request, never credit again (double-approval blocked).
  IF EXISTS (SELECT 1 FROM public.regional_collections WHERE topup_request_id = r.id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_CREDITED');
  END IF;

  -- Atomic credit: lock the wallet row, compute, write, ledger.
  v_wallet_id := public._ensure_wallet(r.account_id);
  SELECT balance INTO v_balance FROM public.wallets WHERE id = v_wallet_id FOR UPDATE;
  v_after := COALESCE(v_balance, 0) + r.amount;
  UPDATE public.wallets SET balance = v_after, updated_at = now()
   WHERE id = v_wallet_id;
  INSERT INTO public.wallet_transactions
    (wallet_id, type, amount, reference_type, reference_id, description, balance_after)
  VALUES
    (v_wallet_id, 'credit', r.amount, 'topup', r.id,
     'Wallet top-up approved (request ' || r.id::text || ')', v_after);

  -- Immutable collection/credit ledger (UNIQUE topup_request_id = idempotency).
  INSERT INTO public.regional_collections
    (admin_id, region_id, account_id, topup_request_id, amount, currency, reference)
  VALUES
    (auth.uid(), r.region_id, r.account_id, r.id, r.amount, r.currency, r.transfer_reference)
  RETURNING id INTO v_coll_id;

  UPDATE public.topup_requests
     SET status = 'approved', reviewed_at = now(), reviewed_by = auth.uid()
   WHERE id = r.id;

  -- Full audit with balance before/after (write_audit is safe for all actors).
  PERFORM public.write_audit('TOPUP_APPROVED', 'topup_requests', r.id::text,
    jsonb_build_object('account', r.account_id, 'amount', r.amount,
      'method', r.payment_method, 'reference', r.transfer_reference,
      'reviewed_by', auth.uid(), 'collection', v_coll_id,
      'balance_before', v_balance, 'balance_after', v_after));

  INSERT INTO public.notifications (user_id, title, body, type, data)
  VALUES
    (r.account_id, 'Top-up approved', 'Your wallet was credited with ' ||
       r.amount::text || ' ' || coalesce(r.currency, 'EGP'), 'topup_approved',
     jsonb_build_object('topup_request_id', r.id, 'amount', r.amount,
       'wallet_transaction_balance', v_after, 'deep_link', '/wallet'));

  RETURN jsonb_build_object('ok', true, 'code', 'OK',
    'wallet_balance', v_after, 'collection_id', v_coll_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.approve_wallet_funding_request(p_funding_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_request RECORD;
  v_wallet_id UUID;
  v_new_balance NUMERIC;
  v_approved_by UUID := auth.uid();
  v_txn_id UUID;
BEGIN
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- Authorization: only financial admins/Owner can approve
  IF NOT public.has_financial_permission(v_approved_by, 'approve_wallet_funding') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_funding_request_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST_ID');
  END IF;
  IF v_approved_by IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_APPROVER');
  END IF;

  -- Lock the funding request row
  SELECT * INTO STRICT v_request
  FROM public.wallet_funding_requests
  WHERE id = p_funding_request_id
  FOR UPDATE;

  IF v_request.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'current_status', v_request.status);
  END IF;
  -- 601 (H3): the requester must never approve their own funding request.
  -- (Siblings already block this: approve_topup_request returns
  -- SELF_APPROVAL, admin_review_refund returns SELF_REVIEW_NOT_ALLOWED.)
  IF v_request.user_id = v_approved_by THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_APPROVAL');
  END IF;
  -- 601: re-validate the amount after the lock; the creation-time check is
  -- not a substitute once the row can be edited by privileged SQL.
  IF v_request.amount IS NULL OR v_request.amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;

  -- Ensure wallet exists
  v_wallet_id := public._ensure_wallet(v_request.user_id);

  -- Credit the wallet atomically
  UPDATE public.wallets
  SET balance = balance + v_request.amount,
      updated_at = now()
  WHERE id = v_wallet_id
  RETURNING balance INTO v_new_balance;

  -- Record the wallet transaction
  -- 601 (H3, was broken): the old INSERT named created_by, a column
  -- wallet_transactions never had, so every approval raised 42703 and the
  -- whole approval rolled back. Write user_id (so the owner can see their
  -- own credit through the wallet_transactions_select_own RLS policy and
  -- the 558/559 index covers the row) and balance_after instead, and
  -- capture the ledger id with RETURNING instead of re-querying for it.
  INSERT INTO public.wallet_transactions (
    wallet_id,
    user_id,
    type,
    amount,
    description,
    reference_type,
    reference_id,
    balance_after
  ) VALUES (
    v_wallet_id,
    v_request.user_id,
    'credit',
    v_request.amount,
    'Funding request approved: ' || v_request.reference,
    'funding_approval',
    v_request.id,
    v_new_balance
  ) RETURNING id INTO v_txn_id;

  -- Update funding request status
  UPDATE public.wallet_funding_requests
  SET status = 'approved',
      processed_by = v_approved_by,
      processed_at = now(),
      updated_at = now()
  WHERE id = p_funding_request_id;

  RETURN jsonb_build_object(
    'ok', true,
    'transaction_id', v_txn_id,
    'new_balance', v_new_balance,
    'amount', v_request.amount
  );
END;
$function$;

-- Both constraints are this file's own, so dropping them restores the state 1315 found.
ALTER TABLE public.topup_requests
  DROP CONSTRAINT topup_requests_amount_finite;
ALTER TABLE public.wallet_funding_requests
  DROP CONSTRAINT wallet_funding_requests_amount_finite;

DO $rpost$
DECLARE
  v_md5 text;
  v_left text;
BEGIN
  SELECT md5(rtrim(prosrc, E'\n')) INTO v_md5 FROM pg_proc WHERE oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_md5 NOT IN ('1f92b3307d4ac0e5b7191a9b091e6285', '0a048a545c7ef0b2547711941024eec5') THEN
    RAISE EXCEPTION 'ROLLBACK_1315_FAILED: create_topup_request is md5 % after the restore, which is neither pre-image', v_md5;
  END IF;
  SELECT md5(rtrim(prosrc, E'\n')) INTO v_md5 FROM pg_proc WHERE oid = 'public.approve_topup_request(uuid)'::regprocedure;
  IF v_md5 <> 'a61300a54af0ba73b8d5e50f67e92144' THEN
    RAISE EXCEPTION 'ROLLBACK_1315_FAILED: approve_topup_request is md5 % after the restore, not a61300a54af0ba73b8d5e50f67e92144', v_md5;
  END IF;
  SELECT md5(rtrim(prosrc, E'\n')) INTO v_md5 FROM pg_proc WHERE oid = 'public.approve_wallet_funding_request(uuid)'::regprocedure;
  IF v_md5 <> '191235da01a906146f8bfda1c7d86be1' THEN
    RAISE EXCEPTION 'ROLLBACK_1315_FAILED: approve_wallet_funding_request is md5 % after the restore, not 191235da01a906146f8bfda1c7d86be1', v_md5;
  END IF;
  SELECT string_agg(c.conname, ', ') INTO v_left FROM pg_constraint c
   WHERE c.conrelid IN ('public.topup_requests'::regclass, 'public.wallet_funding_requests'::regclass)
     AND c.conname IN ('topup_requests_amount_finite', 'wallet_funding_requests_amount_finite');
  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION 'ROLLBACK_1315_FAILED: constraint(s) % survived the drop', v_left;
  END IF;
  RAISE NOTICE '1315 rolled back: the three bodies are the pre-images again and neither constraint remains';
END
$rpost$;
