-- 1380: create_topup_request refuses customer top-up while the wallet
-- cannot be spent. Number issued 2026-12-14 by the acting DB keeper
-- (DB-KEEPER-LEDGER.md, first issuances; verified above master 1379 and
-- production high-water 1378).
--
-- THE HOLE. PR #1803 closes customer top-up in the client: kWalletTopUpEnabled
-- is false and every entry is hidden (tile, route, help question, checkout
-- action). The server door stayed open: create_topup_request (1266 body)
-- checks auth, amount, method, proof-path ownership and idempotency - no
-- role, no flag. A modified client, or a crafted POST to
-- /rest/v1/rpc/create_topup_request with the customer's own session, still
-- writes a pending row and notifies every owner; approve_topup_request (687)
-- checks neither the caller's role nor any flag, so the request can be
-- approved and the balance lands where no screen can spend it - real money
-- taken for something the app cannot deliver, exactly what #1803 exists to
-- stop. A screen check is where a well-behaved client starts; the endpoint
-- is the door.
--
-- THE SECOND DOOR. Closing the RPC alone would leave the table door open:
-- 798's topup_owner_insert policy lets any authenticated caller INSERT a
-- clean pending row directly (PostgREST), bypassing the role refusal, the
-- proof-path ownership check, the receiver snapshot and the owner
-- notification - and approve_topup_request would still approve it. The
-- security re-review on #1803 (comment 7712061135) found this door open
-- and held the merge on closing it in this same change.
--
-- THE FIX. Two refusals on the same predicate. In the RPC: one role
-- refusal, immediately after the auth check and before the amount guard,
-- the idempotency path, the INSERT and the owner notification - read the
-- caller's role from public.users.role (the way 794 reads it) and refuse
-- 'customer' with TOPUP_DISABLED; a caller with no profile row is refused
-- too - fail closed. The refusal returns the same jsonb shape as every
-- other guard in this function ({ok:false, code:...}), so no client
-- release is needed for the code to mean something. On the table:
-- topup_owner_insert keeps every 798 constraint and gains a payer
-- allowlist - public.get_user_role(auth.uid()) must be merchant, driver,
-- provider or delivery - so a customer or profile-less direct INSERT is
-- refused by RLS (42501) while payer direct inserts keep working. The
-- postcheck reads pg_policies and refuses if any other permissive
-- INSERT/UPDATE/ALL policy for authenticated/public survives on the
-- table, so the door cannot stay open through a policy this file did
-- not name.
--
-- WHAT THIS DOES NOT CHANGE. Merchant, driver, provider and delivery
-- funding of commission/insurance wallets goes through this same RPC and
-- is untouched: the refusal is on the customer role only, and the RPC
-- derives account_id from auth.uid(), so no payer path depends on the
-- customer branch. The signature, the grants (authenticated keeps EXECUTE -
-- the payer paths need it), SECURITY DEFINER, search_path, the 1266
-- NaN/Infinity predicate, the proof-path ownership check, the idempotency
-- path, the owner notifications and the EXCEPTION handler all stay.
--
-- FLIP CONDITION. Lift this guard in the same change that flips
-- kWalletTopUpEnabled and lands the wallet debit at checkout (the client
-- records the full flip list in wallet_flags.dart). Until then a customer
-- request cannot be created, so none can be approved.
--
-- PIN. The replaced body is the 1266 body, pinned the way 1266 pins it:
-- stripped length 4589, md5 of the body with trailing newlines stripped
-- 0a048a545c7ef0b2547711941024eec5. The body this file installs is pinned
-- the same way after the replace: stripped length 5433, md5
-- 264320b83d43883e076994aa66985be1. A replace that ran and stored something
-- else raises instead of passing.
--
-- Depends on 1266 (the body this file replaces and re-pins), 794 (the
-- public.users.role read this guard follows) and 798 (the
-- topup_owner_insert policy form this file restricts, and the
-- get_user_role self-read the policy calls). Rollback:
-- 1380_create_topup_request_customer_gate_rollback.sql restores the 1266
-- body and the 798 policy verbatim.

SET LOCAL lock_timeout = '10s';

DO $guard$
DECLARE
  v_prosrc text;
  v_len    int;
  v_md5    text;
  v_pol    text;
  v_extra  int;
BEGIN
  SELECT p.prosrc INTO v_prosrc
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1380: create_topup_request(numeric,text,text,text,text,text) is missing';
  END IF;

  v_len := length(rtrim(v_prosrc, E'\n'));
  v_md5 := md5(rtrim(v_prosrc, E'\n'));
  RAISE NOTICE '1380 pre-image: stripped length %, md5 %', v_len, v_md5;

  IF v_len <> 4589 OR v_md5 <> '0a048a545c7ef0b2547711941024eec5' THEN
    RAISE EXCEPTION '1380: create_topup_request is not the 1266 body this draft was written against (live stripped length %, md5 %) - re-pin', v_len, v_md5;
  END IF;
  IF position('-Infinity' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1380: the 1266 NaN/Infinity predicate is not in the body - re-pin';
  END IF;
  IF position('TOPUP_DISABLED' in v_prosrc) > 0 THEN
    RAISE EXCEPTION '1380: the body already carries the customer refusal - nothing to do';
  END IF;

  -- The direct-INSERT door: the live policy must be the 798 form this
  -- file restricts, and no other permissive write policy for
  -- authenticated/public may exist beside it.
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NULL THEN
    RAISE EXCEPTION '1380: topup_owner_insert is missing - re-pin';
  END IF;
  IF position('get_user_role' in v_pol) > 0 THEN
    RAISE EXCEPTION '1380: topup_owner_insert already carries the payer allowlist - nothing to do';
  END IF;
  IF position('pending' in v_pol) = 0
     OR position('reviewed_by' in v_pol) = 0
     OR position('receiver_wallet_snapshot' in v_pol) = 0 THEN
    RAISE EXCEPTION '1380: topup_owner_insert is not the 798 form (%); re-pin first', v_pol;
  END IF;
  SELECT count(*) INTO v_extra FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('INSERT','UPDATE','ALL')
     AND roles && ARRAY['authenticated','public']::name[]
     AND policyname <> 'topup_owner_insert';
  IF v_extra <> 0 THEN
    RAISE EXCEPTION '1380: % other permissive write policy(ies) for authenticated/public on topup_requests - re-pin first', v_extra;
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

-- The table door: keep every 798 constraint, add the payer allowlist.
DROP POLICY IF EXISTS topup_owner_insert ON public.topup_requests;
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
    AND public.get_user_role(auth.uid()) IN ('merchant','driver','provider','delivery')
  );

DO $post$
DECLARE
  v_prosrc text;
  v_secdef boolean;
  v_cfg    text[];
  v_pol    text;
  v_n      int;
BEGIN
  SELECT p.prosrc, p.prosecdef, p.proconfig
    INTO v_prosrc, v_secdef, v_cfg
    FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;

  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '1380: the function is gone after the replace';
  END IF;
  IF position('TOPUP_DISABLED' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1380: the customer refusal is not in the body';
  END IF;
  IF position('NaN' in v_prosrc) = 0 OR position('-Infinity' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '1380: the 1266 NaN/Infinity predicate is not in the body';
  END IF;
  IF NOT v_secdef THEN
    RAISE EXCEPTION '1380: create_topup_request lost SECURITY DEFINER';
  END IF;
  IF v_cfg IS NULL OR NOT EXISTS (SELECT 1 FROM unnest(v_cfg) c WHERE c LIKE 'search_path=%') THEN
    RAISE EXCEPTION '1380: create_topup_request lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_topup_request(numeric,text,text,text,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1380: authenticated lost EXECUTE - this file changes no grant';
  END IF;

  IF length(rtrim(v_prosrc, E'\n')) <> 5433
     OR md5(rtrim(v_prosrc, E'\n')) <> '264320b83d43883e076994aa66985be1' THEN
    RAISE EXCEPTION '1380 postcheck: the installed body is stripped length %, md5 %, not 5433 / 264320b83d43883e076994aa66985be1',
      length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n'));
  END IF;
  RAISE NOTICE '1380 post-image: stripped length %, md5 % (raw prosrc length %)',
    length(rtrim(v_prosrc, E'\n')), md5(rtrim(v_prosrc, E'\n')), length(v_prosrc);

  -- The table door is closed to the same callers the RPC refuses.
  SELECT with_check INTO v_pol FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND policyname = 'topup_owner_insert';
  IF v_pol IS NULL THEN
    RAISE EXCEPTION '1380 postcheck: topup_owner_insert is gone after the replace';
  END IF;
  IF position('pending' in v_pol) = 0
     OR position('reviewed_by' in v_pol) = 0
     OR position('receiver_wallet_snapshot' in v_pol) = 0
     OR position('get_user_role' in v_pol) = 0
     OR position('merchant' in v_pol) = 0
     OR position('driver' in v_pol) = 0
     OR position('provider' in v_pol) = 0
     OR position('delivery' in v_pol) = 0 THEN
    RAISE EXCEPTION '1380 postcheck: topup_owner_insert is not the restricted form: %', v_pol;
  END IF;
  SELECT count(*) INTO v_n FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('INSERT','ALL')
     AND roles && ARRAY['authenticated','public']::name[];
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1380 postcheck: % permissive INSERT/ALL policies for authenticated/public on topup_requests, expected exactly 1 (topup_owner_insert)', v_n;
  END IF;
  SELECT count(*) INTO v_n FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('UPDATE','ALL')
     AND roles && ARRAY['authenticated','public']::name[];
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1380 postcheck: % permissive UPDATE/ALL policies for authenticated/public on topup_requests - a write door survives', v_n;
  END IF;
  RAISE NOTICE '1380: create_topup_request refuses the customer role with TOPUP_DISABLED and topup_owner_insert refuses customer/profile-less direct inserts; payer roles untouched';
END
$post$;
