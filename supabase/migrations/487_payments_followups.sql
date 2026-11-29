-- 487: payments follow-ups. Account id on submitted payments, no confirming
-- payments on cancelled orders, and a reconcile job for pushes that never
-- got an answer from the send-push function.

ALTER TABLE public.order_payments
  ADD COLUMN IF NOT EXISTS account_id uuid REFERENCES public.merchant_payment_accounts(id) ON DELETE SET NULL;

DROP FUNCTION IF EXISTS public.customer_submit_order_payment(uuid, text, numeric, text, text, text, text);

CREATE OR REPLACE FUNCTION public.customer_submit_order_payment(
  p_order_id uuid, p_kind text, p_amount numeric, p_method text,
  p_transfer_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL, p_account_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_dep numeric;
  v_conf numeric;
  v_pend numeric;
  v_conf_dep numeric;
  v_pend_dep numeric;
  v_id uuid;
  v_acc public.merchant_payment_accounts%rowtype;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_kind NOT IN ('deposit','balance') THEN RAISE EXCEPTION 'BAD_KIND'; END IF;
  IF p_method NOT IN ('instapay','vodafone_cash','bank_transfer') THEN RAISE EXCEPTION 'METHOD_NOT_SUPPORTED'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'BAD_AMOUNT'; END IF;
  p_amount := round(p_amount, 2);
  IF p_proof_path IS NOT NULL AND p_proof_path <> ''
     AND split_part(p_proof_path, '/', 1) IS DISTINCT FROM v_uid::text THEN
    RAISE EXCEPTION 'PROOF_PATH_FORBIDDEN';
  END IF;
  IF p_idempotency_key IS NOT NULL AND p_idempotency_key <> '' THEN
    SELECT id INTO v_id FROM public.order_payments WHERE created_by = v_uid AND idempotency_key = p_idempotency_key;
    IF FOUND THEN RETURN jsonb_build_object('ok', true, 'id', v_id, 'code', 'ALREADY_EXISTS'); END IF;
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.user_id IS DISTINCT FROM v_uid THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF v_order.status = 'cancelled' THEN RAISE EXCEPTION 'ORDER_CLOSED'; END IF;
  IF p_account_id IS NOT NULL THEN
    SELECT * INTO v_acc FROM public.merchant_payment_accounts
     WHERE id = p_account_id AND merchant_id = v_order.merchant_id AND is_active;
    IF NOT FOUND OR v_acc.method IS DISTINCT FROM p_method THEN RAISE EXCEPTION 'ACCOUNT_NOT_FOUND'; END IF;
  END IF;
  SELECT coalesce(sum(amount) FILTER (WHERE status = 'confirmed'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'pending'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'confirmed' AND kind = 'deposit'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'pending' AND kind = 'deposit'), 0)
    INTO v_conf, v_pend, v_conf_dep, v_pend_dep
    FROM public.order_payments WHERE order_id = p_order_id;
  IF p_kind = 'deposit' THEN
    SELECT amount INTO v_dep FROM public.order_deposit_terms WHERE order_id = p_order_id;
    IF v_dep IS NULL THEN RAISE EXCEPTION 'NO_DEPOSIT_SET'; END IF;
    IF p_amount > v_dep - v_conf_dep - v_pend_dep THEN RAISE EXCEPTION 'EXCEEDS_DEPOSIT'; END IF;
  END IF;
  IF p_amount > v_order.total_amount - v_conf - v_pend THEN RAISE EXCEPTION 'EXCEEDS_OUTSTANDING'; END IF;
  INSERT INTO public.order_payments(order_id, kind, amount, method, account_id, transfer_reference, proof_path, created_by, idempotency_key)
  VALUES (p_order_id, p_kind, p_amount, p_method, p_account_id, nullif(btrim(p_transfer_reference), ''), nullif(p_proof_path, ''), v_uid, nullif(p_idempotency_key, ''))
  RETURNING id INTO v_id;
  PERFORM public._order_payment_notify((SELECT m.owner_user_id FROM public.merchants m WHERE m.id = v_order.merchant_id),
    'دفعة جديدة محتاجة تأكيد 💰',
    'العميل بلّغ عن تحويل ' || p_amount::text || ' جنيه. راجعه وأكد الاستلام.',
    p_order_id, 'payment_reported', 'order-pay-new-' || v_id::text, false);
  RETURN jsonb_build_object('ok', true, 'id', v_id, 'status', 'pending');
END;
$function$;

CREATE OR REPLACE FUNCTION public.merchant_decide_order_payment(
  p_payment_id uuid, p_confirm boolean, p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_pay public.order_payments%rowtype;
  v_order public.orders%rowtype;
  v_conf numeric;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF p_confirm IS NULL THEN RAISE EXCEPTION 'BAD_DECISION'; END IF;
  SELECT * INTO v_pay FROM public.order_payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_NOT_FOUND'; END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = v_pay.order_id FOR UPDATE;
  IF NOT public._is_merchant_owner_only(v_order.merchant_id) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF v_pay.status <> 'pending' THEN RAISE EXCEPTION 'ALREADY_DECIDED'; END IF;
  IF p_confirm AND v_order.status = 'cancelled' THEN RAISE EXCEPTION 'ORDER_CLOSED'; END IF;
  IF p_confirm THEN
    SELECT coalesce(sum(amount), 0) INTO v_conf FROM public.order_payments
     WHERE order_id = v_pay.order_id AND status = 'confirmed';
    IF v_conf + v_pay.amount > v_order.total_amount THEN RAISE EXCEPTION 'EXCEEDS_TOTAL'; END IF;
  END IF;
  UPDATE public.order_payments
     SET status = CASE WHEN p_confirm THEN 'confirmed' ELSE 'rejected' END,
         rejection_reason = CASE WHEN p_confirm THEN NULL ELSE left(nullif(btrim(p_reason), ''), 300) END,
         decided_by = v_uid, decided_at = now()
   WHERE id = p_payment_id;
  PERFORM public._order_payment_notify(v_order.user_id,
    CASE WHEN p_confirm THEN 'تم تأكيد دفعتك ✅' ELSE 'الدفعة اترفضت ❌' END,
    CASE WHEN p_confirm THEN 'المتجر أكد استلام ' || v_pay.amount::text || ' جنيه'
         ELSE COALESCE(NULLIF(left(btrim(p_reason), 300), ''), 'المتجر ما استلمش التحويل. راجع التفاصيل وابعته تاني.') END,
    v_pay.order_id, CASE WHEN p_confirm THEN 'payment_confirmed' ELSE 'payment_rejected' END,
    'order-pay-dec-' || p_payment_id::text, true);
  RETURN jsonb_build_object('ok', true, 'id', p_payment_id, 'status', CASE WHEN p_confirm THEN 'confirmed' ELSE 'rejected' END);
END;
$function$;

REVOKE ALL ON FUNCTION public.customer_submit_order_payment(uuid, text, numeric, text, text, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_submit_order_payment(uuid, text, numeric, text, text, text, text, uuid) TO authenticated;
REVOKE ALL ON FUNCTION public.merchant_decide_order_payment(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_decide_order_payment(uuid, boolean, text) TO authenticated;

-- Pushes stuck in 'pending' for over 10 minutes never got an answer.
CREATE OR REPLACE FUNCTION public.reconcile_pending_pushes()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_n integer;
BEGIN
  PERFORM set_config('app.notify_dispatch', 'true', true);
  UPDATE public.notifications
     SET push_status = 'failed', push_error = 'no_response'
   WHERE push_status = 'pending' AND send_push IS TRUE
     AND created_at < now() - interval '10 minutes';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$function$;
REVOKE ALL ON FUNCTION public.reconcile_pending_pushes() FROM PUBLIC, anon, authenticated;

SELECT cron.schedule('reconcile-pending-pushes', '*/10 * * * *', 'SELECT public.reconcile_pending_pushes()')
 WHERE NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'reconcile-pending-pushes');
