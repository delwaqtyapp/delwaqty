-- 762 (R4-CAP-07): a withdrawal request can finally be paid — it now
-- carries the payment data.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): the
-- withdrawal dialog asks for the amount only, the RPC takes amount + a
-- hardcoded method ('bank'), and withdrawal_requests has no column for
-- payment data at all. Even an approved withdrawal has nowhere a number to
-- send the money to. The captain's phone is the only contact on file.
--
-- Fix:
--   * withdrawal_requests gains payment_details text (free-form: bank
--     account / InstaPay handle / wallet number — the METHOD list itself
--     is owner decision #9 and is deliberately NOT hard-coded here; the
--     existing method column keeps carrying the method string);
--   * request_withdrawal gains p_payment_details (5th arg, default NULL):
--     trimmed, capped at 500 chars (invalid_payment_details otherwise),
--     stored on the request row. The RPC stays permissive for old clients
--     that omit it; the new captain dialog requires it client-side.
--   * Signature change follows the 423 pattern: DROP the 4-arg form, CREATE
--     the 5-arg form. Named-parameter callers (the app) and 4-arg
--     positional callers (pgTAP) keep working unchanged.
--
-- Pre-image, pinned: the live 423 body was reproduced byte-for-byte from
-- supabase/migrations/423_request_withdrawal_idempotency.sql — prosrc md5
-- 03084368fdb54b0b454b2fc3a39187d8, length 3861. The gate below aborts on
-- any drift, so this file can never patch a body it was not written
-- against. Security reviewer to confirm the pin against live prod before
-- apply.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 679. Rollback:
-- supabase/rollback/762_withdrawal_payment_details_rollback.sql.

DO $pre762$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.request_withdrawal(uuid,double precision,text,text)'::regprocedure))
     <> '03084368fdb54b0b454b2fc3a39187d8' THEN
    RAISE EXCEPTION '762 aborted: request_withdrawal pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre762$;

ALTER TABLE public.withdrawal_requests ADD COLUMN payment_details text;

-- 423 pattern: the DROP is intentionally not IF-EXISTS guarded. Re-running
-- after a successful apply fails loudly here and aborts the transaction.
DROP FUNCTION public.request_withdrawal(uuid, double precision, text, text);

CREATE FUNCTION public.request_withdrawal(p_driver_id uuid, p_amount double precision, p_method text DEFAULT 'bank'::text, p_idempotency_key text DEFAULT NULL::text, p_payment_details text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
  v_balance numeric;
  v_id uuid;
  v_amount numeric;
  v_req_amount numeric(10,2);
  v_status text;
  v_details text;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'unauthenticated');
  END IF;
  -- 423: bound the optional idempotency key (nonempty after trim,
  -- length-capped) before it is stored or indexed.
  IF p_idempotency_key IS NOT NULL
     AND (btrim(p_idempotency_key) = '' OR length(p_idempotency_key) > 128) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_idempotency_key');
  END IF;

  -- 423 v2 (#132): normalize and validate the amount ONCE, before the
  -- idempotent replay below, so a keyed retry with a NULL or malformed
  -- amount fails validation instead of bypassing the replay check.
  -- The stored amount column is numeric(10,2); the canonical 2dp value is
  -- used for the replay comparison, the request row, the ledger entry and
  -- the balance counter, so a same-key retry always compares equal.
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_amount');
  END IF;
  IF round(p_amount::numeric, 2) <> p_amount THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_amount');
  END IF;
  v_req_amount := round(p_amount::numeric, 2);

  -- 762: payment details are the missing half of a payable withdrawal
  -- (R4-CAP-07). The RPC stays permissive — old clients may still omit
  -- them — but anything supplied is trimmed and length-capped before it
  -- is stored. The new captain dialog requires details client-side.
  v_details := NULLIF(btrim(p_payment_details), '');
  IF v_details IS NOT NULL AND length(v_details) > 500 THEN
    RETURN jsonb_build_object('success', false, 'reason', 'invalid_payment_details');
  END IF;

  -- Lock the drivers row FOR UPDATE first, held for the whole
  -- check + insert (unchanged from the pre-423 body).
  SELECT user_id INTO v_owner FROM public.drivers WHERE id = p_driver_id FOR UPDATE;
  IF v_owner IS NULL THEN
    RETURN jsonb_build_object('success', false, 'reason', 'driver_not_found');
  END IF;
  IF v_owner IS DISTINCT FROM auth.uid() THEN
    RETURN jsonb_build_object('success', false, 'reason', 'forbidden');
  END IF;

  -- 423: idempotent retry. A client retry (double-tap, timeout, app
  -- restart) with the same key and the same amount returns the original
  -- request instead of creating a second one. The same key with a
  -- different amount is a conflict, not a silent replay.
  IF p_idempotency_key IS NOT NULL THEN
    SELECT r.id, r.amount, r.status INTO v_id, v_amount, v_status
      FROM public.withdrawal_requests r
     WHERE r.driver_id = p_driver_id AND r.idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_amount <> v_req_amount THEN
        RETURN jsonb_build_object('success', false, 'reason', 'idempotency_conflict',
                                  'withdrawal_id', v_id, 'amount', v_amount, 'status', v_status);
      END IF;
      RETURN jsonb_build_object('success', true, 'withdrawal_id', v_id, 'duplicate', true,
                                'amount', v_amount, 'status', v_status);
    END IF;
  END IF;

  SELECT COALESCE(SUM(amount), 0) INTO v_balance FROM public.driver_earnings WHERE driver_id = p_driver_id;
  IF v_req_amount > v_balance THEN
    RETURN jsonb_build_object('success', false, 'reason', 'insufficient_balance');
  END IF;

  -- 423: one pending request per driver (backstopped by the
  -- withdrawal_requests_one_pending_per_driver unique index).
  IF EXISTS (
    SELECT 1 FROM public.withdrawal_requests
     WHERE driver_id = p_driver_id AND status = 'pending'
  ) THEN
    RETURN jsonb_build_object('success', false, 'reason', 'pending_exists');
  END IF;

  INSERT INTO public.withdrawal_requests (driver_id, amount, status, method, idempotency_key, payment_details)
  VALUES (p_driver_id, v_req_amount, 'pending', p_method, p_idempotency_key, v_details)
  RETURNING id INTO v_id;
  INSERT INTO public.driver_earnings (driver_id, type, amount, description)
  VALUES (p_driver_id, 'withdrawal', -v_req_amount, 'Withdrawal request');
  UPDATE public.drivers SET earnings_balance = v_balance - v_req_amount WHERE id = p_driver_id;
  RETURN jsonb_build_object('success', true, 'withdrawal_id', v_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.request_withdrawal(uuid, double precision, text, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.request_withdrawal(uuid, double precision, text, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(uuid, double precision, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(uuid, double precision, text, text, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(uuid, double precision, text, text, text) TO service_role;

-- The finance queue must show where the money goes. admin_list_withdrawal_requests
-- (605) did not select payment_details, so the person approving still had to
-- phone the driver. Same signature, same gate, one more column (NULL for
-- requests made before this migration). Pre-image pinned: the body below
-- replaces the repo 605 body (md5 18e413aa7f0800e20e397a91f54a0de8); the gate aborts on any drift.
-- Confirm the pin against live prod before apply.
DO $pre_list$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc
          WHERE oid = 'public.admin_list_withdrawal_requests(text,integer)'::regprocedure))
     <> '18e413aa7f0800e20e397a91f54a0de8' THEN
    RAISE EXCEPTION 'admin_list_withdrawal_requests pre-image md5 mismatch - re-pin from prod';
  END IF;
END
$pre_list$;

CREATE OR REPLACE FUNCTION public.admin_list_withdrawal_requests(
  p_status text DEFAULT 'pending', p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER STABLE SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- Same permission as admin_review_withdrawal, so the list and the
  -- action agree.
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_status IS NOT NULL AND p_status NOT IN ('all','pending','approved','rejected','paid') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS');
  END IF;
  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'requests', coalesce((
    SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at) FROM (
      SELECT r.id, r.driver_id, d.full_name AS driver_name, r.amount,
             r.method, r.status, r.created_at, r.processed_at,
             r.reviewed_by, r.rejection_reason, r.paid_by,
             r.payment_details
        FROM public.withdrawal_requests r
        LEFT JOIN public.drivers d ON d.id = r.driver_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;

GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO postgres;
GRANT EXECUTE ON FUNCTION public.admin_list_withdrawal_requests(text, integer) TO service_role;
REVOKE ALL ON FUNCTION public.admin_list_withdrawal_requests(text, integer) FROM PUBLIC;

NOTIFY pgrst, 'reload schema';
