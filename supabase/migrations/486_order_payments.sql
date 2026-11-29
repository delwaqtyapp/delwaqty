-- 486: order deposit and payment ledger.
-- * order_deposit_terms: the merchant sets a deposit amount per order.
-- * order_payments: customer-submitted transfers (instapay / vodafone_cash /
--   bank_transfer, 'wallet' and 'cash' reserved) the merchant confirms or rejects.
--   No money moves in the app; this records transfers made outside it.
-- * merchant_payment_accounts: where the customer should send money.
-- orders and orders.payment_status are NOT touched. All writes go through the
-- SECURITY DEFINER RPCs below; the tables have no write policies.

CREATE TABLE IF NOT EXISTS public.order_deposit_terms (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  amount numeric(12,2) NOT NULL CHECK (amount >= 0),
  set_by uuid NOT NULL,
  set_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.merchant_payment_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  method text NOT NULL CHECK (method IN ('instapay','vodafone_cash','bank_transfer','other')),
  display_name text NOT NULL CHECK (length(btrim(display_name)) BETWEEN 1 AND 80),
  account_name text CHECK (account_name IS NULL OR length(account_name) <= 120),
  account_number text CHECK (account_number IS NULL OR length(account_number) <= 80),
  instructions text CHECK (instructions IS NULL OR length(instructions) <= 500),
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS merchant_payment_accounts_merchant_idx
  ON public.merchant_payment_accounts(merchant_id);

CREATE TABLE IF NOT EXISTS public.order_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('deposit','balance')),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  method text NOT NULL CHECK (method IN ('instapay','vodafone_cash','bank_transfer','wallet','cash')),
  transfer_reference text CHECK (transfer_reference IS NULL OR length(transfer_reference) <= 120),
  proof_path text,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','confirmed','rejected')),
  rejection_reason text CHECK (rejection_reason IS NULL OR length(rejection_reason) <= 300),
  created_by uuid NOT NULL,
  decided_by uuid,
  idempotency_key text,
  created_at timestamptz NOT NULL DEFAULT now(),
  decided_at timestamptz
);
CREATE INDEX IF NOT EXISTS order_payments_order_idx ON public.order_payments(order_id);
CREATE UNIQUE INDEX IF NOT EXISTS order_payments_idem_uidx
  ON public.order_payments(created_by, idempotency_key) WHERE idempotency_key IS NOT NULL;

ALTER TABLE public.order_deposit_terms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_payment_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_payments ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.order_deposit_terms, public.merchant_payment_accounts, public.order_payments FROM PUBLIC, anon;
REVOKE ALL ON public.order_deposit_terms, public.merchant_payment_accounts, public.order_payments FROM authenticated;
GRANT SELECT ON public.order_deposit_terms, public.merchant_payment_accounts, public.order_payments TO authenticated;

DROP POLICY IF EXISTS order_deposit_terms_select ON public.order_deposit_terms;
CREATE POLICY order_deposit_terms_select ON public.order_deposit_terms FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.orders o
   WHERE o.id = order_deposit_terms.order_id
     AND (o.user_id = (SELECT auth.uid())
          OR public._is_merchant_owner_only(o.merchant_id)
          OR (public.admin_has_permission('ORDER_VIEW') AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))))
));

DROP POLICY IF EXISTS order_payments_select ON public.order_payments;
CREATE POLICY order_payments_select ON public.order_payments FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM public.orders o
   WHERE o.id = order_payments.order_id
     AND (o.user_id = (SELECT auth.uid())
          OR public._is_merchant_owner_only(o.merchant_id)
          OR (public.admin_has_permission('ORDER_VIEW') AND public._admin_write_scope(public._merchant_region_id(o.merchant_id))))
));

DROP POLICY IF EXISTS merchant_payment_accounts_select ON public.merchant_payment_accounts;
CREATE POLICY merchant_payment_accounts_select ON public.merchant_payment_accounts FOR SELECT TO authenticated
USING (
  public._is_merchant_owner_only(merchant_id)
  OR (is_active AND EXISTS (
        SELECT 1 FROM public.orders o
         WHERE o.merchant_id = merchant_payment_accounts.merchant_id
           AND o.user_id = (SELECT auth.uid())))
  OR (public.admin_has_permission('ORDER_VIEW') AND public._admin_write_scope(public._merchant_region_id(merchant_id)))
);

-- The merchant must be able to open the customer's proof image. Proofs live in
-- the customer's own folder of the private topup-proofs bucket; this lets the
-- owner of the merchant on that order read exactly the files attached to it.
DROP POLICY IF EXISTS order_proofs_select_merchant ON storage.objects;
CREATE POLICY order_proofs_select_merchant ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'topup-proofs'
  AND EXISTS (
    SELECT 1 FROM public.order_payments p
      JOIN public.orders o ON o.id = p.order_id
     WHERE p.proof_path = storage.objects.name
       AND public._is_merchant_owner_only(o.merchant_id)
  )
);

-- Notification helper (Egyptian Arabic, same style as notify_order_events).
-- Internal: not granted to any API role.
CREATE OR REPLACE FUNCTION public._order_payment_notify(
  p_user uuid, p_title text, p_body text, p_order uuid, p_action text,
  p_key text, p_customer boolean)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  INSERT INTO public.notifications
    (user_id, title, body, type, data, deep_link, idempotency_key, priority, send_push)
  SELECT p_user, p_title, p_body, 'order',
         jsonb_build_object('entity_type', 'order', 'entity_id', p_order::text, 'action', p_action),
         CASE WHEN p_customer THEN '/orders/' || p_order::text || '/tracking' ELSE '/merchant-dashboard/orders' END,
         p_key, 'normal', true
   WHERE p_user IS NOT NULL
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
$function$;
REVOKE ALL ON FUNCTION public._order_payment_notify(uuid, text, text, uuid, text, text, boolean) FROM PUBLIC, anon, authenticated;

-- Merchant sets the deposit for an order, by amount or by percent of the total.
CREATE OR REPLACE FUNCTION public.merchant_set_order_deposit(
  p_order_id uuid, p_amount numeric DEFAULT NULL, p_percent numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%rowtype;
  v_amount numeric(12,2);
  v_prev_amount numeric;
  v_prev_at timestamptz;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF (p_amount IS NULL) = (p_percent IS NULL) THEN RAISE EXCEPTION 'AMOUNT_OR_PERCENT'; END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT public._is_merchant_owner_only(v_order.merchant_id) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF v_order.status IN ('cancelled','delivered') THEN RAISE EXCEPTION 'ORDER_CLOSED'; END IF;
  IF p_percent IS NOT NULL THEN
    IF p_percent < 0 OR p_percent > 100 THEN RAISE EXCEPTION 'BAD_PERCENT'; END IF;
    v_amount := round(v_order.total_amount * p_percent / 100, 2);
  ELSE
    v_amount := round(p_amount, 2);
  END IF;
  IF v_amount < 0 OR v_amount > v_order.total_amount THEN RAISE EXCEPTION 'BAD_AMOUNT'; END IF;
  SELECT amount, set_at INTO v_prev_amount, v_prev_at FROM public.order_deposit_terms WHERE order_id = p_order_id;
  INSERT INTO public.order_deposit_terms(order_id, amount, set_by, set_at)
  VALUES (p_order_id, v_amount, v_uid, now())
  ON CONFLICT (order_id) DO UPDATE SET amount = EXCLUDED.amount, set_by = EXCLUDED.set_by, set_at = now();
  -- Notify on the first request, or on a later change only if the last one is over an hour old (no push spam).
  IF v_amount > 0 AND (v_prev_at IS NULL OR (v_prev_amount IS DISTINCT FROM v_amount AND v_prev_at < now() - interval '1 hour')) THEN
    PERFORM public._order_payment_notify(v_order.user_id, 'المتجر طلب عربون 💳',
      'المتجر طلب عربون ' || v_amount::text || ' جنيه على طلبك. ادفعه من صفحة الطلب.',
      p_order_id, 'deposit_set', 'order-deposit-' || p_order_id::text || '-' || v_amount::text, true);
  END IF;
  RETURN jsonb_build_object('ok', true, 'order_id', p_order_id, 'deposit_amount', v_amount);
END;
$function$;

-- Customer reports a transfer (deposit or balance). Never moves money.
CREATE OR REPLACE FUNCTION public.customer_submit_order_payment(
  p_order_id uuid, p_kind text, p_amount numeric, p_method text,
  p_transfer_reference text DEFAULT NULL, p_proof_path text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL)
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
  INSERT INTO public.order_payments(order_id, kind, amount, method, transfer_reference, proof_path, created_by, idempotency_key)
  VALUES (p_order_id, p_kind, p_amount, p_method, nullif(btrim(p_transfer_reference), ''), nullif(p_proof_path, ''), v_uid, nullif(p_idempotency_key, ''))
  RETURNING id INTO v_id;
  PERFORM public._order_payment_notify((SELECT m.owner_user_id FROM public.merchants m WHERE m.id = v_order.merchant_id),
    'دفعة جديدة محتاجة تأكيد 💰',
    'العميل بلّغ عن تحويل ' || p_amount::text || ' جنيه. راجعه وأكد الاستلام.',
    p_order_id, 'payment_reported', 'order-pay-new-' || v_id::text, false);
  RETURN jsonb_build_object('ok', true, 'id', v_id, 'status', 'pending');
END;
$function$;

-- Merchant confirms or rejects a reported transfer.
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

-- Paid / outstanding figures for one order (customer, merchant owner or admin in scope).
CREATE OR REPLACE FUNCTION public.order_payment_summary(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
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
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'ORDER_NOT_FOUND'; END IF;
  IF NOT (v_order.user_id = v_uid
          OR public._is_merchant_owner_only(v_order.merchant_id)
          OR (public.admin_has_permission('ORDER_VIEW') AND public._admin_write_scope(public._merchant_region_id(v_order.merchant_id)))) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;
  SELECT amount INTO v_dep FROM public.order_deposit_terms WHERE order_id = p_order_id;
  SELECT coalesce(sum(amount) FILTER (WHERE status = 'confirmed'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'pending'), 0),
         coalesce(sum(amount) FILTER (WHERE status = 'confirmed' AND kind = 'deposit'), 0)
    INTO v_conf, v_pend, v_conf_dep
    FROM public.order_payments WHERE order_id = p_order_id;
  RETURN jsonb_build_object(
    'order_id', p_order_id,
    'total', v_order.total_amount,
    'deposit_required', v_dep,
    'deposit_paid', v_conf_dep,
    'paid', v_conf,
    'pending', v_pend,
    'outstanding', greatest(v_order.total_amount - v_conf, 0));
END;
$function$;

-- Merchant manages the accounts customers are told to pay into.
CREATE OR REPLACE FUNCTION public.merchant_upsert_payment_account(
  p_merchant_id uuid, p_method text, p_display_name text,
  p_account_name text DEFAULT NULL, p_account_number text DEFAULT NULL,
  p_instructions text DEFAULT NULL, p_is_active boolean DEFAULT true,
  p_id uuid DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'UNAUTHENTICATED' USING ERRCODE = '28000'; END IF;
  IF NOT public._is_merchant_owner_only(p_merchant_id) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_id IS NULL THEN
    IF (SELECT count(*) FROM public.merchant_payment_accounts WHERE merchant_id = p_merchant_id) >= 10 THEN
      RAISE EXCEPTION 'TOO_MANY_ACCOUNTS';
    END IF;
    INSERT INTO public.merchant_payment_accounts(merchant_id, method, display_name, account_name, account_number, instructions, is_active)
    VALUES (p_merchant_id, p_method, btrim(p_display_name), nullif(btrim(p_account_name), ''), nullif(btrim(p_account_number), ''), nullif(btrim(p_instructions), ''), coalesce(p_is_active, true))
    RETURNING id INTO v_id;
  ELSE
    UPDATE public.merchant_payment_accounts
       SET method = p_method, display_name = btrim(p_display_name),
           account_name = nullif(btrim(p_account_name), ''),
           account_number = nullif(btrim(p_account_number), ''),
           instructions = nullif(btrim(p_instructions), ''),
           is_active = coalesce(p_is_active, true), updated_at = now()
     WHERE id = p_id AND merchant_id = p_merchant_id
     RETURNING id INTO v_id;
    IF v_id IS NULL THEN RAISE EXCEPTION 'ACCOUNT_NOT_FOUND'; END IF;
  END IF;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.merchant_set_order_deposit(uuid, numeric, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_submit_order_payment(uuid, text, numeric, text, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_decide_order_payment(uuid, boolean, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.order_payment_summary(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merchant_upsert_payment_account(uuid, text, text, text, text, text, boolean, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merchant_set_order_deposit(uuid, numeric, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_submit_order_payment(uuid, text, numeric, text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_decide_order_payment(uuid, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.order_payment_summary(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merchant_upsert_payment_account(uuid, text, text, text, text, text, boolean, uuid) TO authenticated;
