-- 904: the remittance QR scan settles every open obligation at the shop, and
-- leaves nothing open behind a spent token.
--
-- The scan's loop is `FOR ob IN SELECT ... FOR UPDATE LOOP`, and with 51 open
-- obligations it reaches a second fetch of its cursor. This fixture exists so
-- that second fetch happens on every run: 51 goods obligations, one token
-- covering all of them, and the assertions below read the whole post-state -
-- the settled total, the settled row count, the open row count, the token, the
-- insurance holds, the handoffs, and an idempotent second scan.
--
-- 51 is not a threshold and this is not a proof of the deadlock. The deadlock
-- the 904 fix is written for needs two transactions, and where it is reachable
-- depends on the plan the planner picks for the loop's query rather than on a
-- fetch size: the old body was measured deadlocking at 50 and at 51 and not at
-- 2 or 3. One session cannot deadlock, so this file is green against the
-- pre-904 body and green after it. It is a regression against a scan that
-- settles part of the set and answers ok; the two-session proof belongs to the
-- money chain, and a CI version of it is a separate change.
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid(); mo uuid := gen_random_uuid(); du uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); dr uuid := gen_random_uuid();
  v_tok text := 'qr51-' || replace(gen_random_uuid()::text, '-', '');
  n integer; v_sum numeric; r jsonb; st text; tok_used timestamptz; v_order record;
BEGIN
  INSERT INTO auth.users(id,email) SELECT x, x::text||'@example.invalid' FROM unnest(ARRAY[c,mo,du]) x;
  INSERT INTO public.users(id,email,role,full_name,phone)
    SELECT x, x::text||'@example.invalid', 'customer', 'Fixture '||left(x::text,4),
           '+2010022'||lpad((row_number() over ())::text,5,'0')
      FROM unnest(ARRAY[c,mo,du]) x ON CONFLICT(id) DO NOTHING;
  UPDATE public.commission_rules SET is_active = false
   WHERE entity_type = 'account_type' AND entity_key IN ('merchant','driver');
  INSERT INTO public.commission_rules (entity_type, entity_key, rate, description)
  VALUES ('account_type', 'driver', 7, '904 QR batch fixture rule'),
         ('account_type', 'merchant', 3, '904 QR batch fixture rule');
  INSERT INTO public.merchants(id, owner_user_id, name, type, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (m1, mo, '904 QR Batch Fixture', 'restaurant', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES (dr, du, '904 QR Batch Driver', 'approved', true, true, true, ARRAY['parcel']::text[], 15, 20);

  -- 51 deliveries through the path the app uses, the same one 896 uses for a
  -- single order: the goods obligation is written by the delivery, not here.
  INSERT INTO public.orders(id,user_id,merchant_id,merchant_name,driver_id,status,payment_status,payment_method,
                            subtotal,delivery_fee,total_amount)
  SELECT gen_random_uuid(), c, m1, '904 QR Batch Fixture', dr, 'delivering', 'pending', 'cash', 100, 20, 120
    FROM generate_series(1,51) g;
  UPDATE public.orders SET status = 'delivered' WHERE merchant_id = m1 AND driver_id = dr;
  UPDATE public.orders SET cash_collected_at = now() WHERE merchant_id = m1 AND driver_id = dr;

  SELECT count(*), COALESCE(sum(amount), 0) INTO n, v_sum FROM public.driver_obligations
   WHERE driver_id = dr AND merchant_id = m1 AND kind = 'goods';
  ASSERT n = 51, '904: the fixture wrote ' || n || ' goods obligations, expected 51';
  ASSERT v_sum = 5100, '904: the fixture wrote ' || v_sum || ' in goods obligations, expected 5100';

  -- a 10 hold on every order, so the scan's releases have something to release
  INSERT INTO public.driver_insurance_accounts(driver_id, balance) VALUES (dr, 1000);
  -- v_order, not o: the two queries below alias public.orders as o, and a
  -- PL/pgSQL variable of the same name makes them ambiguous at run time
  -- ("It could refer to either a PL/pgSQL variable or a table column"), which
  -- is a parse failure of the whole block, not a failed assertion.
  FOR v_order IN SELECT id FROM public.orders WHERE merchant_id = m1 LOOP
    ASSERT public._driver_insurance_reserve(dr, v_order.id, 10) IS TRUE,
      '904: could not place the insurance hold for order ' || v_order.id;
  END LOOP;

  INSERT INTO public.merchant_remittance_tokens(merchant_id, token, amount, expires_at, created_by)
  VALUES (m1, v_tok, 5100, now() + interval '10 minutes', mo);

  PERFORM set_config('request.jwt.claim.sub', du::text, true);
  r := public.captain_confirm_remittance_qr(v_tok);
  ASSERT (r->>'ok')::boolean IS TRUE, '904: the scan failed: ' || r::text;

  -- the assertion this file exists for: 51 settled, not the first 50.
  ASSERT (r->>'settled_total')::numeric = 5100,
    '904: the scan settled ' || (r->>'settled_total') || ' of 5100 open - the fixture had 51 goods obligations and the scan left some of them unsettled';
  ASSERT (r->>'cash_received')::numeric = (r->>'settled_total')::numeric,
    '904: the scan reports ' || (r->>'cash_received') || ' received and ' || (r->>'settled_total') || ' settled';

  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE driver_id = dr AND merchant_id = m1 AND kind = 'goods' AND status = 'settled';
  ASSERT n = 51, '904: ' || n || ' of 51 goods obligations are settled after the scan';
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE driver_id = dr AND merchant_id = m1 AND kind = 'goods' AND status = 'open';
  ASSERT n = 0, '904: ' || n || ' goods obligations are still open after the scan';

  SELECT used_at INTO tok_used FROM public.merchant_remittance_tokens WHERE token = v_tok;
  ASSERT tok_used IS NOT NULL, '904: an accepted scan left the token unused';

  SELECT count(*) INTO n FROM public.driver_insurance_reservations res
    JOIN public.orders o ON o.id = res.order_id
   WHERE o.merchant_id = m1 AND res.status = 'released';
  ASSERT n = 51, '904: the scan released ' || n || ' of 51 insurance holds';

  SELECT count(*) INTO n FROM public.direct_handoffs h
    JOIN public.orders o ON o.id = h.order_id
   WHERE o.merchant_id = m1 AND h.state = 'both_confirmed';
  ASSERT n = 51, '904: the scan confirmed ' || n || ' of 51 handoffs';

  -- a second scan of the same token is the idempotent no-op, not a second
  -- settlement of anything the first scan left behind
  r := public.captain_confirm_remittance_qr(v_tok);
  ASSERT (r->>'already')::boolean IS TRUE, '904: a second scan was not answered already: ' || r::text;
  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE driver_id = dr AND merchant_id = m1 AND kind = 'goods' AND status = 'settled';
  ASSERT n = 51, '904: the second scan changed the settled count to ' || n;
END $$;
ROLLBACK;
