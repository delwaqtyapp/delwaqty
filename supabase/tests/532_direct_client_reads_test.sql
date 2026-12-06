-- Run after migration 532. Extended 528 fixtures test the read-only client contract.
-- Run after migration 528. Fixtures and rows roll back. Synthetic data only, no real transfers.
-- Checks: tables closed to clients; payee shown only to the paying customer and only while payment
-- is due; shown total equals stored order total; fee limits and quote state machine; only the right
-- party can act; replays are safe; disputes resolve for the owner only.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); c uuid := gen_random_uuid(); c2 uuid := gen_random_uuid();
  mo uuid := gen_random_uuid(); mo2 uuid := gen_random_uuid();
  du uuid := gen_random_uuid(); du2 uuid := gen_random_uuid();
  dr uuid := gen_random_uuid(); dr2 uuid := gen_random_uuid();
  mer uuid := gen_random_uuid(); mer2 uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid(); o3 uuid := gen_random_uuid();
  m1 uuid; m_other uuid;
  v jsonb; v_err text; t numeric;
  payee text := 'fixture-handle-9';
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[ow,c,c2,mo,mo2,du,du2]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4), '+2010000'||lpad((row_number() over ())::text,5,'0')
    FROM unnest(ARRAY[ow,c,c2,mo,mo2,du,du2]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = ow;
  UPDATE public.users SET role = 'merchant' WHERE id IN (mo, mo2);
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude) VALUES
    (mer, mo, 'Direct Fixture A', 15, 20, 'active', true,30.0444,31.2357), (mer2, mo2, 'Direct Fixture B', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, 'Fixture Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20),
           (dr2, du2, 'Fixture Driver 2', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, discount, total_amount)
    VALUES (o1, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'instapay', 100, 15, 5, 110),
           (o2, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'instapay', 50, 15, 0, 65),
           (o3, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'cash', 50, 15, 0, 65);

  -- tables are closed to clients
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','authenticated',true);
  FOREACH v_err IN ARRAY ARRAY['merchant_payment_methods','merchant_payment_settings','order_direct_payments','order_delivery_quotes','direct_payment_events'] LOOP
    BEGIN EXECUTE 'SELECT count(*) FROM public.'||v_err; RAISE EXCEPTION 'client read %', v_err;
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  PERFORM set_config('role','none',true);
  -- anon cannot call anything
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('role','anon',true);
  BEGIN PERFORM public.merchant_list_payment_methods(); RAISE EXCEPTION 'anon reached list';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role','none',true);

  -- off by default: nobody can enable or start until the owner flips it
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  PERFORM public.merchant_set_payment_method('instapay', payee, 'Main');
  IF public.merchant_set_direct_enabled(true)->>'code' <> 'NOT_LIVE' THEN RAISE EXCEPTION 'enabled while not live'; END IF;
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN UPDATE public.platform_settings SET direct_payment_live = true; EXCEPTION WHEN OTHERS THEN NULL; END;
  PERFORM set_config('role','none',true);
  IF (SELECT direct_payment_live FROM public.platform_settings LIMIT 1) THEN RAISE EXCEPTION 'client wrote settings'; END IF;
  PERFORM public._is_owner_uid(ow);
  UPDATE public.platform_settings SET direct_fee_min = 10, direct_fee_max = 30;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true); PERFORM set_config('role','authenticated',true);
  BEGIN PERFORM public.owner_set_direct_payment_live(true); RAISE EXCEPTION 'merchant set live';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF NOT (public.owner_set_direct_payment_live(true)->>'ok')::boolean THEN RAISE EXCEPTION 'owner live'; END IF;
  PERFORM set_config('role','none',true);
  DELETE FROM public.merchant_payment_methods WHERE merchant_id = mer;
  -- append-only audit
  BEGIN UPDATE public.direct_payment_events SET action = 'x'; RAISE EXCEPTION 'events updated';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT LIKE '%append-only%' THEN RAISE; END IF; END;
  -- merchant methods
  PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
  v := public.merchant_set_payment_method('instapay', payee);
  IF v->>'code' IS DISTINCT FROM 'NO_MERCHANT' THEN RAISE EXCEPTION 'customer set method: %', v; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF public.merchant_set_payment_method('bank', payee)->>'code' <> 'INVALID_KIND' THEN RAISE EXCEPTION 'kind'; END IF;
  IF public.merchant_set_payment_method('instapay', 'x;drop')->>'code' <> 'INVALID_PAYEE' THEN RAISE EXCEPTION 'payee'; END IF;
  v := public.merchant_set_payment_method('instapay', payee, 'Main');
  IF NOT (v->>'ok')::boolean THEN RAISE EXCEPTION 'add: %', v; END IF;
  m1 := (v->>'id')::uuid;
  IF public.merchant_set_payment_method('instapay', payee)->>'code' <> 'DUPLICATE' THEN RAISE EXCEPTION 'dup'; END IF;
  IF public.merchant_set_direct_enabled(true)->>'ok' <> 'true' THEN RAISE EXCEPTION 'enable'; END IF;
  PERFORM public.merchant_set_payment_method('wallet', 'wallet-fixture-2');
  PERFORM public.merchant_set_payment_method('wallet', 'wallet-fixture-3');
  IF public.merchant_set_payment_method('wallet', 'wallet-fixture-4')->>'code' <> 'TOO_MANY_METHODS' THEN RAISE EXCEPTION 'cap'; END IF;
  v := public.merchant_list_payment_methods();
  IF position(payee in v::text) > 0 THEN RAISE EXCEPTION 'list leaks payee'; END IF;
  IF jsonb_array_length(v->'methods') <> 3 OR NOT (v->>'direct_enabled')::boolean THEN RAISE EXCEPTION 'list: %', v; END IF;
  -- an owner with two stores must name one
  PERFORM set_config('role','none',true);
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (gen_random_uuid(), mo, 'Direct Fixture A2', 15, 20, 'active', true,30.0444,31.2357);
  PERFORM set_config('role','authenticated',true);
  IF public.merchant_list_payment_methods()->>'code' <> 'MERCHANT_REQUIRED' THEN RAISE EXCEPTION 'two stores not asked'; END IF;
  IF jsonb_array_length(public.merchant_list_payment_methods(mer)->'methods') <> 3 THEN RAISE EXCEPTION 'named store'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  IF public.merchant_list_payment_methods(mer)->>'code' <> 'NO_MERCHANT' THEN RAISE EXCEPTION 'foreign store named'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM public.merchant_set_direct_enabled(true, mer);
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  -- another merchant cannot remove this method
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  IF public.merchant_remove_payment_method(m1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'cross remove'; END IF;
  PERFORM set_config('role','none',true);
  SELECT id INTO m_other FROM public.merchant_payment_methods WHERE merchant_id = mer AND kind = 'wallet' LIMIT 1;
  UPDATE public.merchant_payment_methods SET is_active = false WHERE id = m_other;
  -- a method of merchant A is not valid for an order of merchant B
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (gen_random_uuid(), c2, mer2, 'Direct Fixture B', 'confirmed', 'pending', 'instapay', 40, 10, 50);

  -- 532: customer method discovery only on their payable transfer order.
  PERFORM set_config('request.jwt.claim.sub', c2::text, true); PERFORM set_config('role','authenticated',true);
  IF public.direct_payment_context(o1)->>'code' IS DISTINCT FROM 'NOT_FOUND' THEN RAISE EXCEPTION 'foreign context'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  v := public.direct_payment_context(o1);
  IF jsonb_array_length(v->'methods') <> 1 OR position(payee in v::text)>0 THEN RAISE EXCEPTION 'masked discovery'; END IF;
  IF jsonb_array_length(public.direct_payment_context(o3)->'methods') <> 0 THEN RAISE EXCEPTION 'cash discovery'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF jsonb_array_length(public.direct_payment_context(o1)->'methods') <> 0 THEN RAISE EXCEPTION 'merchant discovers customer methods'; END IF;
  -- start
  PERFORM set_config('request.jwt.claim.sub', c2::text, true); PERFORM set_config('role','authenticated',true);
  IF public.start_direct_payment(o1, m1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'other customer started'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  IF public.start_direct_payment(o3, m1)->>'code' <> 'WRONG_PAYMENT_METHOD' THEN RAISE EXCEPTION 'cash order started'; END IF;
  IF public.start_direct_payment(o1, m_other)->>'code' <> 'INVALID_METHOD' THEN RAISE EXCEPTION 'inactive method'; END IF;
  IF NOT (public.start_direct_payment(o1, m1)->>'ok')::boolean THEN RAISE EXCEPTION 'start'; END IF;
  IF public.start_direct_payment(o1, m1)->>'code' <> 'ALREADY_STARTED' THEN RAISE EXCEPTION 'restart'; END IF;
  -- payee not shown before the total is agreed
  IF public.direct_payment_payee(o1)->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION 'payee early'; END IF;

  -- quote: limits unset -> no quote; wrong actors refused
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM set_config('role','none',true);
  UPDATE public.platform_settings SET direct_fee_min = NULL, direct_fee_max = NULL;
  PERFORM set_config('role','authenticated',true);
  IF public.merchant_propose_delivery_fee(o1, 20)->>'code' <> 'FEE_LIMITS_NOT_SET' THEN RAISE EXCEPTION 'limits unset'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo2::text, true);
  IF public.merchant_propose_delivery_fee(o1, 20)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'other merchant quoted'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  BEGIN PERFORM public.owner_set_direct_payment_limits(10, 30); RAISE EXCEPTION 'merchant set limits';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF NOT (public.owner_set_direct_payment_limits(10, 30)->>'ok')::boolean THEN RAISE EXCEPTION 'owner limits'; END IF;
  IF public.owner_set_direct_payment_limits(30, 10)->>'code' <> 'INVALID_LIMITS' THEN RAISE EXCEPTION 'limits order'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF public.merchant_propose_delivery_fee(o1, 31)->>'code' <> 'FEE_OUT_OF_RANGE' THEN RAISE EXCEPTION 'high fee'; END IF;
  IF public.merchant_propose_delivery_fee(o1, 9)->>'code' <> 'FEE_OUT_OF_RANGE' THEN RAISE EXCEPTION 'low fee'; END IF;
  IF NOT (public.merchant_propose_delivery_fee(o1, 25)->>'ok')::boolean THEN RAISE EXCEPTION 'propose'; END IF;
  -- the customer cannot accept before the driver does
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  IF public.customer_respond_delivery_total(o1, true)->>'code' <> 'NO_ACCEPTED_QUOTE' THEN RAISE EXCEPTION 'customer before driver'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  IF public.driver_respond_delivery_fee(o1, true)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'other driver'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  v := public.direct_payment_context(o1);
  IF public.respond_direct_quote(o1,'driver',true,(v->>'quote_id')::uuid,26,NULL)->>'code' IS DISTINCT FROM 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'driver stale fee'; END IF;
  IF public.respond_direct_quote(o1,'driver',true,gen_random_uuid(),25,NULL)->>'code' IS DISTINCT FROM 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'driver stale quote'; END IF;
  IF NOT (public.respond_direct_quote(o1,'driver',true,(v->>'quote_id')::uuid,25,NULL)->>'ok')::boolean THEN RAISE EXCEPTION 'driver wrapper accept'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  v := public.direct_payment_context(o1);
  IF (v->>'quote_total')::numeric IS DISTINCT FROM 120 THEN RAISE EXCEPTION 'quote total'; END IF;
  IF position(payee in v::text)>0 THEN RAISE EXCEPTION 'context leaks payee'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  v := public.driver_direct_orders();
  IF jsonb_array_length(v->'orders')<>1 OR v->'orders'->0->>'order_id'<>o1::text THEN RAISE EXCEPTION 'driver queue'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du2::text, true);
  IF jsonb_array_length(public.driver_direct_orders()->'orders')<>0 THEN RAISE EXCEPTION 'foreign driver queue'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  v := public.direct_payment_context(o1);
  IF public.respond_direct_quote(o1,'customer',true,(v->>'quote_id')::uuid,25,121)->>'code' IS DISTINCT FROM 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'stale total accepted'; END IF;
  IF public.respond_direct_quote(o1,'customer',true,gen_random_uuid(),25,120)->>'code' IS DISTINCT FROM 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'stale quote accepted'; END IF;
  IF public.respond_direct_quote(o1,'customer',true,(v->>'quote_id')::uuid,26,120)->>'code' IS DISTINCT FROM 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'stale fee accepted'; END IF;
  v := public.respond_direct_quote(o1,'customer',true,(v->>'quote_id')::uuid,25,120);
  -- 110 - 15 + 25
  IF NOT (v->>'ok')::boolean OR (v->>'total')::numeric <> 120 OR (v->>'delivery_fee')::numeric <> 25 THEN RAISE EXCEPTION 'accept: %', v; END IF;
  IF public.customer_respond_delivery_total(o1, true)->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION 'double accept'; END IF;

  -- payee: only the customer, and the total shown equals the stored order
  v := public.direct_payment_payee(o1);
  IF v->>'payee' <> payee OR (v->>'total')::numeric <> 120 THEN RAISE EXCEPTION 'payee: %', v; END IF;
  PERFORM set_config('request.jwt.claim.sub', c2::text, true);
  IF public.direct_payment_payee(o1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'payee to other'; END IF;
  FOREACH v_err IN ARRAY ARRAY[mo::text, du::text, ow::text] LOOP
    PERFORM set_config('request.jwt.claim.sub', v_err, true);
    IF position(payee in public.get_direct_payment(o1)::text) > 0 THEN RAISE EXCEPTION 'status leaks payee'; END IF;
    IF public.direct_payment_payee(o1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'payee to party'; END IF;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET total_amount = 121 WHERE id = o1;
  PERFORM set_config('role','authenticated',true);
  IF public.direct_payment_payee(o1)->>'code' <> 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'tamper not caught'; END IF;
  IF public.customer_mark_paid(o1)->>'code' <> 'TOTAL_CHANGED' THEN RAISE EXCEPTION 'tamper mark'; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET total_amount = 120 WHERE id = o1;
  PERFORM set_config('role','authenticated',true);

  -- paid -> merchant confirms (replay safe, others refused)
  IF NOT (public.customer_mark_paid(o1)->>'ok')::boolean THEN RAISE EXCEPTION 'mark paid'; END IF;
  IF NOT (public.customer_mark_paid(o1)->>'already')::boolean THEN RAISE EXCEPTION 'mark replay'; END IF;
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  IF public.merchant_confirm_payment_received(o1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'driver confirmed'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  IF public.merchant_confirm_payment_received(o1)->>'code' <> 'NOT_FOUND' THEN RAISE EXCEPTION 'customer confirmed'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF NOT (public.merchant_confirm_payment_received(o1)->>'ok')::boolean THEN RAISE EXCEPTION 'confirm'; END IF;
  IF NOT (public.merchant_confirm_payment_received(o1)->>'already')::boolean THEN RAISE EXCEPTION 'confirm replay'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  IF public.direct_payment_payee(o1)->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION 'payee after confirm'; END IF;

  -- dispute path on a second order: not received -> owner resolves, nobody else can
  IF NOT (public.start_direct_payment(o2, m1)->>'ok')::boolean THEN RAISE EXCEPTION 'start 2'; END IF;
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  PERFORM public.merchant_propose_delivery_fee(o2, 12);
  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  PERFORM public.driver_respond_delivery_fee(o2, true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM public.customer_respond_delivery_total(o2, true);
  PERFORM public.customer_mark_paid(o2);
  PERFORM set_config('request.jwt.claim.sub', mo::text, true);
  IF NOT (public.merchant_report_payment_not_received(o2, 'nothing arrived')->>'ok')::boolean THEN RAISE EXCEPTION 'report'; END IF;
  FOREACH v_err IN ARRAY ARRAY[mo::text, c::text, du::text] LOOP
    PERFORM set_config('request.jwt.claim.sub', v_err, true);
    BEGIN PERFORM public.owner_resolve_direct_dispute(o2, 'confirmed'); RAISE EXCEPTION 'non-owner resolved';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'FORBIDDEN' THEN RAISE; END IF; END;
  END LOOP;
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  IF public.owner_resolve_direct_dispute(o2, 'nonsense')->>'code' <> 'INVALID_OUTCOME' THEN RAISE EXCEPTION 'outcome'; END IF;
  IF NOT (public.owner_resolve_direct_dispute(o2, 'closed_unpaid')->>'ok')::boolean THEN RAISE EXCEPTION 'resolve'; END IF;
  IF public.owner_resolve_direct_dispute(o2, 'confirmed')->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION 'resolve twice'; END IF;
  PERFORM set_config('role','none',true);
  IF NOT EXISTS (SELECT 1 FROM public.direct_payment_events WHERE order_id = o2 AND action = 'owner_resolved') THEN
    RAISE EXCEPTION 'no audit row';
  END IF;
  IF EXISTS (SELECT 1 FROM public.direct_payment_events WHERE meta::text LIKE '%'||payee||'%') THEN
    RAISE EXCEPTION 'audit holds payee';
  END IF;
  -- method kind must fit the order; a cancelled order closes the row and refuses payee/mark/confirm
  DECLARE o4 uuid := gen_random_uuid(); mw uuid := gen_random_uuid();
  BEGIN
    INSERT INTO public.merchant_payment_methods(id, merchant_id, kind, payee_ref) VALUES (mw, mer, 'wallet', 'wallet-kind-test');
    INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
      VALUES (o4, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'instapay', 50, 15, 65);
    PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
    IF public.start_direct_payment(o4, mw)->>'code' <> 'METHOD_MISMATCH' THEN RAISE EXCEPTION 'wallet for instapay order'; END IF;
    IF NOT (public.start_direct_payment(o4, m1)->>'ok')::boolean THEN RAISE EXCEPTION 'start o4'; END IF;
    PERFORM set_config('role','none',true);
    UPDATE public.order_direct_payments SET state = 'awaiting_payment', agreed_fee = 15, agreed_total = 65 WHERE order_id = o4;
    UPDATE public.orders SET status = 'cancelled' WHERE id = o4;
    IF (SELECT state FROM public.order_direct_payments WHERE order_id = o4) <> 'cancelled' THEN RAISE EXCEPTION 'row not closed on cancel'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.direct_payment_events WHERE order_id = o4 AND action = 'order_cancelled') THEN RAISE EXCEPTION 'no cancel event'; END IF;
    PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
    IF public.direct_payment_payee(o4)->>'code' <> 'ORDER_CANCELLED' THEN RAISE EXCEPTION 'payee after cancel'; END IF;
    IF public.customer_mark_paid(o4)->>'code' <> 'ORDER_CANCELLED' THEN RAISE EXCEPTION 'mark after cancel'; END IF;
    PERFORM set_config('request.jwt.claim.sub', mo::text, true);
    IF public.merchant_confirm_payment_received(o4)->>'code' <> 'ORDER_CANCELLED' THEN RAISE EXCEPTION 'confirm after cancel'; END IF;
    PERFORM set_config('role','none',true);
  END;
  -- one flow per order, both directions
  DECLARE o5 uuid := gen_random_uuid(); o6 uuid := gen_random_uuid();
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
      VALUES (o5, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'instapay', 50, 15, 65),
             (o6, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'instapay', 50, 15, 65);
    INSERT INTO public.order_payments(order_id, kind, amount, method, status, created_by)
      VALUES (o5, 'deposit', 10, 'instapay', 'pending', c);
    PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
    IF public.start_direct_payment(o5, m1)->>'code' <> 'OTHER_FLOW_IN_USE' THEN RAISE EXCEPTION 'direct started over order_payments'; END IF;
    PERFORM public.start_direct_payment(o6, m1);
    PERFORM set_config('role','none',true);
    BEGIN
      INSERT INTO public.order_payments(order_id, kind, amount, method, status, created_by) VALUES (o6, 'deposit', 10, 'instapay', 'pending', c);
      RAISE EXCEPTION 'order_payments accepted on a direct order';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'DIRECT_PAYMENT_IN_USE' THEN RAISE; END IF; END;
  END;
  -- quote is bound to the driver: a redispatched order refuses the old quote
  DECLARE o7 uuid := gen_random_uuid();
  BEGIN
    INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, driver_id, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
      VALUES (o7, c, mer, 'Direct Fixture A', dr, 'confirmed', 'pending', 'instapay', 50, 15, 65);
    PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
    PERFORM public.start_direct_payment(o7, m1);
    PERFORM set_config('request.jwt.claim.sub', mo::text, true);
    PERFORM public.merchant_propose_delivery_fee(o7, 20);
    PERFORM set_config('request.jwt.claim.sub', du::text, true);
    PERFORM public.driver_respond_delivery_fee(o7, true);
    PERFORM set_config('role','none',true);
    UPDATE public.orders SET driver_id = dr2 WHERE id = o7;
    PERFORM set_config('request.jwt.claim.sub', c::text, true); PERFORM set_config('role','authenticated',true);
    IF public.customer_respond_delivery_total(o7, true)->>'code' <> 'DRIVER_CHANGED' THEN RAISE EXCEPTION 'old quote accepted after redispatch'; END IF;
    PERFORM set_config('role','none',true);
  END;
  -- 532 cancelled-after-paid remains visible without exposing the payee.
  PERFORM set_config('role','none',true);
  UPDATE public.orders SET status='cancelled' WHERE id=o1;
  PERFORM set_config('request.jwt.claim.sub',c::text,true); PERFORM set_config('role','authenticated',true);
  v := public.direct_payment_context(o1);
  IF (v->>'refund_by_merchant')::boolean IS DISTINCT FROM true OR position(payee in v::text)>0 THEN RAISE EXCEPTION 'refund context'; END IF;
  PERFORM set_config('role','none',true);
  SELECT total_amount INTO t FROM public.orders WHERE id = o3;
  IF t <> 65 THEN RAISE EXCEPTION 'cash order touched'; END IF;
END $$;
ROLLBACK;
