-- 1301_topup_amounts_must_be_numbers.sql
-- Number 1301, allocated to keeper on 2026-12-10 at 11:00 EET, reserved in
-- docs/MIGRATION_NUMBERS.md v163 before this file was cut. Tree top at the cut was 1296
-- (origin/master 7dcf2d14b15e25a5dc1c54fcf77c8490d02761c8); production's applied high-water
-- was 1285. 1297 is held by name (origin/tool/1297-prosrc-drift-report), 1298 and 1299 carry
-- files on pushed refs, and 1300 is held by name (origin/fix/1300-insurance-switch-off), so
-- 1301 is the lowest number above both counters that no file, no branch name and no ledger
-- row holds.
--
-- WHAT THIS CLOSES. A top-up amount of 'NaN' was accepted by every guard on the path, stored,
-- and then credited: the wallet balance became NaN, and NaN - NaN is still NaN, so no
-- arithmetic recovers it. Read on production `bttnlkmwhorjamzemwda` at 2026-12-10 10:53-10:56
-- EET, read-only, PG 17.11:
--   create_topup_request            = 000_baseline's body, md5 ae812823bd61eb58abbf562305ea4803, len 4069
--   approve_topup_request           = 410's body + 687's delegate patch, md5 13132cda, len 3727
--   create_wallet_funding_request   = 000_baseline's body, md5 aa3228d4585a2e3bbb029a6663879301, len 1115
--   approve_wallet_funding_request  = 601's body, md5 31edb6c3a73c5c4391e124e5e6d85359, len 3118
-- 1266, which was written for exactly this hole on create_topup_request, has never run on
-- production: the body there is the baseline's. That is why this file repeats 1266's guard
-- rather than assuming it, and why the same guard is added to the funding-request pair and to
-- the approval RPCs, which 1266 never touched.
--
-- WHY NaN PASSES A `<= 0` GUARD, measured on production itself as constant expressions in the
-- same read-only session, no table read and no row written:
--   'NaN'::numeric(12,2) > 0   = true      'NaN'::numeric(12,2) <= 0 = false
--   'NaN'::numeric + 5         = NaN       'NaN'::numeric(10,2) >= 0 = true
-- NaN sorts above every number, so the refusal test is false and every positive CHECK is true.
-- The two infinities are the opposite case and needed a different answer: numeric(12,2) refuses
-- them outright - `'Infinity'::numeric(12,2)` raises 22003, "a field with precision 12, scale 2
-- cannot hold an infinite value" - so on topup_requests they produced an unhandled exception
-- out of a SECURITY DEFINER function rather than a stored value, while wallet_funding_requests
-- holds a plain `numeric`, where Infinity is storable. Both are refused at the door and at the
-- approval here; the funding-request column excludes them explicitly for that reason.
--
-- FOUR GUARDS, because one door is one door. The two RPC pairs refuse the value; the two amount
-- columns refuse it, which protects every path including ones written later; and
-- wallets.balance refuses it, which is the last place a NaN could land and the only guard that
-- also covers admin_direct_topup, a third door on this path with the same `<= 0` guard, granted
-- to authenticated behind owner or FINANCIAL_WALLET_MANAGE. That door is deliberately NOT
-- rewritten here - it is a finding, recorded, and the balance check stops it storing a NaN.
--
-- THE CONSTRAINTS ARE ADDED `not valid` AND THEN VALIDATED IN THE SAME TRANSACTION. If a NaN
-- already sits in one of those columns, the VALIDATE raises and this file rolls back whole:
-- that is a data repair on production and a decision for a person, not something a migration
-- should paper over by staying unvalidated. A `not valid` check still enforces on every new
-- row, so the door is closed either way; the validate is what tells us whether the poison is
-- already there.
--
-- WHY THERE IS NO PREDECESSOR PIN, which is a deliberate departure from 1275's shape. This file
-- replaces four bodies whole, so it depends on none of them. A pin here would have to name the
-- body the chain has at 1301, which is 1266's for create_topup_request, while production runs
-- the baseline's, because 1266 never applied there - one pin, two worlds, and it would refuse in
-- the other one. What is asserted instead is a postcheck that each installed body is the text
-- this file wrote, by md5, so a partial application cannot report success. That is a check on
-- the write, not a guard on the value; the guards are the four above and the test file is what
-- proves they refuse.
--
-- THE TEST: supabase/tests/1301_topup_amounts_must_be_numbers_test.sql, eight cases. It was run
-- on a copy of the 2026-12-07 production shape with 1301 applied (green, every case) and on the
-- same copy without it (red at cases 1, 2, 3, 4, 5, 6 and 7; case 8 is green in both worlds by
-- design and says so). Case 3 names the four stored values the poison used to reach:
-- topup_requests.amount, wallets.balance, wallet_transactions.amount and
-- wallet_transactions.balance_after, plus regional_collections.amount.
--
-- ROLLBACK: none is written, deliberately. The reverse of this file restores four bodies that
-- accept NaN and drops three constraints that refuse it, so a rollback file would be a file
-- that reintroduces the hole on demand. If this has to come off production, that is a decision
-- taken with the defect in front of it, not a script that runs unattended.

-- ── 1. the two amount columns and the balance itself ────────────────────────
-- topup_requests.amount is numeric(12,2), which already refuses the infinities, so NaN is the
-- only value that reaches it; the check says exactly that and nothing more.
ALTER TABLE public.topup_requests
  ADD CONSTRAINT topup_requests_amount_is_a_number
  CHECK (amount > 0 AND amount <> 'NaN'::numeric) NOT VALID;
ALTER TABLE public.topup_requests
  VALIDATE CONSTRAINT topup_requests_amount_is_a_number;

-- wallet_funding_requests.amount is a plain numeric, so Infinity is storable here and is
-- excluded by name.
ALTER TABLE public.wallet_funding_requests
  ADD CONSTRAINT wallet_funding_requests_amount_is_a_number
  CHECK (amount > 0 AND amount <> 'NaN'::numeric AND amount <> 'Infinity'::numeric) NOT VALID;
ALTER TABLE public.wallet_funding_requests
  VALIDATE CONSTRAINT wallet_funding_requests_amount_is_a_number;

-- The last place a NaN could land. Everything that credits a wallet passes through this column,
-- including the doors this file does not touch.
ALTER TABLE public.wallets
  ADD CONSTRAINT wallets_balance_is_a_number
  CHECK (balance <> 'NaN'::numeric) NOT VALID;
ALTER TABLE public.wallets
  VALIDATE CONSTRAINT wallets_balance_is_a_number;
-- ── 2. create_topup_request ───────────────────────────────────────────────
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
  -- 1301: numeric has three values that are neither null nor <= 0. NaN sorts above
  -- every number, so 'NaN' <= 0 is FALSE and every 'amount > 0' CHECK is TRUE; the
  -- column keeps it, the approval credits it, and NaN - NaN is still NaN. The two
  -- infinities are refused here too, because on an unbounded numeric column they are
  -- storable and on a numeric(p,s) column they arrive as a raw 22003 out of a
  -- SECURITY DEFINER function instead of a code the client can show.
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

-- ── 3. approve_topup_request ───────────────────────────────────────────────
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

  -- 1301: this is the half that writes, so it refuses a non-number itself rather
  -- than trusting the door and the column to have done it. A request that predates
  -- the column check, or one written by a path not yet imagined, stops here.
  IF r.amount IS NULL
     OR r.amount = 'NaN'::numeric
     OR r.amount = 'Infinity'::numeric
     OR r.amount = '-Infinity'::numeric
     OR r.amount <= 0 THEN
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

-- ── 4. create_wallet_funding_request ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.create_wallet_funding_request(p_user_id uuid, p_amount numeric, p_method text, p_reference text, p_proof_url text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_funding_request_id UUID;
BEGIN
  IF auth.uid() IS NOT NULL AND p_user_id IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_USER');
  END IF;
  -- 1301: numeric has three values that are neither null nor <= 0. NaN sorts above
  -- every number, so 'NaN' <= 0 is FALSE and every 'amount > 0' CHECK is TRUE; the
  -- column keeps it, the approval credits it, and NaN - NaN is still NaN. The two
  -- infinities are refused here too, because on an unbounded numeric column they are
  -- storable and on a numeric(p,s) column they arrive as a raw 22003 out of a
  -- SECURITY DEFINER function instead of a code the client can show.
  IF p_amount IS NULL
     OR p_amount = 'NaN'::numeric
     OR p_amount = 'Infinity'::numeric
     OR p_amount = '-Infinity'::numeric
     OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  IF p_method IS NULL OR p_method NOT IN ('instapay', 'vodafone_cash', 'bank_transfer') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_METHOD');
  END IF;
  IF p_reference IS NULL OR p_reference = '' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REFERENCE');
  END IF;

  INSERT INTO public.wallet_funding_requests (
    user_id, amount, method, reference, proof_url, status
  ) VALUES (
    p_user_id, p_amount, p_method, p_reference, p_proof_url, 'pending'
  ) RETURNING id INTO v_funding_request_id;

  RETURN jsonb_build_object(
    'ok', true,
    'funding_request_id', v_funding_request_id,
    'amount', p_amount,
    'method', p_method
  );
END;
$function$;

-- ── 5. approve_wallet_funding_request ───────────────────────────────────────────────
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
  IF v_request.amount IS NULL
     OR v_request.amount = 'NaN'::numeric
     OR v_request.amount = 'Infinity'::numeric
     OR v_request.amount = '-Infinity'::numeric
     OR v_request.amount <= 0 THEN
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

-- ── 6. postcheck: the bodies installed are the bodies this file wrote ───────
DO $postcheck$
DECLARE
  v_want text;
  v_got  text;
BEGIN
  v_want := 'fea7e9221b159d54a0413808c694f00a';  -- create_topup_request
  SELECT md5(p.prosrc) INTO v_got FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_topup_request';
  IF v_got IS DISTINCT FROM v_want THEN
    RAISE EXCEPTION '1301 postcheck: public.create_topup_request is md5 % not the body this file installs (%)', coalesce(v_got,'absent'), v_want;
  END IF;
  v_want := '24632efcd6bbe773c1f74dc83e14efea';  -- approve_topup_request
  SELECT md5(p.prosrc) INTO v_got FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'approve_topup_request';
  IF v_got IS DISTINCT FROM v_want THEN
    RAISE EXCEPTION '1301 postcheck: public.approve_topup_request is md5 % not the body this file installs (%)', coalesce(v_got,'absent'), v_want;
  END IF;
  v_want := '3d29fb906c86b9b8df237a4a4114ec70';  -- create_wallet_funding_request
  SELECT md5(p.prosrc) INTO v_got FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'create_wallet_funding_request';
  IF v_got IS DISTINCT FROM v_want THEN
    RAISE EXCEPTION '1301 postcheck: public.create_wallet_funding_request is md5 % not the body this file installs (%)', coalesce(v_got,'absent'), v_want;
  END IF;
  v_want := '73bb8eca08dc92c1bd4e4ff46906d826';  -- approve_wallet_funding_request
  SELECT md5(p.prosrc) INTO v_got FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'approve_wallet_funding_request';
  IF v_got IS DISTINCT FROM v_want THEN
    RAISE EXCEPTION '1301 postcheck: public.approve_wallet_funding_request is md5 % not the body this file installs (%)', coalesce(v_got,'absent'), v_want;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'topup_requests_amount_is_a_number' AND convalidated)
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'wallet_funding_requests_amount_is_a_number' AND convalidated)
     OR NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'wallets_balance_is_a_number' AND convalidated) THEN
    RAISE EXCEPTION '1301 postcheck: one of the three amount guards is missing or is not validated';
  END IF;
END $postcheck$;
