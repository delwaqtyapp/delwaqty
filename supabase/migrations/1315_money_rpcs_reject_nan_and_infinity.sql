-- 1315_money_rpcs_reject_nan_and_infinity.sql
--
-- WHAT THIS FILE IS. The three money RPCs that take an amount now refuse a value that is
-- neither null nor a positive finite number, with INVALID_AMOUNT, and two table constraints
-- put the same rule under the column so a row cannot carry it even if a guard is dropped.
--
-- THE ARITHMETIC, MEASURED ON PG 17 RATHER THAN REMEMBERED. `numeric` has two values that are
-- neither null nor <= 0, and every guard in this chain compared against zero:
--     'NaN' <= 0        is FALSE   (NaN sorts ABOVE every other value, so NaN > 0 is TRUE)
--     'Infinity' <= 0   is FALSE
--     '-Infinity' <= 0  is TRUE    (this one was already caught)
-- So `IF x IS NULL OR x <= 0 THEN` could not fire on NaN or +Infinity, which is the whole of
-- the defect. `NOT (x > 0 AND x < 'Infinity'::numeric)` is FALSE only for a finite value
-- strictly above zero: NaN fails the second comparison, +Infinity fails it, -Infinity fails the
-- first, and zero and negatives fail the first. `isfinite()` does not exist for numeric, so it
-- is not an option; that was checked, not assumed.
--
-- WHAT WAS WRONG, PER FUNCTION, READ FROM THE LIVE BODIES.
--   create_topup_request             the guard was `p_amount IS NULL OR p_amount <= 0`
--   approve_wallet_funding_request   601 added `v_request.amount IS NULL OR ... <= 0` after the
--                                    lock, with the same hole
--   approve_topup_request            NO amount check of any kind: it read r.amount and credited
--                                    it straight into the wallet balance, the ledger row and the
--                                    notification, so a request carrying NaN wrote a balance no
--                                    later comparison can reason about
-- The last one is the reason this file is not only about the create path. Creating a NaN request
-- was already possible; approving one is what turns it into a balance.
--
-- THE PRE-IMAGES, AND HOW THEY WERE OBTAINED. Measured on a copy of production taken 2026-12-07
-- at registry high-water 877, and cross-checked against a direct read of production for
-- create_topup_request, where the raw md5 `ae812823bd61eb58abbf562305ea4803` matched the copy
-- exactly. No file numbered above 877 rewrites any of the three: grepping every migration for
-- each name returns 000, 410, 601, 687, 798 and 1266, and reading each hit shows that 601, 687
-- and 798 mention approve_topup_request only in comments and in permission-registry rows.
--   approve_topup_request          rtrim md5 a61300a54af0ba73b8d5e50f67e92144  (410's body)
--   approve_wallet_funding_request rtrim md5 191235da01a906146f8bfda1c7d86be1  (601's body)
--   create_topup_request           rtrim md5 1f92b3307d4ac0e5b7191a9b091e6285  (000's body)
--
-- WHY create_topup_request ACCEPTS TWO PRE-IMAGES. 1266 rewrote this function to reject NaN and
-- Infinity, and it is in the chain. But it is numbered below the applied high-water on
-- production (1285), so it has never run there, and production's live body is still the baseline
-- one. A fresh chain build runs it and carries 1266's output instead, rtrim md5
-- 0a048a545c7ef0b2547711941024eec5, measured by applying 1266 to a copy and reading the body
-- back. This file therefore pins BOTH and rewrites from either. It does not depend on which one
-- is installed, and it does not need 1266 to be repaired first.
--
-- WHY THE TWO CONSTRAINTS ARE NOT VALID. A validated CHECK would have to scan the tables, and a
-- row that already carries NaN would make this file unappliable on the database that most needs
-- it. NOT VALID still enforces on every INSERT and UPDATE, which is what closes the door going
-- forward; the existing rows are the reason the RPC guards below exist as well, because those
-- are the only thing standing between an already-present NaN row and the approve path.
-- The constraints are not a substitute for the guards and the guards are not a substitute for
-- the constraints: the guard can be dropped by a later CREATE OR REPLACE, and the constraint can
-- be dropped by a migration that never reads this header.
--
-- ROLLBACK. supabase/rollback/1315_money_rpcs_reject_nan_and_infinity_rollback.sql restores the
-- three bodies it found, refusing if any of them is not the one this file installed, and drops
-- both constraints. It refuses to run on a body it was not written against rather than writing
-- a third one.
--
-- DEPENDENCIES. 1315 requires 1266. Nothing here reads 1266's body, but a chain build applies it
-- first, and the declaration says so rather than leaving the ordering implicit.

DO $pre$
DECLARE
  v text;
  v_md5 text;
BEGIN
  -- create_topup_request: production's body, or 1266's output. Both are listed in the header.
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1315: public.create_topup_request(numeric,text,text,text,text,text) is absent - re-pin before applying';
  END IF;
  v_md5 := md5(rtrim(v, E'\n'));
  IF v_md5 NOT IN ('1f92b3307d4ac0e5b7191a9b091e6285', '0a048a545c7ef0b2547711941024eec5') THEN
    RAISE EXCEPTION '1315: create_topup_request is neither the body 1266 was written against nor 1266''s output (rtrim md5 %) - re-pin before applying', v_md5;
  END IF;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.approve_topup_request(uuid)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1315: public.approve_topup_request(uuid) is absent - re-pin before applying';
  END IF;
  v_md5 := md5(rtrim(v, E'\n'));
  IF v_md5 <> 'a61300a54af0ba73b8d5e50f67e92144' THEN
    RAISE EXCEPTION '1315: approve_topup_request is not the body this file was written against (rtrim md5 %) - re-pin before applying', v_md5;
  END IF;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.approve_wallet_funding_request(uuid)'::regprocedure;
  IF v IS NULL THEN
    RAISE EXCEPTION '1315: public.approve_wallet_funding_request(uuid) is absent - re-pin before applying';
  END IF;
  v_md5 := md5(rtrim(v, E'\n'));
  IF v_md5 <> '191235da01a906146f8bfda1c7d86be1' THEN
    RAISE EXCEPTION '1315: approve_wallet_funding_request is not the body this file was written against (rtrim md5 %) - re-pin before applying', v_md5;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid IN ('public.topup_requests'::regclass, 'public.wallet_funding_requests'::regclass)
                AND conname IN ('topup_requests_amount_finite', 'wallet_funding_requests_amount_finite')) THEN
    RAISE EXCEPTION '1315: an amount_finite constraint is already present, so this file has already run here';
  END IF;
  RAISE NOTICE '1315 pre-image: three money bodies match, no amount_finite constraint present';
END
$pre$;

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
  -- 1315: numeric has two values that are neither null nor <= 0, so the guard below could not
  -- fire on either of them. 'NaN' <= 0 is FALSE (NaN sorts above every number), and 'Infinity'
  -- is > 0 by definition. NOT (x > 0 AND x < 'Infinity') is FALSE only for a finite value
  -- strictly above zero: NaN fails the second comparison, both infinities fail one side each,
  -- and zero and negatives fail the first. isfinite() does not exist for numeric; measured.
  IF p_amount IS NULL OR NOT (p_amount > 0 AND p_amount < 'Infinity'::numeric) THEN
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

  -- 1315: this body had no amount check of any kind. It read r.amount and credited it straight
  -- into the balance and the ledger, so a request row carrying NaN or Infinity would have
  -- written a balance no later comparison can reason about - and the table's own CHECK
  -- (amount > 0) does not stop either value, because NaN > 0 is TRUE and Infinity > 0 is TRUE.
  IF r.amount IS NULL OR NOT (r.amount > 0 AND r.amount < 'Infinity'::numeric) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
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
  -- 1315: 601 re-validated the amount after the lock, and its predicate had the same hole the
  -- creation-time guard had - 'NaN' and 'Infinity' both pass '<= 0 is false'. The row is read
  -- under FOR UPDATE here, so this is the last point at which a NaN can be stopped before it
  -- reaches the wallet balance.
  IF v_request.amount IS NULL OR NOT (v_request.amount > 0 AND v_request.amount < 'Infinity'::numeric) THEN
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

-- The rule under the column. NOT VALID: enforced on every new INSERT and UPDATE, not scanned over
-- the rows already there, because a single NaN row would otherwise make this file unappliable on
-- the database that most needs it. See the header for why this and the RPC guards both exist.
ALTER TABLE public.topup_requests
  ADD CONSTRAINT topup_requests_amount_finite
  CHECK (amount > 0 AND amount < 'Infinity'::numeric) NOT VALID;

ALTER TABLE public.wallet_funding_requests
  ADD CONSTRAINT wallet_funding_requests_amount_finite
  CHECK (amount > 0 AND amount < 'Infinity'::numeric) NOT VALID;

DO $post$
DECLARE
  v text;
  v_md5 text;
  v_bad text;
BEGIN
  -- The digest is the assertion. A length beside it is a second, weaker identity that drifts on
  -- its own, so the measured lengths are printed and not compared.
  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  v_md5 := md5(rtrim(v, E'\n'));
  IF v_md5 <> '1d7a896918b960e9d2f986e56113c581' THEN
    RAISE EXCEPTION '1315 postcheck: create_topup_request is md5 % after the replace, not 1d7a896918b960e9d2f986e56113c581 (rtrim length %)', v_md5, length(rtrim(v, E'\n'));
  END IF;
  RAISE NOTICE '1315 create_topup_request: rtrim length %, md5 %', length(rtrim(v, E'\n')), v_md5;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.approve_topup_request(uuid)'::regprocedure;
  v_md5 := md5(rtrim(v, E'\n'));
  IF v_md5 <> '1c80b2330ba5bfbb37a5ca60e2d2322d' THEN
    RAISE EXCEPTION '1315 postcheck: approve_topup_request is md5 % after the replace, not 1c80b2330ba5bfbb37a5ca60e2d2322d (rtrim length %)', v_md5, length(rtrim(v, E'\n'));
  END IF;
  RAISE NOTICE '1315 approve_topup_request: rtrim length %, md5 %', length(rtrim(v, E'\n')), v_md5;

  SELECT prosrc INTO v FROM pg_proc WHERE oid = 'public.approve_wallet_funding_request(uuid)'::regprocedure;
  v_md5 := md5(rtrim(v, E'\n'));
  IF v_md5 <> 'cb3fb56f520ef22f8a0019c0ed8b4cea' THEN
    RAISE EXCEPTION '1315 postcheck: approve_wallet_funding_request is md5 % after the replace, not cb3fb56f520ef22f8a0019c0ed8b4cea (rtrim length %)', v_md5, length(rtrim(v, E'\n'));
  END IF;
  RAISE NOTICE '1315 approve_wallet_funding_request: rtrim length %, md5 %', length(rtrim(v, E'\n')), v_md5;

  -- Both constraints present, both NOT VALID, and both carrying the predicate rather than a
  -- narrower one that happens to have the same name.
  SELECT string_agg(c.conname, ', ') INTO v_bad
    FROM pg_constraint c
   WHERE c.conrelid IN ('public.topup_requests'::regclass, 'public.wallet_funding_requests'::regclass)
     AND c.conname IN ('topup_requests_amount_finite', 'wallet_funding_requests_amount_finite')
     AND (c.contype <> 'c' OR c.convalidated OR pg_get_constraintdef(c.oid) NOT LIKE '%Infinity%');
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1315 postcheck: constraint(s) present but not the NOT VALID finite check this file writes: %', v_bad;
  END IF;
  IF (SELECT count(*) FROM pg_constraint
       WHERE conrelid IN ('public.topup_requests'::regclass, 'public.wallet_funding_requests'::regclass)
         AND conname IN ('topup_requests_amount_finite', 'wallet_funding_requests_amount_finite')) <> 2 THEN
    RAISE EXCEPTION '1315 postcheck: expected both amount_finite constraints after the file ran';
  END IF;
  RAISE NOTICE '1315: three money bodies refuse a non-finite amount, and both tables carry the NOT VALID finite check';
END
$post$;
