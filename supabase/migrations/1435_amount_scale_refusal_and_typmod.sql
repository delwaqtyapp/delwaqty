-- 1435_amount_scale_refusal_and_typmod.sql
--
-- A FIGURE WITH A THIRD DECIMAL IS REFUSED, AND THE COLUMNS CAN NO LONGER HOLD ONE.
--
-- WHAT WAS WRONG. create_topup_request's guard (1380:190-194) checks NULL, NaN, Infinity, -Infinity and
-- <= 0 and nothing else. A merchant calling it with 100.005 stored 100.01 - the column is numeric(12,2), so
-- the cast rounded - and both the notification at :251 and the reply at :254 carried the raw 100.005. The
-- number changed and nobody said so. merchant_request_payout was the same shape with no typmod at all:
-- merchant_payout_requests.amount and merchant_ledger.amount are bare numeric, so merchant_request_payout
-- (10.0055) answered ok and stored scale 4 - a balance holding a figure that can never be paid in cash.
--
-- WHAT THIS DOES, IN TWO PARTS, because they are different jobs.
--   (a) Both functions refuse a third decimal with a named error: INVALID_AMOUNT, in the shape 1429:21 and
--       1430:44 already use (`round(p_amount, 2) <> p_amount`), citing 544 and 1425. This is the fourth
--       caller of one rule, not a new one.
--   (b) Both amount columns get numeric(12,2). That stops an impossible figure being STORED. It does not
--       make a caller honest - a cast to numeric(12,2) still rounds silently - which is why (a) exists and
--       is not replaced by it.
--
-- WHY THE REWRITE IS ACCEPTABLE HERE, measured on production 2026-12-27 10:07 EET, read-only: zero rows
-- above scale 2 in either table (merchant_payout_requests holds 0 rows at all; merchant_ledger holds 13),
-- merchant_payout_requests 0 pages with 4 indexes, merchant_ledger 1 page with 3. The ACCESS EXCLUSIVE lock
-- this takes is seconds on this data, and the risk it carries is in the future rather than in the change.
-- The prechecks below refuse rather than round if that measurement has stopped being true.
--
-- WHAT THIS DOES NOT DO. It does not repair a row already stored above scale 2: the precheck refuses instead
-- of rounding one, so a database that has such a row stops this migration and says how many.
--
-- THE GENERATED-COLUMN PRECHECK ASKS ABOUT A DEPENDENCY, NOT ABOUT GENERATED COLUMNS. It fires when a generated
-- column's expression reads `amount`, because that is the case in which changing the column's typmod is more than
-- an ALTER. It does not fire on any other generated column. merchant_ledger has held one since 851 (bucket,
-- GENERATED ALWAYS AS ('earnings'::text) STORED, restated in 1285 and 1390); it is a constant, it does not read
-- amount, and the ALTER below is an ordinary one with it present - measured 2026-12-27 13:34 EET on a scratch
-- schema shaped like master. The first form of this arm tested `attgenerated <> ''` alone and therefore refused
-- merchant_ledger on every real database: the file could not run anywhere, master included. Narrowing it to the
-- dependency keeps the protection and removes the false refusal. The test is textual over pg_get_expr, so it can
-- over-refuse (a generated expression that merely holds the word amount inside a string literal) and cannot
-- under-refuse: a generated expression may not call a volatile function and may not reference another generated
-- column, so `amount` can only reach it by name.
--
-- NUMBER. Allocated 1435 by main on 2026-12-27 10:08, after 1434 (the zero-hold port) was cut and before it
-- merged; 1434's file exists on its branch, so 1435 is the next free number above it.
--
-- AMENDED IN PLACE 2026-12-27 13:35 EET, same number, because it never landed. The chain at 495e604d stopped at
-- this file: the generated-column precheck refused merchant_ledger, whose bucket column has been generated since
-- 851. The arm is now the dependency test described above. Nothing else in the file changed.

-- ── prechecks: refuse rather than round ───────────────────────────────────
DO $pre$
DECLARE v_bad bigint;
BEGIN
  SELECT count(*) INTO v_bad FROM public.merchant_payout_requests WHERE amount <> round(amount, 2);
  IF v_bad <> 0 THEN
    RAISE EXCEPTION '1435 precheck: % row(s) in merchant_payout_requests carry a scale above 2; the rewrite would round them silently. Repair them first - this migration does not.', v_bad;
  END IF;
  SELECT count(*) INTO v_bad FROM public.merchant_ledger WHERE amount <> round(amount, 2);
  IF v_bad <> 0 THEN
    RAISE EXCEPTION '1435 precheck: % row(s) in merchant_ledger carry a scale above 2; the rewrite would round them silently. Repair them first - this migration does not.', v_bad;
  END IF;
  -- A generated column whose expression READS amount, or a view over the amount column, would make this
  -- more than an ALTER: the condition main set is to stop and report rather than work around it. The scan is
  -- scoped to that dependency and not to the existence of a generated column at all - merchant_ledger.bucket
  -- (851) is a constant, does not read amount, and does not block the ALTER. The wider form could not run
  -- anywhere: see THE GENERATED-COLUMN PRECHECK in the header.
  IF EXISTS (
    SELECT 1
      FROM pg_attribute a
      JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
     WHERE a.attrelid IN ('public.merchant_payout_requests'::regclass, 'public.merchant_ledger'::regclass)
       AND a.attgenerated <> '' AND a.attnum > 0 AND NOT a.attisdropped
       AND pg_get_expr(d.adbin, d.adrelid) ~ '\mamount\M'
  ) THEN
    RAISE EXCEPTION '1435 precheck: a generated column on one of these tables reads amount; the typmod change is more than an ALTER and this file stops rather than working around it';
  END IF;
  IF EXISTS (
    SELECT 1 FROM pg_depend d
      JOIN pg_rewrite r ON r.oid = d.objid
      JOIN pg_class c ON c.oid = r.ev_class
     WHERE d.refobjid IN ('public.merchant_payout_requests'::regclass, 'public.merchant_ledger'::regclass)
       AND d.refobjsubid > 0
       AND c.relkind = 'v'
  ) THEN
    RAISE EXCEPTION '1435 precheck: a view reads the amount column of one of these tables; the typmod change is more than an ALTER and this file stops rather than working around it';
  END IF;
END $pre$;

-- ── (b) the columns ──────────────────────────────────────────────────────
ALTER TABLE public.merchant_payout_requests ALTER COLUMN amount TYPE numeric(12,2);
ALTER TABLE public.merchant_ledger ALTER COLUMN amount TYPE numeric(12,2);

-- ── (a) the refusals, as full bodies ──────────────────────────────────────
-- Both functions are re-emitted whole rather than patched in place: tool/sqlbody.py reads a body out of the
-- file text, and a body installed by EXECUTE is invisible to it - the sweep would count this file as UNSEEN
-- and the chain would not know the body changed. The only change from the installed body is the added
-- clause, marked at each site.

-- create_topup_request: the amount guard gains one clause.
CREATE OR REPLACE FUNCTION public.create_topup_request(p_amount numeric, p_payment_method text DEFAULT 'instapay'::text, p_transfer_reference text DEFAULT NULL::text, p_proof_path text DEFAULT NULL::text, p_message text DEFAULT NULL::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid    uuid := auth.uid();
  v_role   text;
  v_region uuid;
  v_snap   jsonb;
  v_id     uuid;
  v_existing uuid;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  -- 1380: customer top-up is closed
  -- while no screen can spend a balance - the client flag
  -- kWalletTopUpEnabled is false and hides every entry, but a crafted RPC
  -- call does not run the client, so the door is closed here too. The
  -- refusal is on the customer role only (read from public.users.role the
  -- way 794 reads it): merchant, driver, provider and delivery funding of
  -- commission/insurance wallets keeps working through this same RPC. A
  -- caller with no profile row is refused as well - fail closed. Lift
  -- this guard in the same change that flips the client flag and lands
  -- the wallet debit.
  SELECT u.role INTO v_role FROM public.users u WHERE u.id = v_uid;
  IF v_role IS NULL OR v_role = 'customer' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOPUP_DISABLED');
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
     OR p_amount <= 0
     OR round(p_amount, 2) <> p_amount THEN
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

-- merchant_request_payout: the same clause on its own guard.
CREATE OR REPLACE FUNCTION public.merchant_request_payout(p_amount numeric, p_merchant_id uuid DEFAULT NULL::uuid, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_merchant public.merchants%ROWTYPE;
  v_balance numeric;
  v_id uuid;
  v_amount numeric;
  v_status text;
  v_owned int;
  v_used numeric; -- 1023: today's committed total, Cairo day
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;
  -- 417 v2: bound the optional idempotency key (nonempty after trim,
  -- length-capped) before it is stored or indexed.
  IF p_idempotency_key IS NOT NULL
     AND (btrim(p_idempotency_key) = '' OR length(p_idempotency_key) > 128) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_IDEMPOTENCY_KEY');
  END IF;

  -- 417 v2 (NO-GO #126): explicit merchant selection with ownership check.
  -- Lock the merchants row FOR UPDATE FIRST (lock order: merchants ->
  -- merchant_payout_requests -> merchant_ledger), held for the whole
  -- check + insert. The pre-417 body did SELECT ... then EXISTS-check ...
  -- then INSERT with no lock; v1 added this lock but silently picked the
  -- first owned merchant. Now an explicit p_merchant_id must name a
  -- merchant the caller owns, and the one-arg form only auto-resolves when
  -- exactly one merchant is owned.
  IF p_merchant_id IS NOT NULL THEN
    SELECT * INTO v_merchant FROM public.merchants
     WHERE id = p_merchant_id
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
    END IF;
  ELSE
    -- One-arg compat path. Lock FIRST, then decide: a count-then-select
    -- here races an ownership transfer (count says 1, transfer commits,
    -- the select picks arbitrarily or finds nothing). SELECT ... FOR
    -- UPDATE returns the newest committed row version after any wait, so
    -- re-check FOUND and ownership under the lock, then count: a second
    -- owned merchant committed before this point is seen and refused as
    -- AMBIGUOUS_MERCHANT instead of an arbitrary pick.
    SELECT * INTO v_merchant FROM public.merchants
     WHERE owner_user_id = auth.uid()
     ORDER BY created_at, id
     LIMIT 1
     FOR UPDATE;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    IF v_merchant.owner_user_id IS DISTINCT FROM auth.uid() THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NO_MERCHANT');
    END IF;
    SELECT count(*) INTO v_owned FROM public.merchants
     WHERE owner_user_id = auth.uid();
    IF v_owned > 1 THEN
      RETURN jsonb_build_object('ok', false, 'code', 'AMBIGUOUS_MERCHANT',
                                'owned_merchants', v_owned);
    END IF;
  END IF;

  -- 417: idempotent retry. A client retry (timeout, app restart) with the
  -- same key and the same amount returns the original request instead of
  -- creating a second one. The same key with a different amount is a
  -- conflict, not a silent replay.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT r.id, r.amount, r.status INTO v_id, v_amount, v_status
      FROM public.merchant_payout_requests r
     WHERE r.merchant_id = v_merchant.id AND r.idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_amount <> p_amount THEN
        RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT',
                                  'id', v_id, 'amount', v_amount, 'status', v_status);
      END IF;
      RETURN jsonb_build_object('ok', true, 'id', v_id, 'duplicate', true,
                                'amount', v_amount, 'status', v_status);
    END IF;
  END IF;

  -- 1023: the owner's caps, refused here so the merchant never creates a
  -- request that cannot be approved. Both refusals carry the number, because
  -- the merchant reads the limit, not "not allowed". Placed after the
  -- idempotent-retry branch on purpose: a retry of an already-created request
  -- must still come back as the duplicate it is, not as a cap refusal caused by
  -- its own row.
  IF p_amount > public._payout_request_limit() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OVER_REQUEST_LIMIT',
                              'limit', public._payout_request_limit());
  END IF;
  v_used := public._payout_daily_used(v_merchant.id);
  IF v_used + p_amount > public._payout_daily_limit() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OVER_DAILY_LIMIT',
                              'limit', public._payout_daily_limit(),
                              'used', v_used,
                              'remaining', GREATEST(public._payout_daily_limit() - v_used, 0));
  END IF;

  SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO v_balance
    FROM public.merchant_ledger WHERE merchant_id = v_merchant.id;
  IF p_amount > v_balance THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INSUFFICIENT_BALANCE', 'balance', v_balance);
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.merchant_payout_requests
     WHERE merchant_id = v_merchant.id AND status = 'pending'
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'PENDING_EXISTS');
  END IF;
  INSERT INTO public.merchant_payout_requests (merchant_id, amount, requested_by, idempotency_key)
  VALUES (v_merchant.id, p_amount, auth.uid(), p_idempotency_key)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

-- ── postcheck: two arms, each able to fail ────────────────────────────────
DO $postcheck$
DECLARE v_def text; v_type text; v_bad bigint;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  IF position('round(p_amount, 2) <> p_amount' in v_def) = 0 THEN
    RAISE EXCEPTION '1435 postcheck: create_topup_request does not refuse a third decimal, so 100.005 still stores 100.01 and reports 100.005';
  END IF;
  v_def := pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure);
  IF position('round(p_amount, 2) <> p_amount' in v_def) = 0 THEN
    RAISE EXCEPTION '1435 postcheck: merchant_request_payout does not refuse a third decimal, so a balance can still hold a figure that cannot be paid in cash';
  END IF;
  SELECT format_type(atttypid, atttypmod) INTO v_type
    FROM pg_attribute WHERE attrelid = 'public.merchant_payout_requests'::regclass AND attname = 'amount';
  IF v_type <> 'numeric(12,2)' THEN
    RAISE EXCEPTION '1435 postcheck: merchant_payout_requests.amount is % and not numeric(12,2), so the column can still hold a scale above 2', v_type;
  END IF;
  SELECT format_type(atttypid, atttypmod) INTO v_type
    FROM pg_attribute WHERE attrelid = 'public.merchant_ledger'::regclass AND attname = 'amount';
  IF v_type <> 'numeric(12,2)' THEN
    RAISE EXCEPTION '1435 postcheck: merchant_ledger.amount is % and not numeric(12,2), so the column can still hold a scale above 2', v_type;
  END IF;
  SELECT count(*) INTO v_bad FROM public.merchant_ledger WHERE amount <> round(amount, 2);
  IF v_bad <> 0 THEN
    RAISE EXCEPTION '1435 postcheck: % row(s) in merchant_ledger sit above scale 2 after the rewrite, which the rewrite should have refused rather than rounded', v_bad;
  END IF;
END $postcheck$;
