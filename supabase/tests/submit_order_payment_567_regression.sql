-- Run after 567. Fixtures rolled back.
-- A retry with the same key replays ALREADY_EXISTS (existing lookup path), the
-- function carries the duplicate-key handler, and a different key still
-- records a second payment.
BEGIN;
DO $$
DECLARE
  o uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  m uuid := gen_random_uuid(); ord uuid := gen_random_uuid();
  r1 jsonb; r2 jsonb; r3 jsonb; n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (o,o::text||'@example.invalid'),(c,c::text||'@example.invalid');
  INSERT INTO public.merchants(id, owner_user_id, name, status,latitude,longitude) VALUES (m, o, 'zz567', 'active',30.0444,31.2357);
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status,
      payment_method, subtotal, total_amount)
    VALUES (ord, c, m, 'pending', 'pending', 'cash', 100, 120);

  ASSERT position('567: duplicate-key replay' in pg_get_functiondef(
    'public.customer_submit_order_payment(uuid,text,numeric,text,text,text,text,uuid)'::regprocedure)) > 0,
    '567: duplicate-key handler missing';

  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',c,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  r1 := public.customer_submit_order_payment(ord, 'balance', 10, 'instapay', 'ref-1', NULL, 'zz567-k1', NULL);
  ASSERT (r1->>'ok')::boolean AND r1->>'status' = 'pending', format('567: first submit failed %s', r1);
  r2 := public.customer_submit_order_payment(ord, 'balance', 10, 'instapay', 'ref-1', NULL, 'zz567-k1', NULL);
  ASSERT r2->>'code' = 'ALREADY_EXISTS' AND r2->>'id' = r1->>'id', format('567: replay failed %s', r2);
  r3 := public.customer_submit_order_payment(ord, 'balance', 10, 'instapay', 'ref-2', NULL, 'zz567-k2', NULL);
  ASSERT (r3->>'ok')::boolean AND r3->>'id' <> r1->>'id', '567: second key did not record';
  RESET ROLE;
  SELECT count(*) INTO n FROM public.order_payments WHERE order_id = ord;
  ASSERT n = 2, format('567: expected 2 payment rows, got %s', n);
END $$;
ROLLBACK;
