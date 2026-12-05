-- PIN RULE: every md5 pin that names the body this migration INSTALLS must
-- be computed from a clean apply of the migration (md5 of pg_proc.prosrc, or
-- of the text between the function's dollar-quote tags in the migration),
-- never copied from the pre-migration body and never carried over after the
-- migration text changes. Renumbering edits comments inside the body and
-- changes its hash: recompute the pin whenever the migration file changes.
-- Only the pre-image pin comes from the old (live) body.

-- Rollback for 762: request_withdrawal goes back to the pinned live
-- pre-image (423 body, 4 args) and withdrawal_requests loses the
-- payment_details column.
--
-- GUARD: the rollback refuses to run while any OPEN withdrawal request
-- (pending or approved, not yet paid or rejected) still carries payment
-- details: dropping the column would destroy the only record of where that
-- money must go. Pay or reject those requests first. It also restores the
-- 605 admin_list_withdrawal_requests body (pinned both ways).
--
-- WARNING: after this rollback a withdrawal request carries no payment
-- data again (R4-CAP-07 returns): even an approved withdrawal has nowhere
-- a number to send the money to. Existing payment_details values are
-- DROPPED with the column. That is the pre-762 behaviour, restored
-- deliberately.
--
-- Both directions are pinned: the body being replaced must be the 762
-- body, and the restored body must hash back to the live pre-image md5
-- 03084368fdb54b0b454b2fc3a39187d8 (length 3861). Run as the migration
-- owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public.request_withdrawal(uuid,double precision,text,text,text)'::regprocedure;
  v_src text;
  c_762_md5 constant text := 'cd171627ebb1658f067cffaf681a31d3';
  c_pre_md5 constant text := '03084368fdb54b0b454b2fc3a39187d8';
  c_762_list_md5 constant text := 'fb8c765a00408846357fab0935d0e47f';
  c_pre_list_md5 constant text := '18e413aa7f0800e20e397a91f54a0de8';
  v_open int;
  v_list_old text := $fn2$CREATE OR REPLACE FUNCTION public.admin_list_withdrawal_requests(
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
             r.reviewed_by, r.rejection_reason, r.paid_by
        FROM public.withdrawal_requests r
        LEFT JOIN public.drivers d ON d.id = r.driver_id
       WHERE (p_status IS NULL OR p_status = 'all' OR r.status = p_status)
       ORDER BY r.created_at
       LIMIT least(greatest(coalesce(p_limit, 50), 1), 200)) x), '[]'::jsonb));
END $$;$fn2$;
  v_old text := $fn$CREATE FUNCTION public.request_withdrawal(p_driver_id uuid, p_amount double precision, p_method text DEFAULT 'bank'::text, p_idempotency_key text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $body$
DECLARE
  v_owner uuid;
  v_balance numeric;
  v_id uuid;
  v_amount numeric;
  v_req_amount numeric(10,2);
  v_status text;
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

  INSERT INTO public.withdrawal_requests (driver_id, amount, status, method, idempotency_key)
  VALUES (p_driver_id, v_req_amount, 'pending', p_method, p_idempotency_key)
  RETURNING id INTO v_id;
  INSERT INTO public.driver_earnings (driver_id, type, amount, description)
  VALUES (p_driver_id, 'withdrawal', -v_req_amount, 'Withdrawal request');
  UPDATE public.drivers SET earnings_balance = v_balance - v_req_amount WHERE id = p_driver_id;
  RETURN jsonb_build_object('success', true, 'withdrawal_id', v_id);
END;
$body$;
$fn$;
BEGIN
  SELECT count(*) INTO v_open FROM public.withdrawal_requests
   WHERE payment_details IS NOT NULL AND status IN ('pending','approved');
  IF v_open > 0 THEN
    RAISE EXCEPTION '762 rollback aborted: % open withdrawal request(s) still carry payment details; pay or reject them first', v_open;
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.admin_list_withdrawal_requests(text,integer)'::regprocedure;
  IF md5(v_src) <> c_762_list_md5 THEN
    RAISE EXCEPTION '762 rollback aborted: live admin_list_withdrawal_requests body is not the 762 body';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  IF md5(v_src) <> c_762_md5 THEN
    RAISE EXCEPTION '762 rollback aborted: live body is not the 762 body';
  END IF;
  DROP FUNCTION public.request_withdrawal(uuid, double precision, text, text, text);
  EXECUTE v_old;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.request_withdrawal(uuid,double precision,text,text)'::regprocedure;
  IF md5(v_src) <> c_pre_md5 THEN
    RAISE EXCEPTION '762 rollback aborted: restored body does not match the pre-image';
  END IF;
  EXECUTE v_list_old;
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.admin_list_withdrawal_requests(text,integer)'::regprocedure;
  IF md5(v_src) <> c_pre_list_md5 THEN
    RAISE EXCEPTION '762 rollback aborted: restored admin_list_withdrawal_requests body does not match the 605 body';
  END IF;
  ALTER TABLE public.withdrawal_requests DROP COLUMN payment_details;
END
$rollback$;

REVOKE ALL ON FUNCTION public.request_withdrawal(uuid, double precision, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.request_withdrawal(uuid, double precision, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(uuid, double precision, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(uuid, double precision, text, text) TO postgres;
GRANT EXECUTE ON FUNCTION public.request_withdrawal(uuid, double precision, text, text) TO service_role;
