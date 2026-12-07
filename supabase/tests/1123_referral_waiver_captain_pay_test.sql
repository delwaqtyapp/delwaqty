-- 1123 (renumbered off 979 at merge time): a waived referral delivery pays the
-- captain exactly what an unwaived one does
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
-- drivers.verification_status allows pending, verified and rejected (baseline CHECK); 'approved' belongs to users.
INSERT INTO public.drivers(user_id, full_name, is_active, is_verified, verification_status)
  SELECT driver_user_id, 'zz979 driver', true, true, 'verified' FROM t979;

DO $$
DECLARE
  t record; v_driver uuid; v_res jsonb; v_n int;
  v_waived_oid uuid; v_plain_oid uuid;
  v_fee numeric; v_waived_amt numeric;
  v_earn_w numeric; v_earn_p numeric;
  v_comm_w numeric; v_comm_p numeric;
  v_cost_w numeric; v_cost_p numeric;
  v_expected numeric; v_total numeric;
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
  -- Back to the fixture role: the referrals and orders inserts below run against
  -- tables with RLS on and no INSERT policy, so as `authenticated` they would be
  -- refused before the test reached a checkout. The role is switched to the caller
  -- only around the create_order calls, which is where the caller identity matters.
  PERFORM set_config('role', 'none', true);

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
    'Test address', 30.045, 31.236, 'cash', null, null, 'zz979-waived', null,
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
    'Test address', 30.045, 31.236, 'cash', null, null, 'zz979-plain', null,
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
  -- cash_collected_at is set, because 708 makes _record_order_settlement return
  -- without writing anything for a cash order whose cash has not been collected.
  -- Leaving it NULL here would make every assertion below pass against rows that
  -- were never written.
  UPDATE public.orders SET status = 'delivered', driver_id = v_driver, cash_collected_at = now()
   WHERE id IN (v_waived_oid, v_plain_oid);
  PERFORM public._record_order_settlement(v_waived_oid);
  PERFORM public._record_order_settlement(v_plain_oid);

  SELECT amount INTO v_earn_w FROM public.driver_earnings WHERE order_id = v_waived_oid;
  SELECT amount INTO v_earn_p FROM public.driver_earnings WHERE order_id = v_plain_oid;
  v_expected := 20 - public.calculate_commission(20, 6);
  -- The two earnings rows are deliberately different in FORM and identical in
  -- what the captain takes home. On a plain cash order the row is GROSS and the
  -- commission is collected at the remittance scan; on a waived order there is no
  -- cash to scan, so the commission is taken in the row and the row is NET. What
  -- must match is the captain's net: earned minus commission charged.
  ASSERT v_earn_p = 20, '979 fixture: a plain cash order records the gross fee, got ' || v_earn_p;
  ASSERT v_earn_w = v_expected,
    '979: the captain''s net on a waived order must be the fee less 6%, got ' || coalesce(v_earn_w::text, 'NULL')
    || ' against ' || v_expected;
  ASSERT v_earn_w > 0, '979: the captain must not work a waived delivery for nothing';

  -- And he must be able to reach it. _driver_withdrawable_balance excludes the
  -- cash a captain is holding, and a waived order's row still says 'cash' even
  -- though he collected nothing. Before 979 that exclusion swallowed the whole
  -- earning: he was paid on paper and could not withdraw a pound. The plain
  -- order contributes nothing here, because its fee really is in his hand.
  ASSERT public._driver_withdrawable_balance(v_driver) = v_expected,
    '979: the captain must be able to withdraw the waived earning, got '
    || public._driver_withdrawable_balance(v_driver) || ' against ' || v_expected;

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

  -- ── delivery_price_accept on a waived order: stored row, audit row and response agree ──
  -- The order is put back to a pending state with a proposed price of 30 (the shop's
  -- fee is 20, so there is no surcharge and the agreed fee is 30). The assigned captain
  -- is orders.driver_id, which delivery_price_accept falls back to when no ride exists.
  UPDATE public.orders
     SET status = 'pending', delivery_price_status = 'proposed', delivery_price_proposed = 30
   WHERE id = v_waived_oid;
  PERFORM set_config('request.jwt.claim.sub', t.driver_user_id::text, true);
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', t.driver_user_id, 'role', 'authenticated')::text, true);
  SET LOCAL ROLE authenticated;
  SELECT public.delivery_price_accept(v_waived_oid) INTO v_res;
  RESET ROLE;
  ASSERT (v_res->>'ok')::boolean, '979 accept: the agreement must succeed: ' || v_res::text;
  SELECT delivery_fee, delivery_fee_waived, total_amount INTO v_fee, v_waived_amt, v_total
    FROM public.orders WHERE id = v_waived_oid;
  ASSERT v_fee = 0 AND v_waived_amt = 30 AND v_total = 100,
    '979 accept: stored row must be fee 0, waived 30, total 100, got '
    || v_fee || ', ' || v_waived_amt || ', ' || v_total;
  ASSERT (v_res->>'delivery_fee')::numeric = v_fee AND (v_res->>'total_amount')::numeric = v_total,
    '979 accept: the response must say what the row stores, got ' || v_res::text;
  ASSERT EXISTS (SELECT 1 FROM public.activity_logs
                  WHERE action = 'DELIVERY_PRICE_AGREED' AND resource_id = v_waived_oid::text
                    AND (details->>'delivery_fee')::numeric = v_fee
                    AND (details->>'total_amount')::numeric = v_total),
    '979 accept: the audit row must say what the row stores';
END $$;
ROLLBACK;
