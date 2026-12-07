-- 1048_withdrawal_caps_rollback.sql
--
-- Restores the two bodies 1048 replaced, verbatim from the chain:
--   request_withdrawal       423's four-argument body with 749's balance read in place
--                            (md5 4dce072d34c633570632b9689d2c1e30, length 3964). NOT 423's
--                            own text: 749 patches that body in place, and restoring 423's
--                            version here would revert 749 on a money path. This file restores
--                            the body 1048 replaced, which is the chain's post-image.
--   admin_review_withdrawal  887_admin_review_withdrawal_region.sql:57 (md5 4f055e867be9e03b0bbf524332c2ee74, length 5109)
--
-- The guard refuses to run unless both installed bodies are the ones 1048 wrote
-- (37773423e923c775127ba5b2f9db8bac / 2358 and 87d68b9cdc74ed4ef1e04aaed5ed3f18 / 7055), so
-- a rollback cannot discard a later replacement.
--
-- Restoring these bodies restores the defect 1048 closes: a captain may request the whole
-- balance in one request, any number of times a day, and any admin holding
-- FINANCIAL_SETTLEMENT_APPROVE may approve a captain's withdrawal.
--
-- The helper functions and withdrawal_limits() are dropped: they exist only for this cap.
-- The EXECUTE grants on the two restored bodies are untouched; CREATE OR REPLACE keeps the
-- pg_proc row and its ACL.

do $verify$
declare v_rw text; v_ar text; v_rw_len int; v_ar_len int;
begin
  select md5(p.prosrc), length(p.prosrc) into v_rw, v_rw_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'request_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid, p_amount double precision, p_method text, p_idempotency_key text';
  select md5(p.prosrc), length(p.prosrc) into v_ar, v_ar_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'admin_review_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_approve boolean, p_reason text';

  if v_rw is null or v_ar is null then
    raise exception '1048 rollback aborted: request_withdrawal or admin_review_withdrawal is absent.';
  end if;
  if v_rw <> '3cf50f575472f8e09654ac23cc2256a2' or v_rw_len <> 5032 then
    raise exception '1048 rollback aborted: request_withdrawal is md5 %, length %, not the body 1048 wrote (3cf50f575472f8e09654ac23cc2256a2, 5032). Something replaced it after 1048; read it before rolling back over it.', v_rw, v_rw_len;
  end if;
  if v_ar <> '87d68b9cdc74ed4ef1e04aaed5ed3f18' or v_ar_len <> 7055 then
    raise exception '1048 rollback aborted: admin_review_withdrawal is md5 %, length %, not the body 1048 wrote (87d68b9cdc74ed4ef1e04aaed5ed3f18, 7055). Something replaced it after 1048; read it before rolling back over it.', v_ar, v_ar_len;
  end if;
end;
$verify$;

CREATE OR REPLACE FUNCTION public.request_withdrawal(p_driver_id uuid, p_amount double precision, p_method text DEFAULT 'bank'::text, p_idempotency_key text DEFAULT NULL::text)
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

  -- 749: the cash fare the captain already collected is not withdrawable
  -- (_driver_withdrawable_balance). The withdrawal debits still count.
  v_balance := public._driver_withdrawable_balance(p_driver_id);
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
$function$
;

CREATE OR REPLACE FUNCTION public.admin_review_withdrawal(p_request_id uuid, p_approve boolean, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_req public.withdrawal_requests%ROWTYPE;
  v_driver_id uuid;
  v_driver public.drivers%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  -- 601 (H1): approving or rejecting a withdrawal moves driver money, so it
  -- needs the financial-settlement approve permission (has_permission lets
  -- the owner through; any other admin needs an explicit grant), exactly
  -- like admin_review_payout (557).
  -- 805: the region of the captain whose money moves. A NULL region on the
  -- account falls back to the root region (country scope), so a root-scoped
  -- grant satisfies it and a governorate-scoped grant does not. Refuse only
  -- when even the root cannot be resolved; never pass NULL to has_permission,
  -- because 648 treats a NULL region as "any grant row counts".
  IF public._withdrawal_request_region(p_request_id) IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'REGION_UNRESOLVED');
  END IF;
  IF NOT public.has_permission('FINANCIAL_SETTLEMENT_APPROVE', public._withdrawal_request_region(p_request_id)) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF p_approve IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_DECISION');
  END IF;
  -- A rejection without a reason leaves the driver (and the audit row)
  -- with no explanation for why their held money was returned.
  IF NOT p_approve AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOTE_REQUIRED');
  END IF;

  -- Lock order (423): drivers row FIRST, request row second, so a review
  -- and a concurrent new request serialize instead of deadlocking.
  SELECT r.driver_id INTO v_driver_id
    FROM public.withdrawal_requests r WHERE r.id = p_request_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  SELECT * INTO v_driver FROM public.drivers WHERE id = v_driver_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;

  SELECT * INTO v_req FROM public.withdrawal_requests
   WHERE id = p_request_id FOR UPDATE;
  IF NOT FOUND OR v_req.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  IF v_req.driver_id IS DISTINCT FROM v_driver_id THEN
    RETURN jsonb_build_object('ok', false, 'code', 'DRIVER_RETARGETED');
  END IF;
  -- 601 (H1): the driver must never review their own withdrawal, even when
  -- they also hold the settlement-approve permission.
  IF v_driver.user_id = auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'code', 'SELF_REVIEW_NOT_ALLOWED');
  END IF;

  IF p_approve THEN
    UPDATE public.withdrawal_requests
       SET status = 'approved', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = NULL
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_APPROVED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal approved',
      'Your withdrawal request was approved.', 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'approved'), true);
  ELSE
    -- 601 (H1): the request-time hold is reversed here. request_withdrawal
    -- (423) deducted the amount up front (negative driver_earnings row +
    -- drivers.earnings_balance); until this migration a rejection left the
    -- money deducted with no coded path to return it. The compensating
    -- row restores the ledger, and the cached balance is recomputed from
    -- the ledger (the same SUM definition 423 uses for its balance check).
    INSERT INTO public.driver_earnings (driver_id, type, amount, description)
    VALUES (v_req.driver_id, 'withdrawal', v_req.amount,
            'Withdrawal request rejected: hold released (' || p_request_id::text || ')');
    UPDATE public.drivers
       SET earnings_balance = public._driver_withdrawable_balance(v_req.driver_id)
     WHERE id = v_req.driver_id;
    UPDATE public.withdrawal_requests
       SET status = 'rejected', processed_at = now(),
           reviewed_by = auth.uid(), rejection_reason = btrim(p_reason)
     WHERE id = p_request_id;
    PERFORM public.log_admin_action(
      'WITHDRAWAL_REJECTED', 'withdrawal_request', p_request_id::text, NULL,
      jsonb_build_object('amount', v_req.amount, 'driver_id', v_req.driver_id),
      p_reason, 'GLOBAL');
    INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
    VALUES (v_driver.user_id, 'Withdrawal rejected',
      btrim(p_reason), 'withdrawal',
      jsonb_build_object('withdrawal_request_id', p_request_id, 'amount', v_req.amount, 'status', 'rejected'), true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$
;


do $pins$
declare v_rw text; v_ar text; v_rw_len int; v_ar_len int;
begin
  select md5(p.prosrc), length(p.prosrc) into v_rw, v_rw_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'request_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_driver_id uuid, p_amount double precision, p_method text, p_idempotency_key text';
  select md5(p.prosrc), length(p.prosrc) into v_ar, v_ar_len
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'admin_review_withdrawal'
     and pg_get_function_identity_arguments(p.oid) = 'p_request_id uuid, p_approve boolean, p_reason text';

  if v_rw <> '4dce072d34c633570632b9689d2c1e30' or v_rw_len <> 3964 then
    raise exception '1048 rollback post-pin failed: request_withdrawal restored as md5 %, length %, not the body it should have restored (4dce072d34c633570632b9689d2c1e30, 3964).', v_rw, v_rw_len;
  end if;
  if v_ar <> '4f055e867be9e03b0bbf524332c2ee74' or v_ar_len <> 5109 then
    raise exception '1048 rollback post-pin failed: admin_review_withdrawal restored as md5 %, length %, not the shipped body (4f055e867be9e03b0bbf524332c2ee74, 5109).', v_ar, v_ar_len;
  end if;
end;
$pins$;

drop function if exists public.withdrawal_limits();
drop function if exists public._withdrawal_daily_used(uuid);
drop function if exists public._withdrawal_day_start();
drop function if exists public._withdrawal_daily_limit();
drop function if exists public._withdrawal_request_limit();
