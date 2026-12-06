-- Run after migration 526. Fixtures and rows roll back.
-- Busy pause (set_my_busy, MERCHANT_BUSY, self-heal by time, merchants_public exposure)
-- and server auto-accept in create_order (cash orders only).
BEGIN;
DO $$
DECLARE
  c uuid := gen_random_uuid();
  o uuid := gen_random_uuid();
  o2 uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  pr uuid := gen_random_uuid();
  v_res jsonb;
  v_err text;
  v_n int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (c,c::text||'@example.invalid'),(o,o::text||'@example.invalid'),(o2,o2::text||'@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES
    (c,c::text||'@example.invalid','customer'),
    (o,o::text||'@example.invalid','merchant'),
    (o2,o2::text||'@example.invalid','merchant')
    ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET full_name='zz526 customer', phone='+201000000526' WHERE id=c;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open,latitude,longitude)
    VALUES (mer, o, 'Busy Fixture Store', 15, 20, 'active', true,30.0444,31.2357);
  INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
    VALUES (pr, mer, 'Item A', 50, true, 100);

  -- another merchant cannot touch it; owner validates minutes
  PERFORM set_config('request.jwt.claim.sub', o2::text, true);
  PERFORM set_config('role','authenticated',true);
  IF public.set_my_busy(30)->>'ok' = 'true' THEN RAISE EXCEPTION 'non-owner set busy'; END IF;
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  IF public.set_my_busy(7)->>'code' IS DISTINCT FROM 'INVALID_MINUTES' THEN RAISE EXCEPTION 'minutes not validated'; END IF;

  -- busy: customer is refused with MERCHANT_BUSY, merchants_public shows busy_until
  IF NOT (public.set_my_busy(30)->>'ok')::boolean THEN RAISE EXCEPTION 'set_my_busy failed'; END IF;
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  BEGIN PERFORM public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
          'Test address', 30.0, 31.0, 'cash', null, null, 'zz-526-k01'); v_err := NULL;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  IF v_err IS DISTINCT FROM 'MERCHANT_BUSY' THEN RAISE EXCEPTION 'expected MERCHANT_BUSY, got %', v_err; END IF;
  IF (SELECT busy_until FROM public.merchants_public WHERE id = mer) IS NULL THEN RAISE EXCEPTION 'view hides busy_until'; END IF;
  IF public.merchant_accepting_orders(mer) THEN RAISE EXCEPTION 'busy merchant accepting'; END IF;

  -- boundary: busy_until in the past is open again
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET busy_until = now() - interval '1 second' WHERE id = mer;
  IF (SELECT busy_until FROM public.merchants_public WHERE id = mer) IS NOT NULL THEN RAISE EXCEPTION 'expired busy still shown'; END IF;
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
          'Test address', 30.0, 31.0, 'cash', null, null, 'busy-1');
  IF NOT (v_res->>'ok')::boolean OR v_res->>'status' <> 'pending' THEN RAISE EXCEPTION 'order after busy: %', v_res; END IF;

  -- clear works, a pending order stays pending while busy is set later
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  PERFORM public.set_my_busy(60);
  IF (SELECT status FROM public.orders WHERE id = (v_res->>'order_id')::uuid) <> 'pending' THEN RAISE EXCEPTION 'in-flight order changed'; END IF;
  IF NOT (public.set_my_busy(0)->>'ok')::boolean THEN RAISE EXCEPTION 'clear failed'; END IF;
  IF (SELECT busy_until FROM public.merchants_public WHERE id = mer) IS NOT NULL THEN RAISE EXCEPTION 'clear did not clear'; END IF;

  -- rate limit: 10 sets per hour
  FOR v_n IN 1..9 LOOP PERFORM public.set_my_busy(15); END LOOP;
  IF public.set_my_busy(15)->>'code' IS DISTINCT FROM 'RATE_LIMITED' THEN RAISE EXCEPTION 'no rate limit'; END IF;
  IF NOT (public.set_my_busy(0)->>'ok')::boolean THEN RAISE EXCEPTION 'clear blocked by rate limit'; END IF;

  -- auto accept: flag on + cash -> confirmed; flag on + non-cash -> stays pending; flag off -> pending
  PERFORM set_config('role','none',true);
  INSERT INTO public.restaurant_settings(merchant_id, auto_accept_orders) VALUES (mer, true);
  PERFORM set_config('request.jwt.claim.sub', c::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
          'Test address', 30.0, 31.0, 'cash', null, null, 'auto-1');
  IF v_res->>'status' <> 'confirmed'
     OR (SELECT status FROM public.orders WHERE id = (v_res->>'order_id')::uuid) <> 'confirmed' THEN
    RAISE EXCEPTION 'auto accept did not confirm: %', v_res;
  END IF;
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
          'Test address', 30.0, 31.0, 'cash', null, null, 'auto-1');
  IF NOT (v_res->>'idempotent_replay')::boolean THEN RAISE EXCEPTION 'replay broken'; END IF;
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
          'Test address', 30.0, 31.0, 'instapay', null, null, 'auto-3');
  IF v_res->>'status' <> 'pending' THEN RAISE EXCEPTION 'non-cash order was auto-accepted: %', v_res; END IF;
  PERFORM set_config('role','none',true);
  UPDATE public.restaurant_settings SET auto_accept_orders = false WHERE merchant_id = mer;
  PERFORM set_config('role','authenticated',true);
  v_res := public.create_order(mer, jsonb_build_array(jsonb_build_object('product_id', pr, 'quantity', 1)),
          'Test address', 30.0, 31.0, 'cash', null, null, 'auto-2');
  IF v_res->>'status' <> 'pending' THEN RAISE EXCEPTION 'flag off but order confirmed: %', v_res; END IF;
END $$;
SELECT 'PASS: 526_busy_for_now_auto_accept_test.sql' AS result;
ROLLBACK;
