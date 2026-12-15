-- 1399: the customer pays his own delivery-fee debt from his wallet.
--
-- NUMBER AND PROVENANCE
--   1399 was issued by the acting DB keeper on 2026-12-15 (#1933 comment
--   7735870210) for the re-cut of PR #1814's surviving delta; this file is
--   its 1345 (itself the re-cut of 1162 from closed PR #828) re-derived on
--   today's ground. It carries no decision of its own: the authority is the
--   owner's 2026-12-06 07:19 acceptance of the wallet guarantee, quoted in
--   1398's header, and this file is only the way a customer clears the debt
--   that decision creates. The label the captain sees is «ضمان حق التوصيل».
--   A second SQL include accepts the exact installed function and rewrites it
--   unchanged. A different body or definition at that identity aborts.
--
-- WHY
--   1398 made a refused delivery a debt that blocks the next order. The only way
--   to clear one was an admin writing "settled" against a transfer or an approved
--   top-up request, and neither moved any money out of the wallet: a top-up has
--   already CREDITED the wallet, so marking the debt settled by it left the whole
--   credit with the customer. 1398 now refuses the top-up id on that admin path.
--   This is the path for money the wallet holds.
--
-- WHAT
--   pay_my_delivery_debt(p_debt_id) runs as the customer. It locks his open debt,
--   debits his wallet through wallet_pay (the one writer of wallet balance, which
--   takes the wallet row lock and refuses an overdraw) with the debt id as the
--   reference, and marks the debt settled in the same transaction. The reference
--   makes a retry or a double tap a duplicate of the first debit, never a second
--   one; a different amount under the same reference is refused by wallet_pay.
--   Insufficient balance changes nothing and returns INSUFFICIENT_BALANCE with the
--   figures, so the app can send him to the top-up screen. Nothing is debited
--   without his own call: an open debt is never cleared because a balance happens
--   to cover it.
--
-- Stacks on 1398 (customer_delivery_debts) and on 601/559 (wallet_pay).
-- ROLLBACK: supabase/rollback/1399_pay_my_delivery_debt_rollback.sql. No BEGIN/COMMIT.

DO $a0_1399$
BEGIN
  IF to_regclass('public.customer_delivery_debts') IS NULL THEN
    RAISE EXCEPTION '1399 A0: customer_delivery_debts is missing (1398 not applied)';
  END IF;
  IF to_regprocedure('public.wallet_pay(uuid,numeric,text,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '1399 A0: wallet_pay(uuid,numeric,text,text,uuid) is missing';
  END IF;
  IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NOT NULL THEN
    IF (SELECT md5(prosrc) IS DISTINCT FROM '22119c12bc1d954cd51d2428bf94f4ad'
                  OR NOT prosecdef OR provolatile <> 'v' OR pronargdefaults <> 0
                  OR proconfig IS DISTINCT FROM ARRAY['search_path=public, pg_temp']::text[]
                  OR proargnames IS DISTINCT FROM ARRAY['p_debt_id']::text[]
                  OR prorettype <> 'jsonb'::regtype OR proretset
                  OR prolang <> (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
             FROM pg_proc WHERE oid = 'public.pay_my_delivery_debt(uuid)'::regprocedure) THEN
      RAISE EXCEPTION '1399 A0: pay_my_delivery_debt exists with a different definition';
    END IF;
  END IF;
  -- wallet_pay must still be self-only and idempotent on its reference: both are
  -- what this function relies on, and a later body that drops either would turn
  -- a retry into a second debit or let one customer's call debit another.
  IF position('p_user_id IS DISTINCT FROM auth.uid()' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.wallet_pay(uuid,numeric,text,text,uuid)'::regprocedure)) = 0
     OR position('IDEMPOTENCY_CONFLICT' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.wallet_pay(uuid,numeric,text,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1399 A0: wallet_pay is no longer self-only and idempotent on its reference';
  END IF;
END
$a0_1399$;

CREATE OR REPLACE FUNCTION public.pay_my_delivery_debt(p_debt_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_debt public.customer_delivery_debts%rowtype;
  v_pay jsonb;
  v_remaining integer := 0;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_debt_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_REQUEST');
  END IF;
  -- His own debt only. Another customer's id looks the same as a missing one.
  SELECT * INTO v_debt FROM public.customer_delivery_debts
   WHERE id = p_debt_id AND user_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF v_debt.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATUS', 'status', v_debt.status);
  END IF;

  -- One event, one collection. If a direct transfer for this order is recorded
  -- and not yet resolved, the fee may already be on its way; debiting the wallet
  -- as well is exactly the double charge this flow exists to prevent. Nothing is
  -- debited and the debt stays open until that transfer resolves.
  --
  -- A transfer cancelled out of paid_marked/disputed is unresolved in the same
  -- way: 528's cancel trigger moves the row to 'cancelled' on the order
  -- cancellation that created this debt and keeps the previous state only in
  -- direct_payment_events, after which the shop can no longer confirm. The
  -- merchant may still hold the customer's transfer, and the confirmation
  -- that would void this debt can never arrive - so the cancelled row whose
  -- recorded previous state was a claim counts as pending here, and
  -- get_my_order_block says the same.
  IF EXISTS (SELECT 1 FROM public.order_direct_payments d
              WHERE d.order_id = v_debt.order_id
                AND (d.state IN ('paid_marked', 'disputed')
                     OR (d.state = 'cancelled' AND EXISTS (
                           SELECT 1 FROM public.direct_payment_events e
                            WHERE e.order_id = d.order_id
                              AND e.action = 'order_cancelled'
                              AND e.meta ->> 'previous_state' IN ('paid_marked', 'disputed'))))) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TRANSFER_PENDING',
                              'required', v_debt.amount,
                              'message_ar', 'فيه تحويل مسجل على الطلب ده ولسه بيتأكد. استنى لحد ما يتحسم، وبعدها لو الرسوم لسه مطلوبة ادفعها من المحفظة.');
  END IF;

  v_pay := public.wallet_pay(v_uid, v_debt.amount,
             'رسوم توصيل مستحقة على الطلب ' || left(v_debt.order_id::text, 8),
             'customer_delivery_debt', v_debt.id);
  IF coalesce(v_pay ->> 'ok', 'false') <> 'true' THEN
    -- INSUFFICIENT_BALANCE, IDEMPOTENCY_CONFLICT or anything else wallet_pay
    -- refuses: nothing was debited and the debt stays open.
    RETURN jsonb_build_object('ok', false, 'code', coalesce(v_pay ->> 'code', 'WALLET_REFUSED'),
                              'required', v_debt.amount,
                              'current_balance', v_pay -> 'current_balance');
  END IF;

  UPDATE public.customer_delivery_debts
     SET status = 'settled',
         settled_at = now(),
         settled_by = v_uid,
         settle_reference = 'wallet debit ' || coalesce(v_pay ->> 'transaction_id', v_debt.id::text),
         settle_note = 'paid by the customer from his wallet'
   WHERE id = v_debt.id;

  PERFORM public.write_audit('CUSTOMER_DEBT_PAID_FROM_WALLET', 'customer_delivery_debts', v_debt.id::text,
    jsonb_build_object('order_id', v_debt.order_id, 'amount', v_debt.amount,
                       'transaction_id', v_pay ->> 'transaction_id',
                       'duplicate', coalesce(v_pay ->> 'duplicate', 'false')));

  -- Paying one debt does not open the app when another is still open: say what
  -- is true now, not a reward.
  SELECT count(*) INTO v_remaining
    FROM public.customer_delivery_debts d
   WHERE d.user_id = v_uid AND d.status = 'open';

  INSERT INTO public.notifications (user_id, title, body, type, data, send_push)
  VALUES (v_uid, 'تم سداد رسوم التوصيل',
          format('اتسددت رسوم التوصيل بقيمة %s جنيه على الطلب رقم %s من محفظتك.',
                 v_debt.amount, left(v_debt.order_id::text, 8))
          || CASE WHEN v_remaining = 0
                  THEN ' تقدر تعمل طلب جديد.'
                  ELSE format(' لسه عليك رسوم على %s طلب تاني.', v_remaining) END,
          'account',
          jsonb_build_object('event', 'delivery_debt_paid', 'order_id', v_debt.order_id,
                             'debt_id', v_debt.id, 'amount', v_debt.amount),
          true);

  RETURN jsonb_build_object('ok', true, 'code', 'OK', 'status', 'settled',
                            'amount', v_debt.amount, 'new_balance', v_pay -> 'new_balance');
END;
$function$;

REVOKE ALL ON FUNCTION public.pay_my_delivery_debt(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pay_my_delivery_debt(uuid) TO authenticated;

DO $post_1399$
BEGIN
  IF to_regprocedure('public.pay_my_delivery_debt(uuid)') IS NULL THEN
    RAISE EXCEPTION '1399 postcheck: pay_my_delivery_debt was not created';
  END IF;
  IF has_function_privilege('anon', 'public.pay_my_delivery_debt(uuid)', 'EXECUTE')
     OR has_function_privilege('public', 'public.pay_my_delivery_debt(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1399 postcheck: anon or PUBLIC can execute pay_my_delivery_debt';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.pay_my_delivery_debt(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1399 postcheck: a customer cannot execute pay_my_delivery_debt';
  END IF;
  IF position('wallet_pay' in (SELECT prosrc FROM pg_proc
                                WHERE oid = 'public.pay_my_delivery_debt(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1399 postcheck: the debit does not go through wallet_pay';
  END IF;
  IF position('direct_payment_events' in (SELECT prosrc FROM pg_proc
                                WHERE oid = 'public.pay_my_delivery_debt(uuid)'::regprocedure)) = 0
     OR position('TRANSFER_PENDING' in (SELECT prosrc FROM pg_proc
                                WHERE oid = 'public.pay_my_delivery_debt(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1399 postcheck: the debit no longer waits on an unresolved direct transfer, cancelled claims included';
  END IF;
  RAISE NOTICE '1399 postcheck: the customer pays his own debt through wallet_pay, nobody else can';
END $post_1399$;
