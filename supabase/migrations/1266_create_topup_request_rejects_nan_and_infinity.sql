-- 1266: create_topup_request refuses a NaN or infinite amount.
--
-- THE HOLE. create_topup_request(p_amount numeric, ...) guards its amount with one line:
--   IF p_amount IS NULL OR p_amount <= 0 THEN  ->  INVALID_AMOUNT
-- (000_baseline.sql:7271-7273). That is the live body: no migration after the baseline
-- rewrites it, measured with `tool/sqlbody.py chain --function create_topup_request
-- supabase/migrations/*.sql`, which reports one stage and leaves md5 ae812823... / 4069.
-- numeric has two values that are neither null nor <= 0, and a plpgsql comparison
-- cannot catch either of them:
--   * NaN. PostgreSQL sorts NaN above every other number, so 'NaN'::numeric <= 0 is
--     FALSE and the IF does not fire: the guard is silent, not uncertain. 855:36-38
--     records the same ordering for the insurance ceiling. NaN is storable in
--     numeric(12,2) and passes CHECK (amount > 0) for that same reason, so the request
--     row is written with amount = NaN and the owner is asked to approve a top-up for an
--     amount that is not a number.
--   * Infinity. 'Infinity'::numeric <= 0 is false, so the IF does not fire either.
--     numeric(12,2) refuses it at the INSERT, so the caller gets a column error out of a
--     SECURITY DEFINER function instead of INVALID_AMOUNT.
-- The predicate below is the fix: the two comparisons the guard needed and never had.
--
-- WHY A CLIENT CHECK IS NOT THIS FIX. #1342 puts a check on the top-up page so a
-- non-numeric amount is not sent. A screen check is where a well-behaved client starts.
-- A crafted call to /rest/v1/rpc/create_topup_request does not run the client. Same shape
-- as 1265: the endpoint is the door, the screen is not.
--
-- WHY THE PREDICATE AND NOT A COLUMN CONSTRAINT. topup_requests.amount is numeric(12,2),
-- which accepts NaN (proved in the test), so a CHECK belongs there too one day. This file
-- refuses before the insert, with the code the client already handles: INVALID_AMOUNT. A
-- new code would need a client release before it meant anything.
--
-- WHAT THIS DOES NOT CHANGE. The signature, the grants (authenticated keeps EXECUTE -
-- this is the customer's own request path), SECURITY DEFINER, search_path, the proof-path
-- ownership check, the idempotency path, the owner notifications, the EXCEPTION handler.
-- One guard, three added comparisons.
--
-- PIN. The replaced body is pinned on prosrc: length 4069, and md5 of the body with its
-- trailing newlines stripped, 1f92b3307d4ac0e5b7191a9b091e6285. The stripping is why two
-- digests exist for one body: md5(prosrc) of 000_baseline's function is
-- ae812823bd61eb58abbf562305ea4803 and md5(rtrim(prosrc, E'\n')) is the value pinned here.
-- The first head of this file pinned the raw digest and compared it with the stripped one,
-- so the guard refused the body it was written against and the file could not apply. The
-- guard strips trailing newlines before hashing, so a replay that stores the same body with
-- one more newline is accepted and a body that differs in any other way is refused with the
-- measured values printed.
--
-- The body this file installs is pinned the same way, after the replace: stripped length
-- 4589 and md5 0a048a545c7ef0b2547711941024eec5 (raw prosrc length 4590, whose unstripped
-- md5 is a different digest). A replace that ran and stored something else raises instead
-- of passing, so "the migration applied" means the body in the database is the one this
-- file writes, not merely that no statement errored.
--
-- NUMBER. 1266. Master's file high-water is 1260; #1387 holds 1262, #1391 1263, #1393 1264
-- and #1397 1265. 1117 was the first number named for this fix and it is wrong: the
-- applier refuses a file at or below the registry's high-water (production's is 1023 today
-- and master's file high-water is 1260), so a fix numbered 1117 would be refused exactly
-- when it mattered. A fix numbered so that the rule applying it refuses it is the same
-- defect wearing a fourth hat.

SET LOCAL lock_timeout = '10s';

DO $guard$
DECLARE
  v_prosrc text;
  v_len    int;
  v_md5    text;
BEGIN
  SELECT p.prosrc INTO v_prosrc
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1266: create_topup_request(numeric,text,text,text,text,text) is missing';
  END IF;

  v_len := length(v_prosrc);
  v_md5 := md5(rtrim(v_prosrc, E'\n'));
  RAISE NOTICE '1266 pre-image: length %, md5 %', v_len, v_md5;

  IF v_len NOT BETWEEN 4069 AND 4071 OR v_md5 <> '1f92b3307d4ac0e5b7191a9b091e6285' THEN
    RAISE EXCEPTION '1266: create_topup_request is not the body this migration was written against (live length %, md5 %) - re-pin', v_len, v_md5;
  END IF;
  IF position('IF p_amount IS NULL OR p_amount <= 0 THEN' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1266: the guard this migration replaces is not in the body - re-pin';
  END IF;
  IF position('-Infinity' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '1266: the body already carries the NaN/Infinity predicate - nothing to do';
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
