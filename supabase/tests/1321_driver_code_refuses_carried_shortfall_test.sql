-- 1321: the admin code cannot settle a carried shortfall.
--
-- THE FIXTURE IS THE POINT. Two obligations on the same captain, identical in every column that the
-- door reads except the one that matters: one carries a carried_at, one does not. If the refusal
-- were keyed on anything else - the absence of a code, the amount, the order - the control row
-- would move too and the assertions below would say so.
--
-- A REFUSAL LEAVES A TRACE. It writes one audit row naming the caller and the obligation, because
-- the captain not losing an attempt is not the whole requirement: an attempt on a carry should be
-- visible to the owner.
--
-- A refusal has to move NOTHING. The carry is asserted still open, with its code intact, its
-- attempt counter at zero and no lock armed, because the refusal sits before every counter in the
-- function. A refusal that costs the captain an attempt or consumes his code is a refusal that
-- charges him for the platform's mistake.
--
-- THE FIXTURE ALSO PROVES AUTHORITY. The function answers FORBIDDEN when the caller is not the
-- obligation's captain, and a test that only asserts ok = false cannot tell a guard refusal from a
-- FORBIDDEN. The fixture makes the function's own check first and raises when it fails, so a
-- broken fixture fails at the fixture instead of passing every refusal below for the wrong reason.
--
-- UNEXECUTED. Nothing in this file has been run.

BEGIN;

DO $$
DECLARE
  v_user uuid := gen_random_uuid();
  v_drv uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_mowner uuid := gen_random_uuid();
  v_o_carry uuid := gen_random_uuid();
  v_o_plain uuid := gen_random_uuid();
  v_carry uuid;
  v_plain uuid;
  v_res jsonb;
  v_row public.driver_obligations%ROWTYPE;
BEGIN
  INSERT INTO auth.users(id, email) VALUES (v_user, 'zz1321.captain@example.invalid'),
                                            (v_mowner, 'zz1321.merchant@example.invalid');
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1321cap', phone = '+20100039941', account_status = 'active' WHERE id = v_user;
  INSERT INTO public.drivers(id, user_id, full_name) VALUES (v_drv, v_user, 'zz1321 captain');
  -- The owner is a user that exists: merchants.owner_user_id is a foreign key to users(id)
  -- (000:572), so a random uuid here fails the insert and the test stops before any assertion.
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_merchant, 'zz1321-shop', v_mowner, 'cafe', 'active');

  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
                            subtotal, delivery_fee, total_amount)
  VALUES (v_o_carry, v_user, v_merchant, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115),
         (v_o_plain, v_user, v_merchant, v_drv, 'delivered', 'pending', 'cash', 100, 15, 115);

  -- the carry: the shape 1286 and 1289 write, with a code minted on it so that the ONLY thing
  -- standing between it and settlement is the carried_at marker.
  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to,
                                        due_at, carried_at, settlement_code)
  VALUES (v_drv, v_o_carry, v_merchant, 'goods', 40, 'merchant', now() + interval '24 hours', now(), '4242')
  RETURNING id INTO v_carry;

  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to,
                                        due_at, settlement_code)
  VALUES (v_drv, v_o_plain, v_merchant, 'goods', 100, 'merchant', now(), '1111')
  RETURNING id INTO v_plain;

  PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
  PERFORM set_config('role', 'authenticated', true);

  -- THE FIXTURE PROVES THE CAPTAIN IS THE CALLER BEFORE IT PROVES THE REFUSAL. The function answers
  -- FORBIDDEN when auth.uid() is not the obligation's captain, and an assertion that only asks
  -- whether ok is false cannot tell a guard refusal from a FORBIDDEN. This is the function's own
  -- test, made as the captain, so a fixture mistake fails here instead of passing below.
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.drivers d WHERE d.id = v_drv AND d.user_id = auth.uid()
  ) THEN
    RAISE EXCEPTION '1321 fixture: the session is not the obligation''s captain, so every refusal below would be a FORBIDDEN';
  END IF;

  -- ── the carry, with the right code ───────────────────────────────────────
  v_res := public.driver_confirm_settlement(v_carry, '4242');
  ASSERT coalesce((v_res->>'ok')::boolean, true) = false,
    format('the admin code must not settle a carried shortfall, it answered %s', v_res::text);
  ASSERT v_res->>'code' = 'CARRIED_SHORTFALL_NOT_PAYABLE_BY_CODE',
    format('the refusal must name itself, it answered %s', coalesce(v_res->>'code', '(no code)'));
  ASSERT (v_res->>'settled')::boolean IS FALSE,
    format('the refusal must not claim a settlement, it answered %s', v_res::text);

  -- THE STATE READS RUN AS THE OWNER. `driver_obligations` revokes SELECT from authenticated and
  -- grants a column list that omits carried_at (879:42), and audit_log is not readable by that role
  -- either, so a test that inspects the rows as the captain stops on a permission error before it
  -- reaches its own assertions. The calls under test are made as the captain; the inspection
  -- between them is made as the owner. No grant is widened here.
  PERFORM set_config('role', 'postgres', true);

  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_carry;
  ASSERT v_row.status = 'open',
    format('the carry is %s after the refusal: it must still be owed', v_row.status);
  ASSERT v_row.settlement_code = '4242',
    format('the refusal consumed the code: settlement_code is %s', coalesce(v_row.settlement_code, 'null'));
  ASSERT v_row.settlement_attempts = 0,
    format('the refusal charged the captain an attempt: settlement_attempts is %s', v_row.settlement_attempts);
  ASSERT v_row.settlement_locked_until IS NULL,
    'the refusal armed a lockout on a row it refused for its own reason';

  -- The trace: exactly one audit row, naming the right action, the right obligation and the caller.
  -- A refusal that logs nothing is invisible; one that logs twice looks like it happened twice.
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action = 'OBLIGATION_CARRY_NOT_PAYABLE_BY_CODE'
             AND resource = 'driver_obligation'
             AND resource_id = v_carry::text
             AND actor = v_user) = 1,
    format('the refusal left %s audit row(s) for the carry and the caller, expected exactly 1',
           (SELECT count(*) FROM public.audit_log
             WHERE action = 'OBLIGATION_CARRY_NOT_PAYABLE_BY_CODE'
               AND resource_id = v_carry::text));

  -- ── the control: a wrong code still behaves exactly as before ────────────
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.driver_confirm_settlement(v_plain, '0000');
  ASSERT v_res->>'code' = 'INVALID_CODE',
    format('a wrong code on an ordinary row must still answer INVALID_CODE, it answered %s', coalesce(v_res->>'code', '(none)'));
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_plain;
  ASSERT v_row.settlement_attempts = 1,
    format('the attempt counter must still move for an ordinary row, it is %s', v_row.settlement_attempts);

  -- ── the control: an ordinary row still settles ───────────────────────────
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.driver_confirm_settlement(v_plain, '1111');
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    format('an ordinary row must still settle with its code, it answered %s', v_res::text);
  PERFORM set_config('role', 'postgres', true);
  SELECT * INTO v_row FROM public.driver_obligations WHERE id = v_plain;
  ASSERT v_row.status = 'settled' AND v_row.settled_via = 'admin_code',
    format('the ordinary row is %s via %s', v_row.status, coalesce(v_row.settled_via, 'null'));
  ASSERT v_row.settled_amount = 100 AND v_row.settlement_code IS NULL,
    format('the ordinary settlement stamped settled_amount %s and left the code %s',
           coalesce(v_row.settled_amount::text, 'null'), coalesce(v_row.settlement_code, 'null'));
END
$$;

ROLLBACK;
