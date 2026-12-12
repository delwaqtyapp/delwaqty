-- 1347: catalog assertions for the installed lock order. These are not a
-- concurrent test; the scratch database session checks exercise the wait order.
-- Run with ON_ERROR_STOP. The first failing assertion ends the file.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
DO $test$
DECLARE
  q text := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  h text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  m text := pg_get_functiondef('public.merchant_stop_remittance(uuid,numeric,text,text,uuid)'::regprocedure);
  a text := pg_get_functiondef('public.admin_settle_from_insurance(uuid,text)'::regprocedure);
  p0 int; p1 int; p2 int; p3 int;
BEGIN
  p0 := strpos(q, 'ORDER BY o.id FOR UPDATE');
  p1 := strpos(q, 'ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE');
  p2 := strpos(q, 'IF tok.amount > v_total');
  p3 := strpos(q, 'UPDATE public.merchant_remittance_tokens SET used_at');
  ASSERT strpos(q, 'lock the obligation set BEFORE reading the total') = 0
    AND 0 < p0 AND p0 < p1 AND p1 < p2 AND p2 < p3,
    '1347 QR: orders must precede the only open-set lock, before token validation and use';

  p0 := strpos(q, 'array_agg(q.id ORDER BY q.id) INTO v_account_ids');
  p1 := strpos(q, 'SELECT r.driver_id FROM public.driver_insurance_reservations r');
  p2 := strpos(q, 'a.driver_id = v_account_id FOR UPDATE');
  p3 := strpos(q, 'PERFORM public._749_settle_obligation');
  ASSERT 0 < p0 AND p0 < p1 AND p1 < p2 AND p2 < p3
    AND strpos(substr(q,p1,p2-p1), 'r.status') = 0,
    '1347 QR: sorted account set must include released reservation holders before settlement';

  p0 := strpos(h, 'PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE');
  p1 := strpos(h, 'v_may_settle := v_settles');
  p2 := strpos(h, 'WHERE a.driver_id = v_account_id FOR UPDATE');
  p3 := strpos(h, 'SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE');
  ASSERT 0 < p0 AND p0 < p1 AND p1 < p2 AND p2 < p3
    AND strpos(substr(h,p0,p1-p0), 'v_settles :=') > 0
    AND strpos(substr(h,p3), 'FOR UPDATE') > 0
    AND strpos(substr(h,p3), 'driver_insurance_accounts') = 0,
    '1347 handoff: refresh after the order lock and never take an account after the handoff';

  ASSERT strpos(m, 'ob2.id = p_obligation_id AND ob2.merchant_id = v_m') > 0
    AND strpos(m, 'id = p_obligation_id AND merchant_id = v_m FOR UPDATE') > 0
    AND strpos(m, 'PERFORM 1 FROM public.orders o')
        < strpos(m, 'SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id')
    AND strpos(a, 'PERFORM 1 FROM public.orders o') > 0
    AND strpos(a, 'PERFORM 1 FROM public.orders o')
        < strpos(a, 'SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id'),
    '1347 settle: merchant locks must be owner-scoped and both paths must lock orders first';
END
$test$;
ROLLBACK;
