import re

# ---------------------------------------------------------------- 595
p = 'supabase/tests/595_settlement_fail_loud_test.sql'
s = open(p).read()

old = """  o2 uuid := gen_random_uuid();"""
new = """  o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();"""
assert s.count(old) == 1, '595 declare'
s = s.replace(old, new)

start = s.index("  -- no driver rate: delivery is refused with a clear error and the order stays open")
end = s.index("  -- an explicit 0% rule is a rate, not a missing one: delivery works and records 0")
new_body = """  -- 888: the compiled default is reachable only when neither table carries a
  -- row, so clear the seeded platform values for these two account types.
  DELETE FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type IN ('merchant','driver');

  -- no driver rule: the owner's stated 7% answers, at the default level. The
  -- money is never null and never 0 here, and the level says the rate was not
  -- configured - that is what keeps a vanished row visible.
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;
  SELECT status INTO st FROM public.orders WHERE id = o1;
  ASSERT st = 'delivered', '595: delivery failed without a configured driver rule: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order_driver';
  ASSERT rr = 7, '595: a missing driver rule must record the stated 7%, got '||coalesce(rr::text,'null');
  ASSERT public._commission_rate_resolution('driver', NULL, NULL, du, NULL)->>'level' = 'default',
    '595: the driver rate must be reported at the default level, got '||coalesce(public._commission_rate_resolution('driver', NULL, NULL, du, NULL)->>'level','null');

  -- driver rule back, merchant rule missing: the merchant's stated 3% answers.
  -- A fresh order, because o1 is settled.
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='driver' AND effective_from = CURRENT_DATE - 30;
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o3, c, m1, 'Fail Loud Fixture', dr, 'delivering', 'pending', 'card', 100, 20, 120);
  UPDATE public.orders SET status = 'delivered' WHERE id = o3;
  SELECT status INTO st FROM public.orders WHERE id = o3;
  ASSERT st = 'delivered', '595: delivery failed without a configured merchant rule: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT rr = 3, '595: a missing merchant rule must record the stated 3%, got '||coalesce(rr::text,'null');
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level' = 'default',
    '595: the merchant rate must be reported at the default level, got '||coalesce(public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level','null');

  -- both rules present: delivery works, the rows carry the configured rates and
  -- the level says they were configured rather than defaulted
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o4, c, m1, 'Fail Loud Fixture', dr, 'delivering', 'pending', 'card', 100, 20, 120);
  UPDATE public.orders SET status = 'delivered' WHERE id = o4;
  SELECT status INTO st FROM public.orders WHERE id = o4;
  ASSERT st = 'delivered', '595: delivery failed with both rates present: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o4 AND reference_type = 'order_driver';
  ASSERT rr = 7, '595: driver commission rate not recorded: '||coalesce(rr::text,'null');
  ASSERT public._commission_rate_resolution('driver', NULL, NULL, du, NULL)->>'level' = 'platform_rule',
    '595: a configured driver rule must report the platform_rule level, got '||coalesce(public._commission_rate_resolution('driver', NULL, NULL, du, NULL)->>'level','null');
  SELECT count(*) INTO n FROM public.driver_earnings WHERE order_id = o4;
  ASSERT n = 1, '595: expected one earnings row, got '||n;

"""
s = s[:start] + new_body + s[end:]
open(p, 'w').write(s)
print('595 done')

# ---------------------------------------------------------------- 596
p = 'supabase/tests/596_settlement_fail_loud_rest_test.sql'
s = open(p).read()
start = s.index("  -- \u2500\u2500 C: pos_create_sale with NO merchant rule raises, no sale row \u2500\u2500")
end = s.index("  -- \u2500\u2500 D: pos_create_sale with an explicit 0% rule succeeds")
new_c = """  -- \u2500\u2500 C: pos_create_sale with NO merchant rule charges the stated 3% \u2500\u2500
  -- 888: a merchant with no configured rule falls back to the owner's stated
  -- 3% at the default level. It is never 0 and never null, and the sale is not
  -- refused; the level is what says the rate was not configured.
  INSERT INTO auth.users(id,email) VALUES (u1,u1::text||'@x.i');
  INSERT INTO public.users(id,email,role) VALUES (u1,u1::text||'@x.i','merchant') ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES (m1,u1,'596-C','grocery');
  INSERT INTO public.products(id,name,price,merchant_id,stock_quantity) VALUES (pr1,'596 item',5,m1,10);
  INSERT INTO public.cashier_licenses(merchant_id,license_key,plan,status,grace_days)
    VALUES (m1,'596-K1','trial','active',7);
  DELETE FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant';
  UPDATE public.commission_rules SET is_active = false WHERE entity_type = 'account_type' AND entity_key = 'merchant';

  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  PERFORM set_config('role','authenticated',true);
  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1,
      jsonb_build_array(jsonb_build_object('product_id', pr1, 'qty', 2)),
      0, 'cash', NULL, NULL, '596-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NULL,
    '596C: a sale without a configured rule must not fail: ' || COALESCE(v_err,'<no error>') || ' ' || COALESCE(v_state,'');
  ASSERT EXISTS (SELECT 1 FROM public.pos_sales WHERE merchant_id=m1 AND idempotency_key='596-C'),
    '596C: the sale row is missing';
  SELECT commission_rate INTO v_rate FROM public.platform_commissions c
   WHERE c.member_id = u1 AND c.reference_type = 'pos_sale'
   ORDER BY c.created_at DESC LIMIT 1;
  ASSERT v_rate = 3, '596C: a missing merchant rule must record the stated 3%, got ' || COALESCE(v_rate::text,'null');
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, u1, NULL)->>'level' = 'default',
    '596C: the merchant rate must be reported at the default level, got '
      || COALESCE(public._commission_rate_resolution('merchant', NULL, NULL, u1, NULL)->>'level','null');

"""
s = s[:start] + new_c + s[end:]
open(p, 'w').write(s)
print('596 done')

# ---------------------------------------------------------------- 607
p = 'supabase/tests/607_commission_residuals_test.sql'
s = open(p).read()
start = s.index("  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_complete_order(uuid)'::regprocedure;")
end = s.index("  END IF;", s.index("'607: baseline body money row wrong: '")) + len("  END IF;")
new_607 = """  -- 888: the merchant fallback is the owner's stated 3% at the default level,
  -- so a missing rule no longer raises here. The money guarantee is that the
  -- rate is never null and never 0 unless an explicit 0% rule says so, and the
  -- level says the rate was defaulted rather than configured.
  ASSERT v_err IS NULL AND (v_r->>'ok')::boolean IS TRUE,
    '607: owner completion failed without a merchant rule: ' || COALESCE(v_err, v_r::text);
  SELECT status INTO v_src FROM public.orders WHERE id = o2;
  ASSERT v_src = 'delivered', '607: order not delivered without a merchant rule: ' || COALESCE(v_src, '<null>');
  SELECT * INTO v_row FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order';
  ASSERT FOUND, '607: no platform row without a merchant rule';
  ASSERT v_row.gross_amount = 100 AND v_row.commission_rate = 3 AND v_row.commission_amount = 3.00 AND v_row.net_amount = 97.00 AND v_row.currency = 'EGP' AND v_row.status = 'computed',
    '607: money row wrong without a merchant rule: ' || v_row::text;
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level' IN ('default','platform_rule','platform_rate'),
    '607: the merchant rate must name the scope that answered, got '
      || COALESCE(public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level','null');"""
s = s[:start] + new_607 + s[end:]
open(p, 'w').write(s)
print('607 done')

# ---------------------------------------------------------------- 616
p = 'supabase/tests/616_commission_silent_rates_test.sql'
s = open(p).read()
old = """  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();"""
new = """  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();"""
assert s.count(old) == 1, '616 declare'
s = s.replace(old, new)

start = s.index("  -- \u2500\u2500 N1a: no merchant rate \u2192 completion raises and the order stays open \u2500\u2500")
end = s.index("  -- \u2500\u2500 N1c: an explicit 0% rule is a rate, not a missing one \u2500\u2500")
new_616 = """  -- \u2500\u2500 N1a: no merchant rate \u2192 completion records the stated 3%, level default \u2500\u2500
  -- 888: a merchant with no configured rule falls back to the owner's stated
  -- 3%. Never null, never 0, and the level says it was defaulted.
  DELETE FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant';
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, 'Silent Rates Fixture', 'ready', 'pending', 'card', 100, 20, 120);
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  SELECT public.merchant_complete_order(o1) INTO v_res;
  ASSERT (v_res->>'ok')::boolean, '616 N1a: completion failed without a merchant rule: '||v_res::text;
  SELECT status INTO st FROM public.orders WHERE id = o1;
  ASSERT st = 'delivered', '616 N1a: order not delivered without a merchant rule: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o1 AND reference_type = 'order';
  ASSERT rr = 3, '616 N1a: a missing merchant rule must record the stated 3%, got '||coalesce(rr::text,'null');
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level' = 'default',
    '616 N1a: the merchant rate must be reported at the default level, got '
      || coalesce(public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level','null');

  -- \u2500\u2500 N1b: rate present \u2192 completion records the configured rate \u2500\u2500
  UPDATE public.commission_rules SET is_active = true WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o4, c, m1, 'Silent Rates Fixture', 'ready', 'pending', 'card', 100, 20, 120);
  SELECT public.merchant_complete_order(o4) INTO v_res;
  ASSERT (v_res->>'ok')::boolean, '616 N1: completion refused with a rate present: '||v_res::text;
  SELECT status INTO st FROM public.orders WHERE id = o4;
  ASSERT st = 'delivered', '616 N1: order not delivered with a rate present: '||st;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o4 AND reference_type = 'order';
  ASSERT rr = 3, '616 N1: expected rate 3, got '||coalesce(rr::text,'null');
  SELECT commission_amount INTO rr FROM public.platform_commissions WHERE reference_id = o4 AND reference_type = 'order';
  ASSERT rr = 3.00, '616 N1: expected commission 3.00, got '||coalesce(rr::text,'null');
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level' = 'platform_rule',
    '616 N1b: a configured merchant rule must report the platform_rule level, got '
      || coalesce(public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level','null');

"""
s = s[:start] + new_616 + s[end:]
open(p, 'w').write(s)
print('616 done')
