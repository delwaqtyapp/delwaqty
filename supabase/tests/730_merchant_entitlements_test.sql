-- Run after 730. Synthetic fixtures, rolled back. DISPOSABLE-DATABASE-ONLY.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid(); -- direct-model merchant owner
  u2 uuid := gen_random_uuid(); -- customer
  u3 uuid := gen_random_uuid(); -- driver user
  u4 uuid := gen_random_uuid(); -- platform-model merchant owner
  u5 uuid := gen_random_uuid(); -- stranger (non-owner)
  m1 uuid; m2 uuid; o1 uuid; o2 uuid; d1 uuid;
  res jsonb;
BEGIN
  INSERT INTO auth.users(id, email) VALUES
    (u1, 'z730.m1@example.invalid'),
    (u2, 'z730.c@example.invalid'),
    (u3, 'z730.d@example.invalid'),
    (u4, 'z730.m2@example.invalid'),
    (u5, 'z730.s@example.invalid');
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u1;
  UPDATE public.users SET role = 'merchant', user_type = 'merchant', verification_status = 'approved' WHERE id = u4;
  UPDATE public.users SET role = 'driver', user_type = 'driver', verification_status = 'approved' WHERE id = u3;

  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open, settlement_model, delivery_fee, min_order, delivery_time_min)
    VALUES (u1, 'z730 direct shop', 'z730.m1@example.invalid', 'restaurant', 'active', true, 'direct', 15, 0, 30) RETURNING id INTO m1;
  INSERT INTO public.merchants(owner_user_id, name, email, type, status, is_open, settlement_model, delivery_fee, min_order, delivery_time_min)
    VALUES (u4, 'z730 platform shop', 'z730.m2@example.invalid', 'restaurant', 'active', true, 'platform', 15, 0, 30) RETURNING id INTO m2;
  INSERT INTO public.drivers(user_id, full_name) VALUES (u3, 'z730 driver') RETURNING id INTO d1;

  -- R4-M02 shape: delivered cash order, 50 goods + 15 delivery = 65, commission
  -- recorded (3% = 1.50, net 48.50), driver owes the merchant the goods money.
  INSERT INTO public.orders(user_id, merchant_id, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (u2, m1, d1, 'delivered', 'paid', 'cash', 50, 15, 65) RETURNING id INTO o1;
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status)
    VALUES (u1, 'order', o1, 50, 3, 1.50, 48.50, 'EGP', 'computed');
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, currency, owed_to, status, due_at)
    VALUES (d1, o1, m1, 'goods', 50, 'EGP', 'merchant', 'open', now() + interval '1 day');

  -- Platform-model order, already credited to the platform ledger.
  INSERT INTO public.orders(user_id, merchant_id, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (u2, m2, d1, 'delivered', 'paid', 'cash', 50, 15, 65) RETURNING id INTO o2;
  INSERT INTO public.platform_commissions(member_id, reference_type, reference_id, gross_amount, commission_rate, commission_amount, net_amount, currency, status)
    VALUES (u4, 'order', o2, 50, 3, 1.50, 48.50, 'EGP', 'computed');
  INSERT INTO public.merchant_ledger(merchant_id, order_id, entry_type, amount, currency, description)
    VALUES (m2, o2, 'credit', 48.50, 'EGP', 'z730 platform credit');

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role', 'authenticated', true);
  ASSERT NOT public.is_admin(), '730 fixture: merchant must not be admin';

  -- Direct model, obligation open: the 48.50 net is due from the driver.
  res := public.my_merchant_entitlements(p_merchant_id := m1);
  ASSERT (res->>'ok')::boolean, '730 a: direct merchant read must succeed';
  ASSERT (res->>'settlement_model') = 'direct', '730 a: model must be direct';
  ASSERT (res->'totals'->>'net_due')::numeric = 48.50, '730 a: net due must be 48.50';
  ASSERT (res->'totals'->>'due_drivers')::numeric = 48.50, '730 a: due from drivers must be 48.50';
  ASSERT (res->'totals'->>'due_platform')::numeric = 0, '730 a: due from platform must be 0';
  ASSERT (res->'totals'->>'credited')::numeric = 0, '730 a: credited must be 0';
  ASSERT (res->'totals'->>'commission_total')::numeric = 1.50, '730 a: commission must be 1.50';
  ASSERT (res->'orders'->0->>'due_bucket') = 'drivers', '730 a: order bucket must be drivers';
  ASSERT (res->'orders'->0->>'obligation_status') = 'open', '730 a: obligation must be open';
  ASSERT (res->'prepaid'->>'balance')::numeric = 0, '730 a: prepaid balance must be 0 (cash order posts nothing there)';
  ASSERT (res->'platform_ledger'->>'balance')::numeric = 0, '730 a: platform ledger must be 0 for a direct merchant';

  -- Settling the obligation moves the net from due to credited.
  -- 730: the UPDATE is fixture setup, not an API call — role authenticated
  -- has no UPDATE grant on driver_obligations by design, so it runs as
  -- postgres; the RPC call below runs as the merchant again.
  PERFORM set_config('role', 'postgres', true);
  UPDATE public.driver_obligations SET status = 'settled', settled_at = now() WHERE order_id = o1;
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  res := public.my_merchant_entitlements(p_merchant_id := m1);
  ASSERT (res->'totals'->>'net_due')::numeric = 0, '730 b: net due must be 0 after settlement';
  ASSERT (res->'totals'->>'credited')::numeric = 48.50, '730 b: credited must be 48.50 after settlement';
  ASSERT (res->'orders'->0->>'due_bucket') = 'credited', '730 b: order bucket must be credited';

  -- Platform model, ledger credited: the net sits in the platform balance.
  PERFORM set_config('request.jwt.claim.sub', u4::text, true);
  res := public.my_merchant_entitlements(p_merchant_id := m2);
  ASSERT (res->>'ok')::boolean, '730 c: platform merchant read must succeed';
  ASSERT (res->'totals'->>'net_due')::numeric = 0, '730 c: net due must be 0 when credited';
  ASSERT (res->'totals'->>'credited')::numeric = 48.50, '730 c: credited must be 48.50';
  ASSERT (res->'platform_ledger'->>'balance')::numeric = 48.50, '730 c: platform ledger balance must be 48.50';
  ASSERT (res->'orders'->0->>'due_bucket') = 'credited', '730 c: order bucket must be credited';

  -- Ownership: a stranger naming the merchant gets NO_MERCHANT, not the data.
  PERFORM set_config('request.jwt.claim.sub', u5::text, true);
  res := public.my_merchant_entitlements(p_merchant_id := m1);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'NO_MERCHANT', '730 d: stranger must get NO_MERCHANT';

  -- Unauthenticated: no identity, no data.
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role', 'postgres', true);
  res := public.my_merchant_entitlements(p_merchant_id := m1);
  ASSERT (res->>'ok')::boolean = false AND (res->>'code') = 'UNAUTHENTICATED', '730 e: unauthenticated must get UNAUTHENTICATED';

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;
ROLLBACK;
