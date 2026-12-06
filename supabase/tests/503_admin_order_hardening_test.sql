-- 503 pgTAP: admin order hardening — permission gates + sensitive guard.
-- Written as a STAGING ONLY file, run by hand against a staging database. It now
-- runs in CI against a database built by the migration chain, so the names it
-- asserts have to be the names the chain creates. Rolls everything back.
BEGIN;
CREATE TEMP TABLE t503 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS customer_id, gen_random_uuid() AS merchant_id,
  gen_random_uuid() AS order_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT owner_id, 'zz503-owner@example.invalid', '{"user_type":"merchant"}'::jsonb FROM t503
  UNION ALL SELECT customer_id, 'zz503-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t503;
UPDATE public.users u SET role = a.raw_user_meta_data->>'user_type',
  user_type = a.raw_user_meta_data->>'user_type', verification_status = 'approved'
  FROM auth.users a WHERE a.id = u.id AND a.email LIKE 'zz503-%@example.invalid';
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating)
  SELECT merchant_id, owner_id, 'zz503 store', 'zz503-owner@example.invalid',
    'restaurant', 'active', true, 15, 0, 30, 5.0 FROM t503;
INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
  subtotal, total_amount)
  SELECT order_id, customer_id, merchant_id, 'pending', 'pending', 100, 100 FROM t503;
GRANT SELECT ON t503 TO authenticated;
DO $$ BEGIN
  ASSERT position('ORDER_MANAGE' in
    (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) > 0,
    '503: forward steps must require ORDER_MANAGE';
  ASSERT position('ORDER_CANCEL' in
    (SELECT prosrc FROM pg_proc WHERE oid = 'public.update_order_status(uuid,text)'::regprocedure)) > 0,
    '503: cancelling must require ORDER_CANCEL';
  -- The trigger is trg_orders_guard_sensitive: created at 000_baseline.sql:19480 and
  -- never renamed. 556 re-created the function it calls, not the trigger. An
  -- unprefixed orders_guard_sensitive trigger never existed on this chain.
  ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'trg_orders_guard_sensitive'),
    '503: trg_orders_guard_sensitive trigger must exist';
END $$;
-- A plain customer (not owner, not admin) cannot move someone else's order.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v_ok boolean := false; BEGIN
  SELECT * INTO t FROM t503;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  BEGIN
    PERFORM public.update_order_status(t.order_id, 'confirmed');
  EXCEPTION WHEN OTHERS THEN
    v_ok := true;
  END;
  ASSERT v_ok, '503: non-admin customer must not advance an order';
END $$;
RESET ROLE;
SELECT 'PASS503: admin order hardening gates hold' result;
ROLLBACK;
