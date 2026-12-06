-- Run after 569. Fixtures rolled back.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); ot uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid(); m3 uuid := gen_random_uuid();
  r jsonb;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (ow,ow::text||'@example.invalid'),(ot,ot::text||'@example.invalid');
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open, settlement_model,latitude,longitude) VALUES
    (m1, ow, 'f569 one', 15, 20, 'active', true, 'platform',30.0444,31.2357),
    (m2, ow, 'f569 two', 15, 20, 'active', true, 'platform',30.0444,31.2357),
    (m3, ot, 'f569 other', 15, 20, 'active', true, 'platform',30.0444,31.2357);
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount) VALUES (m2, 'credit', 40);

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',ow,'role','authenticated')::text, true);
  SET LOCAL ROLE authenticated;

  -- 1-arg: m2 has an unpaid balance, so NOTHING switches (m1 too)
  r := public.merchant_set_settlement_model('direct');
  ASSERT r->>'code' = 'UNPAID_BALANCE' AND (r->>'merchant_id')::uuid = m2, format('569: got %s', r);
  RESET ROLE;
  ASSERT (SELECT count(*) FROM public.merchants WHERE id IN (m1,m2) AND settlement_model='direct') = 0, '569: partial switch';
  SET LOCAL ROLE authenticated;

  -- 2-arg: m1 alone switches
  r := public.merchant_set_settlement_model('direct', m1);
  ASSERT (r->>'ok')::boolean AND (r->>'merchants')::int = 1, format('569: m1 %s', r);
  -- m2 still blocked
  r := public.merchant_set_settlement_model('direct', m2);
  ASSERT r->>'code' = 'UNPAID_BALANCE', format('569: m2 %s', r);
  -- someone else's merchant
  r := public.merchant_set_settlement_model('direct', m3);
  ASSERT r->>'code' = 'NO_MERCHANT', format('569: m3 %s', r);
  r := public.merchant_set_settlement_model('bogus', m1);
  ASSERT r->>'code' = 'INVALID_MODEL', '569: bad model';
  -- back to platform for all owned merchants
  r := public.merchant_set_settlement_model('platform');
  ASSERT (r->>'ok')::boolean AND (r->>'merchants')::int = 2, format('569: all %s', r);
  RESET ROLE;
  ASSERT (SELECT settlement_model FROM public.merchants WHERE id = m3) = 'platform', '569: other merchant touched';
  ASSERT NOT has_function_privilege('anon','public.merchant_set_settlement_model(text,uuid)','EXECUTE'), '569: anon exec';
END $$;
ROLLBACK;
