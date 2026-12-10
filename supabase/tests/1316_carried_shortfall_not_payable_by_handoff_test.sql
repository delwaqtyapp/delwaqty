-- 1316: a carried shortfall is not payable by confirm_handoff.
--
-- The invariant this file is the permanent test for: A DEBT IS SETTLED ONLY BY THE DOOR THAT
-- RECORDS MONEY RECEIVED. confirm_handoff records goods changing hands and holds no receipt
-- for money, so it must leave a carried shortfall open and owed.
--
-- THE SHAPE OF A CARRY, because the columns do not name it: 1256 does not flag a row, it
-- creates a SECOND driver_obligations row for the same order, kind 'goods' and status 'open',
-- while the original goods row stays settled. So a carry is "an order with two goods rows",
-- not "a row with a non-null shortfall". This fixture builds it the way production would: the
-- insurance switch off, a short-paid remittance scan as the captain, and the carry written by
-- the settlement primitive rather than by an insert.
--
-- RED BEFORE, GREEN AFTER. The same assertions, minus the payload line, were run against
-- 8ba8b78d768b0adb7cba18fc01545fdc0da39211 with the migration absent (run 48519803830) and
-- failed with: the carry row settled, settled_via handoff_confirmed, settled_amount 40.00,
-- shortfall 0, the call answering {"ok": true, "settled": true, "settled_amount": 40.00}, and
-- zero open obligations left on the order. The payload assertion is new in this file: its red
-- is that recorded answer, not a run of this exact line.
--
-- The control is not decoration. An ordinary order's handoff must still settle its 100 in full
-- with handoff_confirmed, or a fix has closed the door instead of the hole.
BEGIN;
DO $$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_drv_user uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();
  v_shop uuid := gen_random_uuid();
  v_drv uuid := gen_random_uuid();
  v_o_short uuid := gen_random_uuid();
  v_o_plain uuid := gen_random_uuid();
  v_ob_short uuid;
  v_ob_plain uuid;
  v_tok text;
  v_res jsonb;
  v_tap jsonb;
  v_row public.driver_obligations;
  v_carry public.driver_obligations;
  v_carry_id uuid;
  v_state text;
  n integer;
BEGIN
  -- ── fixture ───────────────────────────────────────────────────────────────
  INSERT INTO auth.users(id, email)
  SELECT x, e FROM unnest(
    ARRAY[v_owner, v_shop_owner, v_drv_user, v_cust],
    ARRAY['zz1316.owner@example.invalid', 'zz1316.shop@example.invalid',
          'zz1316.driver@example.invalid', 'zz1316.customer@example.invalid']) AS t(x, e);

  -- handle_new_user writes the public.users rows; a second insert would be a duplicate on the
  -- email key, so the fields this fixture needs are set and read back instead.
  UPDATE public.users SET role = 'owner', full_name = '1316 Owner',
         phone = '+20100039911', account_status = 'active' WHERE id = v_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1316shop', phone = '+20100039912', account_status = 'active'
   WHERE id = v_shop_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1316drv', phone = '+20100039913', account_status = 'active'
   WHERE id = v_drv_user;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1316cust', phone = '+20100039914', account_status = 'active'
   WHERE id = v_cust;

  IF NOT public._is_owner_uid(v_owner) THEN
    RAISE EXCEPTION '1316 fixture: the toggle user is not an owner, so owner_set_insurance_enabled would refuse it and this file would measure the wrong thing';
  END IF;

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zz1316-shop', v_shop_owner, 'cafe', 'active');
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zz1316 captain');

  IF (SELECT owner_user_id FROM public.merchants WHERE id = v_shop) IS DISTINCT FROM v_shop_owner THEN
    RAISE EXCEPTION '1316 fixture: the shop is not owned by the user that mints the remittance token';
  END IF;

  -- One cash order with one open goods obligation of 100 the captain owes the shop. Inserted as
  -- delivered: the delivery trigger fires on the transition, not on the insert, so the
  -- obligation is written here and the handoff row comes from it.
  --
  -- The control order is written only after the scan below, on purpose: the remittance QR path
  -- walks every open obligation of that captain at that merchant and settles them from the
  -- token amount, so a second open obligation present at scan time would be short-paid too and
  -- the control would be measuring the defect.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (v_o_short, v_cust, v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);

  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_o_short, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_ob_short;

  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id = v_o_short;
  IF n <> 1 THEN
    RAISE EXCEPTION '1316 fixture: the goods obligation created % handoff row(s), not 1, and the door this file tests reads that row', n;
  END IF;

  -- ── the real path that carries a difference: switch off, short-paid scan ──
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(false, '1316 fixture: switch off');
  PERFORM set_config('role', 'postgres', true);
  IF NOT coalesce((v_res->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1316 fixture: the owner could not close the insurance switch: %', v_res::text;
  END IF;

  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.merchant_create_remittance_token(60);
  PERFORM set_config('role', 'postgres', true);
  IF NOT coalesce((v_res->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1316 fixture: the merchant could not mint a token for 60: %', v_res::text;
  END IF;
  v_tok := v_res->>'token';

  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.captain_confirm_remittance_qr(v_tok);
  PERFORM set_config('role', 'postgres', true);
  IF NOT coalesce((v_res->>'ok')::boolean, false) THEN
    RAISE EXCEPTION '1316 fixture: the short-paid scan must complete, it is the door that creates the carry: %', v_res::text;
  END IF;

  -- The precondition, stated rather than assumed: a settled row of 60 that carried the other 40,
  -- the carry open at 40 on that order, and the handoff already confirmed on both sides.
  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob_short;
  IF v_row.status <> 'settled' OR v_row.settled_amount IS DISTINCT FROM 60
     OR v_row.shortfall_resolution IS DISTINCT FROM 'carried' OR v_row.shortfall_carry_id IS NULL THEN
    RAISE EXCEPTION '1316 fixture: the scan did not settle 60 and carry 40 (status %, settled_amount %, resolution %, carry %)',
      v_row.status, coalesce(v_row.settled_amount::text, 'null'),
      coalesce(v_row.shortfall_resolution, 'null'), coalesce(v_row.shortfall_carry_id::text, 'null');
  END IF;
  v_carry_id := v_row.shortfall_carry_id;

  SELECT * INTO v_carry FROM public.driver_obligations WHERE id = v_carry_id;
  IF v_carry.status <> 'open' OR v_carry.amount IS DISTINCT FROM 40
     OR v_carry.kind <> 'goods' OR v_carry.owed_to <> 'merchant'
     OR v_carry.order_id IS DISTINCT FROM v_o_short OR v_carry.carried_at IS NULL THEN
    RAISE EXCEPTION '1316 fixture: the carry is not the open 40 this order carries (status %, amount %, kind %, owed_to %, order %, carried_at %)',
      v_carry.status, coalesce(v_carry.amount::text, 'null'), v_carry.kind, v_carry.owed_to,
      coalesce(v_carry.order_id::text, 'null'), coalesce(v_carry.carried_at::text, 'null');
  END IF;

  SELECT state INTO v_state FROM public.direct_handoffs WHERE order_id = v_o_short;
  IF v_state IS DISTINCT FROM 'both_confirmed' THEN
    RAISE EXCEPTION '1316 fixture: the scan left the handoff in state %, and this door is only reached from both_confirmed', coalesce(v_state, 'null');
  END IF;

  -- The control order, written after the scan so the token never sees it.
  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status,
                            payment_method, subtotal, delivery_fee, total_amount)
  VALUES (v_o_plain, v_cust, v_shop, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_o_plain, v_shop, 'goods', 100, 'merchant', now() - interval '2 hours')
  RETURNING id INTO v_ob_plain;

  SELECT count(*) INTO n FROM public.direct_handoffs WHERE order_id = v_o_plain;
  IF n <> 1 THEN
    RAISE EXCEPTION '1316 fixture: the control order has % handoff row(s), not 1', n;
  END IF;

  -- ── the captain confirms the handoff on the order that carries a shortfall ──
  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_tap := public.confirm_handoff(v_o_short);
  PERFORM set_config('role', 'postgres', true);

  -- The row state first: a mutant that leaves the guard dead must fail HERE, on the money, not on
  -- the wording of the answer. The payload assertions come second, so a red names the defect
  -- rather than the sentence that describes it.
  SELECT * INTO v_carry FROM public.driver_obligations WHERE id = v_carry_id;
  ASSERT v_carry.status = 'open',
    '1316: the carried 40 is no longer owed after confirm_handoff: the carry row is '
      || v_carry.status || ', settled_via ' || coalesce(v_carry.settled_via, 'null')
      || ', settled_amount ' || coalesce(v_carry.settled_amount::text, 'null')
      || ', shortfall ' || coalesce(v_carry.shortfall::text, 'null');

  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id = v_o_short AND kind = 'goods' AND status = 'open';
  ASSERT n = 1,
    '1316: the order must still hold exactly one open goods obligation, the carried 40; it holds ' || n;

  SELECT count(*) INTO n FROM public.driver_obligations
   WHERE order_id = v_o_short AND kind = 'goods' AND status = 'open' AND amount = 40;
  ASSERT n = 1,
    '1316: the open obligation on the order must be the carried 40; ' || n || ' open row(s) hold 40';

  ASSERT coalesce((v_tap->>'ok')::boolean, false),
    '1316: confirming the handoff of an order that carries a shortfall must still answer ok, got ' || v_tap::text;
  ASSERT v_tap ? 'settled' AND (v_tap->>'settled')::boolean IS FALSE,
    '1316: the answer claims a settlement the call did not make, got ' || v_tap::text;
  ASSERT (v_tap->>'carried_shortfall_open')::numeric = 40,
    '1316: the answer must name the 40 still owed, got ' || v_tap::text;

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob_short;
  ASSERT v_row.status = 'settled' AND v_row.settled_amount = 60,
    '1316: the original settlement was rewritten: status ' || v_row.status
      || ', settled_amount ' || coalesce(v_row.settled_amount::text, 'null');

  -- ── the control: an ordinary handoff still settles in full ────────────────
  PERFORM set_config('request.jwt.claim.sub', v_shop_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.confirm_handoff(v_o_plain);
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', v_drv_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.confirm_handoff(v_o_plain);
  PERFORM set_config('role', 'postgres', true);

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_ob_plain;
  ASSERT v_row.status = 'settled' AND v_row.settled_via = 'handoff_confirmed'
     AND v_row.settled_amount = 100,
    '1316 control: an ordinary handoff must still settle its 100 in full; got status '
      || v_row.status || ', settled_via ' || coalesce(v_row.settled_via, 'null')
      || ', settled_amount ' || coalesce(v_row.settled_amount::text, 'null')
      || ', answer ' || v_res::text;

  RAISE NOTICE '1316 test: the carried shortfall stayed owed and the ordinary handoff still settled in full';
END $$;
ROLLBACK;
