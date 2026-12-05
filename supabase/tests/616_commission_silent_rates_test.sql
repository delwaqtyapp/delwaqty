-- 616: no silent commission rates remain. N1 merchant_complete_order fails
-- loud without a rate; N2 legacy complete_delivery(uuid) is gone; N3 the
-- writer-disguised-as-reader platform_commission_for_reference is gone;
-- N4 direct orders now post platform_commissions rows. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  o4 uuid := gen_random_uuid();
  msg text; st text; rr numeric; n integer; v_res jsonb;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open)
    VALUES (m1, mo, 'Silent Rates Fixture', 'restaurant', 15, 20, 'active', true);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Silent Rates Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  -- own rules, whatever the database already holds (rolled back with the rest)
  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active)
    VALUES ('account_type','merchant',3,'EGP',CURRENT_DATE - 30,true), ('account_type','driver',7,'EGP',CURRENT_DATE - 30,true);

  -- Fixture DML runs as postgres: there is no INSERT policy on orders, so
  -- an authenticated insert fails RLS ("new row violates row-level security
  -- policy"). Same pattern as the 533 test, which inserts its orders before
  -- any role switch. The RPCs under test are SECURITY DEFINER and read
  -- ownership from auth.uid(), which only needs the jwt claim below.
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);

  -- ── N1a: no merchant rate → completion records the stated 3%, level default ──
  -- 888: a merchant with no configured rule falls back to the owner's stated
  -- 3%. Never null, never 0, and the level says it was defaulted.
  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver');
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

  -- ── N1b: rate present → completion records the configured rate ──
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

  -- ── N1c: an explicit 0% rule is a rate, not a missing one ──
  UPDATE public.commission_rules SET rate = 0 WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o2, c, m1, 'Silent Rates Fixture', 'ready', 'pending', 'card', 100, 20, 120);
  SELECT public.merchant_complete_order(o2) INTO v_res;
  ASSERT (v_res->>'ok')::boolean, '616 N1: completion refused on an explicit 0% rule: '||v_res::text;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order';
  ASSERT rr = 0, '616 N1: explicit 0% not recorded as 0: '||coalesce(rr::text,'null');

  -- ── N2: legacy complete_delivery(uuid) is gone; ride overload survives ──
  ASSERT to_regprocedure('public.complete_delivery(uuid)') IS NULL, '616 N2: legacy complete_delivery(uuid) still exists';
  ASSERT to_regprocedure('public.complete_delivery(uuid,uuid,text,numeric,text)') IS NOT NULL, '616 N2: ride overload lost';
  ASSERT to_regprocedure('public.complete_delivery_no_code(uuid,uuid,text,text,numeric)') IS NOT NULL, '616 N2: no-code completion lost';

  -- ── N3: the writer disguised as a reader is gone ──
  ASSERT to_regprocedure('public.platform_commission_for_reference(text, uuid)') IS NULL, '616 N3: platform_commission_for_reference still exists';

  -- ── N4: a confirmed direct order posts platform_commissions rows ──
  UPDATE public.commission_rules SET rate = 3 WHERE entity_type='account_type' AND entity_key='merchant' AND effective_from = CURRENT_DATE - 30;
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o3, c, m1, 'Silent Rates Fixture', 'delivering', 'pending', 'card', 100, 20, 120);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state)
    VALUES (o3, m1, 'instapay', 'fixture payee', 'confirmed');
  UPDATE public.orders SET status = 'delivered' WHERE id = o3;
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT n = 1, '616 N4: expected one merchant platform row for the direct order, got '||n;
  SELECT commission_rate INTO rr FROM public.platform_commissions WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT rr = 3, '616 N4: expected direct-order rate 3, got '||coalesce(rr::text,'null');
  SELECT commission_amount INTO rr FROM public.platform_commissions WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT rr = 3.00, '616 N4: expected direct-order commission 3.00, got '||coalesce(rr::text,'null');
  SELECT currency INTO st FROM public.platform_commissions WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT st = 'EGP', '616 N4: expected EGP, got '||coalesce(st,'null');
  SELECT count(*) INTO n FROM public.merchant_commission_ledger WHERE order_id = o3 AND kind = 'commission';
  ASSERT n = 1, '616 N4: ledger commission row missing for the direct order';
  -- idempotent: a second post does not duplicate the platform row
  PERFORM public._direct_commission_post(o3);
  SELECT count(*) INTO n FROM public.platform_commissions WHERE reference_id = o3 AND reference_type = 'order';
  ASSERT n = 1, '616 N4: second post duplicated the platform row';
END $$;
ROLLBACK;
