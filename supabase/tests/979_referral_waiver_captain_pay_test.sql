-- 979: a waived referral delivery pays the captain exactly what an unwaived one does
--
-- The claim this file proves, on two real checkouts of the same shop:
--   * the waived order stores delivery_fee 0 and delivery_fee_waived = the fee;
--   * the captain's earning is identical on both orders;
--   * the commission booked on the captain's gross is identical on both;
--   * the platform books one promotion cost equal to the fee, and its revenue on
--     the waived order is the plain order's minus exactly that fee.
-- On the body 979 replaces, the first and second both fail: delivery_fee is 0 and
-- there is no second column, so the earning is 0 and the commission is 0.
BEGIN;
CREATE TEMP TABLE t979 AS
  SELECT gen_random_uuid() AS owner_id,   gen_random_uuid() AS inviter_id,
         gen_random_uuid() AS invitee_id, gen_random_uuid() AS plain_id,
         gen_random_uuid() AS driver_user_id, gen_random_uuid() AS merchant_id,
         gen_random_uuid() AS product_id;

INSERT INTO auth.users(id, email)
  SELECT owner_id,   'zz979-owner@example.invalid'   FROM t979
  UNION ALL SELECT inviter_id, 'zz979-inviter@example.invalid' FROM t979
  UNION ALL SELECT invitee_id, 'zz979-invitee@example.invalid' FROM t979
  UNION ALL SELECT plain_id,   'zz979-plain@example.invalid'   FROM t979
  UNION ALL SELECT driver_user_id, 'zz979-driver@example.invalid' FROM t979;
UPDATE public.users u SET role = 'owner', user_type = 'owner', verification_status = 'approved'
  FROM t979 WHERE u.id = t979.owner_id;
UPDATE public.users u SET role = 'customer', user_type = 'customer', verification_status = 'approved'
  FROM t979 WHERE u.id IN (t979.inviter_id, t979.invitee_id, t979.plain_id);
UPDATE public.users u SET role = 'driver', user_type = 'driver', verification_status = 'approved'
  FROM t979 WHERE u.id = t979.driver_user_id;

-- The shop carries a pin: 979 must not depend on where a merchant sits, and a
-- pinned shop stays active under 968's go-live rule as well.
INSERT INTO public.merchants(id, owner_user_id, name, type, status, is_open,
  delivery_fee, min_order, latitude, longitude, rating)
  SELECT merchant_id, owner_id, 'zz979 store', 'clothing', 'active', true,
         20, 0, 30.0444, 31.2357, 5.0 FROM t979;
INSERT INTO public.products(id, merchant_id, name, price, is_available, stock_quantity)
  SELECT product_id, merchant_id, 'zz979 item', 100, true, 100 FROM t979;
INSERT INTO public.drivers(user_id, full_name, is_active, is_verified, verification_status)
  SELECT driver_user_id, 'zz979 driver', true, true, 'approved' FROM t979;

DO $$
DECLARE
  t record; v_driver uuid; v_res jsonb; v_n int;
  v_waived_oid uuid; v_plain_oid uuid;
  v_fee numeric; v_waived_amt numeric;
  v_earn_w numeric; v_earn_p numeric;
  v_comm_w numeric; v_comm_p numeric;
  v_cost_w numeric; v_cost_p numeric;
  v_expected numeric;
BEGIN
  SELECT * INTO t FROM t979;
  SELECT id INTO v_driver FROM public.drivers WHERE user_id = t.driver_user_id;

  -- The feature ships off. Assert that before anything turns it on, so a default
  -- that moved would fail here rather than quietly make this file meaningless.
  ASSERT public.referral_free_delivery_enabled() IS NOT TRUE,
    '979: the referral waiver must still ship off';

  -- A 6% driver rate, set the way an owner sets it.
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', t.owner_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  PERFORM public.set_commission_rate('account', t.driver_user_id::text, 6);
  RESET ROLE;

  -- Reach the waiver: the kill-switch and the service-role-only arm, both flipped
  -- here deliberately, exactly as 941's own test does. The whole file rolls back.
  PERFORM set_config('role', 'service_role', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  UPDATE public.platform_settings SET referral_free_delivery_enabled = true WHERE id = 'default';
  UPDATE public.referral_waiver_arm SET armed = true, armed_at = now() WHERE id = 1;
  PERFORM set_config('role', 'authenticated', true);

  -- One referral whose invitee ordered inside their first month: the inviter is
  -- eligible for one free delivery this ISO week.
  INSERT INTO public.referrals(inviter_id, invitee_id, code, invited_at)
    VALUES (t.inviter_id, t.invitee_id, 'ZZ979A', now() - interval '2 days');
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_status, payment_method,
    subtotal, delivery_fee, total_amount, created_at)
    VALUES (gen_random_uuid(), t.invitee_id, t.merchant_id, 'pending', 'pending', 'cash',
      100, 20, 120, now() - interval '1 day');
  ASSERT public.referral_weekly_free_available(t.inviter_id),
    '979 fixture: the inviter must be eligible before the waived checkout';

  -- ── the waived checkout ───────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', t.inviter_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', t.inviter_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT public.create_order(t.merchant_id,
    jsonb_build_array(jsonb_build_object('product_id', t.product_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz979-waived', null,
    'Test Recipient', '+201012345678') INTO v_res;
  RESET ROLE;
  ASSERT (v_res->>'ok')::boolean, '979: the waived checkout must succeed: ' || v_res::text;
  ASSERT (v_res->>'delivery_fee')::numeric = 0, '979: the fee must still be waived';
  v_waived_oid := (v_res->>'order_id')::uuid;

  -- ── the plain checkout, same shop, same basket ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', t.plain_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', t.plain_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT public.create_order(t.merchant_id,
    jsonb_build_array(jsonb_build_object('product_id', t.product_id, 'quantity', 1)),
    'Test address', 30.0, 31.0, 'cash', null, null, 'zz979-plain', null,
    'Test Recipient', '+201012345678') INTO v_res;
  RESET ROLE;
  ASSERT (v_res->>'ok')::boolean, '979: the plain checkout must succeed: ' || v_res::text;
  ASSERT (v_res->>'delivery_fee')::numeric = 20, '979 fixture: the plain order pays the fee';
  v_plain_oid := (v_res->>'order_id')::uuid;

  -- ── what the order row remembers ──────────────────────────────────────
  SELECT delivery_fee, delivery_fee_waived INTO v_fee, v_waived_amt
    FROM public.orders WHERE id = v_waived_oid;
  ASSERT v_fee = 0, '979: a waived order stores delivery_fee 0';
  ASSERT v_waived_amt = 20, '979: a waived order must remember the fee it gave up, got ' || v_waived_amt;
  SELECT delivery_fee, delivery_fee_waived INTO v_fee, v_waived_amt
    FROM public.orders WHERE id = v_plain_oid;
  ASSERT v_fee = 20 AND v_waived_amt = 0, '979: a plain order records no waiver';

  -- ── settle both, the same captain, the same fee ───────────────────────
  UPDATE public.orders SET status = 'delivered', driver_id = v_driver
   WHERE id IN (v_waived_oid, v_plain_oid);
  PERFORM public._record_order_settlement(v_waived_oid);
  PERFORM public._record_order_settlement(v_plain_oid);

  SELECT amount INTO v_earn_w FROM public.driver_earnings WHERE order_id = v_waived_oid;
  SELECT amount INTO v_earn_p FROM public.driver_earnings WHERE order_id = v_plain_oid;
  v_expected := 20 - public.calculate_commission(20, 6);
  ASSERT v_earn_p = v_expected, '979 fixture: the plain earning must be 20 less 6%, got ' || v_earn_p;
  ASSERT v_earn_w = v_earn_p,
    '979: the captain must earn the same on a waived order, got ' || coalesce(v_earn_w::text, 'NULL')
    || ' against ' || v_earn_p;
  ASSERT v_earn_w > 0, '979: the captain must not work a waived delivery for nothing';

  SELECT commission_amount INTO v_comm_w FROM public.platform_commissions
   WHERE reference_type = 'order_driver' AND reference_id = v_waived_oid;
  SELECT commission_amount INTO v_comm_p FROM public.platform_commissions
   WHERE reference_type = 'order_driver' AND reference_id = v_plain_oid;
  ASSERT v_comm_w = v_comm_p,
    '979: the commission on the captain''s gross must be identical, got '
    || coalesce(v_comm_w::text, 'NULL') || ' against ' || v_comm_p;

  -- ── the platform's cost of the promotion ──────────────────────────────
  SELECT count(*), coalesce(sum(amount), 0) INTO v_n, v_cost_w
    FROM public.platform_promotion_costs
   WHERE order_id = v_waived_oid AND kind = 'referral_free_delivery';
  ASSERT v_n = 1 AND v_cost_w = 20,
    '979: one promotion cost row equal to the waived fee, got ' || v_n || ' rows and ' || v_cost_w;
  SELECT coalesce(sum(amount), 0) INTO v_cost_p
    FROM public.platform_promotion_costs WHERE order_id = v_plain_oid;
  ASSERT v_cost_p = 0, '979: a plain order costs the platform nothing in promotion';

  -- The platform's revenue on the waived order is the plain order's, minus
  -- exactly the fee: the commission is unchanged and the fee is booked as cost.
  ASSERT (v_comm_w - v_cost_w) = (v_comm_p - 20),
    '979: platform revenue on the waived order must be the plain order''s minus the fee, got '
    || (v_comm_w - v_cost_w) || ' against ' || (v_comm_p - 20);

  -- Re-settling is a no-op, so the cost line cannot double.
  PERFORM public._record_order_settlement(v_waived_oid);
  SELECT count(*) INTO v_n FROM public.platform_promotion_costs WHERE order_id = v_waived_oid;
  ASSERT v_n = 1, '979: settling twice must not book the cost twice, got ' || v_n;
END $$;
ROLLBACK;
