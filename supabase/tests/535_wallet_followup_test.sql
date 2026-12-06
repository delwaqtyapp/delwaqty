-- Run after 533 and 535. Fixtures roll back.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid(); du uuid := gen_random_uuid(); du2 uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid(); o1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
  v jsonb; id1 uuid; n int;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,mo,mo2,du,du2,c]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010003'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,mo,mo2,du,du2,c]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude) VALUES
    (m1, mo, 'Followup One', 15, 20, 'active', true,30.0444,31.2357), (m2, mo2, 'Followup Two', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Followup Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o1, c, m1, 'Followup One', dr, 'delivering', 'pending', 'instapay', 50, 20, 70);
  INSERT INTO public.order_direct_payments(order_id, merchant_id, method_kind, payee_snapshot, state, agreed_fee, agreed_total)
    VALUES (o1, m1, 'instapay', 'fixture-payee', 'confirmed', 20, 70);
  UPDATE public.orders SET status = 'delivered' WHERE id = o1;

  -- payee: owner only; merchants see it in status; the change log holds no value
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN PERFORM public.owner_set_wallet_payee('not allowed'); RAISE EXCEPTION 'merchant set payee';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  BEGIN PERFORM public.owner_get_wallet_payee(); RAISE EXCEPTION 'merchant read owner payee';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  IF (public.merchant_wallet_status()->'payee') <> 'null'::jsonb THEN RAISE EXCEPTION 'payee should start empty'; END IF;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF NOT (public.owner_set_wallet_payee('fixture-payee-value')->>'ok')::boolean THEN RAISE EXCEPTION 'owner set'; END IF;
  IF public.owner_set_wallet_payee(repeat('x', 121))->>'code' <> 'INVALID' THEN RAISE EXCEPTION 'long payee'; END IF;
  IF public.owner_get_wallet_payee()->>'payee' <> 'fixture-payee-value' THEN RAISE EXCEPTION 'owner get'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF public.merchant_wallet_status()->>'payee' <> 'fixture-payee-value' THEN RAISE EXCEPTION 'merchant status payee'; END IF;
  PERFORM set_config('role','none',true);
  IF EXISTS (SELECT 1 FROM public.merchant_wallet_changes WHERE area = 'payee' AND detail::text ILIKE '%fixture-payee-value%') THEN RAISE EXCEPTION 'payee value logged'; END IF;
  PERFORM set_config('role','authenticated',true);

  -- idempotency: same key returns the first request; different merchant may reuse the key
  v := public.merchant_request_commission_topup(10, 'r', NULL, NULL, 'key-12345678');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'first request %', v; END IF;
  id1 := (v->>'id')::uuid;
  v := public.merchant_request_commission_topup(10, 'r', NULL, NULL, 'key-12345678');
  IF (v->>'id')::uuid <> id1 OR NOT (v->>'duplicate')::boolean THEN RAISE EXCEPTION 'retry made a new request'; END IF;
  IF public.merchant_request_commission_topup(10, 'r', NULL, NULL, 'short')->>'code' <> 'INVALID_KEY' THEN RAISE EXCEPTION 'short key'; END IF;
  IF public.merchant_request_commission_topup(1000001, 'r')->>'code' <> 'INVALID_AMOUNT' THEN RAISE EXCEPTION 'cap'; END IF;
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO n FROM public.merchant_commission_topups WHERE merchant_id = m1; IF n <> 1 THEN RAISE EXCEPTION 'duplicate rows %', n; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true); PERFORM set_config('role','authenticated',true);
  v := public.merchant_request_commission_topup(10, 'r', NULL, NULL, 'key-12345678');
  IF (v->>'id')::uuid = id1 THEN RAISE EXCEPTION 'key leaked across merchants'; END IF;
  PERFORM set_config('role','none',true);

  -- my_pending_handoffs: driver and merchant see theirs, strangers see none, confirmed ones drop out
  PERFORM set_config('request.jwt.claim.sub', du::text, true); PERFORM set_config('role','authenticated',true);
  v := public.my_pending_handoffs();
  IF jsonb_array_length(v->'items') <> 1 OR v->'items'->0->>'role' <> 'driver' OR (v->'items'->0->>'my_confirmed')::boolean THEN RAISE EXCEPTION 'driver view %', v; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF jsonb_array_length(public.my_pending_handoffs()->'items') <> 1 THEN RAISE EXCEPTION 'merchant view'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  IF jsonb_array_length(public.my_pending_handoffs()->'items') <> 0 THEN RAISE EXCEPTION 'stranger sees a handoff'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  IF jsonb_array_length(public.my_pending_handoffs()->'items') <> 0 THEN RAISE EXCEPTION 'other driver sees a handoff'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM public.confirm_handoff(o1);
  IF NOT (public.my_pending_handoffs()->'items'->0->>'my_confirmed')::boolean THEN RAISE EXCEPTION 'my_confirmed'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM public.confirm_handoff(o1);
  IF jsonb_array_length(public.my_pending_handoffs()->'items') <> 0 THEN RAISE EXCEPTION 'done handoff still listed'; END IF;
  PERFORM set_config('role','none',true);

  -- anon closed
  PERFORM set_config('request.jwt.claim.sub','',true); PERFORM set_config('role','anon',true);
  BEGIN PERFORM public.my_pending_handoffs(); RAISE EXCEPTION 'anon handoffs';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.owner_get_wallet_payee(); RAISE EXCEPTION 'anon payee';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role','none',true);
END $$;
ROLLBACK;
