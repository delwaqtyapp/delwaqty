-- 801: the shop's own cancel once it has accepted the order. It must work on
-- confirmed / preparing / ready, require a reason, go through the shared
-- finalizer (stock, coupon, refund once), record why, and refuse the cases
-- that belong to someone else: pending (reject), delivering (on its way) and
-- an accepted captain.
-- Run after migration 801. Synthetic fixtures; everything rolls back.
BEGIN;
SELECT plan(17);

CREATE TEMP TABLE _t801 (owner_id uuid, other_id uuid, admin_id uuid, customer_id uuid,
                         m1 uuid, m2 uuid, p1 uuid, c1 uuid, o_conf uuid, o_prep uuid,
                         o_ready uuid, o_deliv uuid, o_pend uuid, o_cap uuid, o_other uuid);
GRANT SELECT ON _t801 TO anon, authenticated;

SELECT lives_ok($t$
DO $f$
DECLARE o uuid := gen_random_uuid(); x uuid := gen_random_uuid(); ad uuid := gen_random_uuid();
        cu uuid := gen_random_uuid(); m1 uuid := gen_random_uuid(); m2 uuid := gen_random_uuid();
        p1 uuid := gen_random_uuid(); c1 uuid := gen_random_uuid();
        oc uuid := gen_random_uuid(); op uuid := gen_random_uuid(); orr uuid := gen_random_uuid();
        od uuid := gen_random_uuid(); opd uuid := gen_random_uuid(); ocap uuid := gen_random_uuid();
        oth uuid := gen_random_uuid();
        dr uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.users(id, email, full_name, role) VALUES
    (o, o::text||'@example.invalid', 'Cancel Shop Owner', 'customer'),
    (x, x::text||'@example.invalid', 'Other Shop Owner', 'customer'),
    (ad, ad::text||'@example.invalid', 'Platform Admin', 'admin'),
    (cu, cu::text||'@example.invalid', 'Customer', 'customer')
    ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, o, 'Cancel Shop', 15, 20, 'active', true),
           (m2, x, 'Other Shop', 15, 20, 'active', true);
  INSERT INTO public.products(id, merchant_id, name, price, category, stock_quantity)
    VALUES (p1, m1, 'Cancel fixture product', 10, 'Fixture category', 10);
  -- coupons.code and coupons.discount_value are NOT NULL on the real schema
  INSERT INTO public.coupons(id, code, discount_type, discount_value, used_count)
    VALUES (c1, 'FIXTURE-801-' || left(c1::text, 8), 'percentage', 10, 1);
  INSERT INTO public.coupon_redemptions(coupon_id, user_id) VALUES (c1, cu);
  INSERT INTO public.orders(id, user_id, merchant_id, status, subtotal, total_amount,
                            payment_status, coupon_id, stock_decremented)
    VALUES (oc, cu, m1, 'confirmed', 20, 20, 'paid', c1, true),
           (op, cu, m1, 'preparing', 10, 10, 'pending', NULL, false),
           (orr, cu, m1, 'ready', 10, 10, 'pending', NULL, false),
           (od, cu, m1, 'delivering', 10, 10, 'pending', NULL, false),
           (opd, cu, m1, 'pending', 10, 10, 'pending', NULL, false),
           (ocap, cu, m1, 'confirmed', 10, 10, 'pending', NULL, false),
           (oth, cu, m2, 'confirmed', 10, 10, 'pending', NULL, false);
  INSERT INTO public.order_items(order_id, product_id, quantity, unit_price, total_price)
    VALUES (oc, p1, 2, 10, 20);
  -- orders.driver_id has a foreign key to drivers(id), so the accepted
  -- captain has to be a real row, not a random uuid.
  INSERT INTO public.drivers(id, full_name) VALUES (dr, 'Fixture captain');
  UPDATE public.orders SET driver_id = dr WHERE id = ocap;
  INSERT INTO _t801 VALUES (o, x, ad, cu, m1, m2, p1, c1, oc, op, orr, od, opd, ocap, oth);
END
$f$;
$t$, 'fixture: two shops, an admin, a customer, and one order in each state');

-- who may call it
SELECT set_config('request.jwt.claim.sub', (SELECT customer_id::text FROM _t801), true);
SELECT set_config('role', 'authenticated', true);
SELECT is((public.merchant_cancel_order((SELECT o_conf FROM _t801), 'out of stock') ->> 'code'),
  'FORBIDDEN', 'a customer cannot cancel a shop''s order through this path');
SELECT set_config('request.jwt.claim.sub', (SELECT other_id::text FROM _t801), true);
SELECT is((public.merchant_cancel_order((SELECT o_conf FROM _t801), 'out of stock') ->> 'code'),
  'FORBIDDEN', 'another shop''s owner cannot cancel this order');
SELECT set_config('role', 'postgres', true);

-- the reason is required
SELECT lives_ok($t$
DO $f$
DECLARE t _t801%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t801;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order(t.o_conf, '   ');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'code' IS DISTINCT FROM 'REASON_REQUIRED' THEN
    RAISE EXCEPTION 'an empty reason was accepted: %', v;
  END IF;
END
$f$;
$t$, 'an empty reason is refused with REASON_REQUIRED');

-- the states that belong elsewhere
SELECT lives_ok($t$
DO $f$
DECLARE t _t801%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t801;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  IF public.merchant_cancel_order(t.o_pend, 'changed my mind') ->> 'code' IS DISTINCT FROM 'USE_REJECT' THEN
    RAISE EXCEPTION 'a pending order was not sent to the reject path';
  END IF;
  IF public.merchant_cancel_order(t.o_deliv, 'too late') ->> 'code' IS DISTINCT FROM 'OUT_FOR_DELIVERY' THEN
    RAISE EXCEPTION 'a delivering order was not refused with OUT_FOR_DELIVERY';
  END IF;
  PERFORM set_config('role', 'postgres', true);
END
$f$;
$t$, 'pending answers USE_REJECT and delivering answers OUT_FOR_DELIVERY');

SELECT lives_ok($t$
DO $f$
DECLARE t _t801%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t801;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  IF public.merchant_cancel_order(t.o_cap, 'captain is coming') ->> 'code' IS DISTINCT FROM 'CAPTAIN_ASSIGNED' THEN
    RAISE EXCEPTION 'an order with an accepted captain was not refused';
  END IF;
  PERFORM set_config('role', 'postgres', true);
  IF (SELECT status FROM public.orders WHERE id = t.o_cap) <> 'confirmed' THEN
    RAISE EXCEPTION 'the captain order changed state';
  END IF;
END
$f$;
$t$, 'an accepted captain answers CAPTAIN_ASSIGNED and the order is left alone');

-- the real thing: the shop cancels a confirmed order
-- set_config order matters, so this runs in a block instead of a WHERE chain:
-- SQL does not promise left-to-right evaluation of the AND arms, and the last
-- set_config must not fire before the call.
SELECT lives_ok($t$
DO $f$
DECLARE t _t801%ROWTYPE; v jsonb;
BEGIN
  SELECT * INTO t FROM _t801;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v := public.merchant_cancel_order(t.o_conf, 'الصنف خلص من المخزن');
  PERFORM set_config('role', 'postgres', true);
  IF v ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'the shop owner could not cancel an accepted order: %', v;
  END IF;
END
$f$;
$t$, 'the shop owner cancels an order it had already accepted');
SELECT is((SELECT status FROM public.orders WHERE id = (SELECT o_conf FROM _t801)),
  'cancelled', 'the order is cancelled');
SELECT is((SELECT cancelled_by FROM public.orders WHERE id = (SELECT o_conf FROM _t801)),
  'merchant', 'the cancellation is recorded as the shop''s');
SELECT is((SELECT cancelled_reason FROM public.orders WHERE id = (SELECT o_conf FROM _t801)),
  'الصنف خلص من المخزن', 'the shop''s reason is stored');
SELECT is((SELECT cancel_code FROM public.orders WHERE id = (SELECT o_conf FROM _t801)),
  'MERCHANT_CANCELLED', 'the machine-readable reason is recorded');
SELECT is((SELECT stock_quantity FROM public.products WHERE id = (SELECT p1 FROM _t801)), 12,
  'the two units the order took came back to stock');
SELECT is((SELECT used_count FROM public.coupons WHERE id = (SELECT c1 FROM _t801)), 0,
  'the coupon the order used was released');

-- and on the later states too
SELECT lives_ok($t$
DO $f$
DECLARE t _t801%ROWTYPE;
BEGIN
  SELECT * INTO t FROM _t801;
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('role', 'authenticated', true);
  IF public.merchant_cancel_order(t.o_prep, 'مكونات ناقصة') ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'a preparing order could not be cancelled';
  END IF;
  IF public.merchant_cancel_order(t.o_ready, 'طلب غلط من المطبخ') ->> 'ok' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'a ready order could not be cancelled';
  END IF;
  PERFORM set_config('role', 'postgres', true);
  IF (SELECT count(*) FROM public.orders WHERE id IN (t.o_prep, t.o_ready) AND status = 'cancelled') <> 2 THEN
    RAISE EXCEPTION 'preparing/ready cancellations did not stick';
  END IF;
END
$f$;
$t$, 'a preparing and a ready order can be cancelled too');

-- grants and the admin gate
SELECT ok(NOT has_function_privilege('anon', 'public.merchant_cancel_order(uuid,text)', 'EXECUTE'),
  'anon cannot call it');
SELECT ok(has_function_privilege('authenticated', 'public.merchant_cancel_order(uuid,text)', 'EXECUTE'),
  'authenticated can call it (the function decides who may)');
SELECT ok(position('admin_has_permission(''ORDER_CANCEL'')' in
              (SELECT prosrc FROM pg_proc
                WHERE oid = 'public.merchant_cancel_order(uuid,text)'::regprocedure)) > 0,
  'the admin path needs ORDER_CANCEL, like merchant_reject_order (613)');

SELECT * FROM finish();
ROLLBACK;
