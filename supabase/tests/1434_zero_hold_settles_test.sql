-- 1434_zero_hold_settles_test.sql
--
-- ONE PROPERTY, THE ONE THE DEFECT WAS ABOUT: an order carrying a zero-amount insurance hold settles.
--
-- 1262's own test proves the mechanism - the release does not raise, the repair flips zero rows and only
-- those. It does not prove the outcome, and the outcome is what was broken: _driver_insurance_release
-- writes -r.amount into driver_insurance_ledger, CHECK (amount <> 0) at 749:1248 refuses -0.00 with
-- 23514, and that exception aborts whatever settlement called the release. The obligation stayed open,
-- the merchant was never credited, and the captain saw a 500 naming a constraint.
--
-- This walks the guarantee payout (admin_settle_from_insurance, 749:2382's release call) over a captain
-- whose order carries a reservation held at 0.00, and asserts the settlement completes and the hold is
-- discharged. Every fixture row is asserted to exist before anything acts on it: a fixture that inserted
-- nothing would otherwise measure an empty table and pass.
--
-- FIRST EXECUTION IS CI's pgTAP JOB. This file was written on 2026-12-27 in an environment with no
-- database, so no run of it existed before the pull request. A red here is one of two things: the
-- fixture did not build what it says it built (the ASSERTs and the plan say which), or the settlement
-- still does not complete (assertion 6 onward).
-- Agent: money-chain

BEGIN;
SELECT plan(9);

-- ── fixture ───────────────────────────────────────────────────────────────
DO $$
DECLARE
  v_owner      uuid := gen_random_uuid();
  v_shop_owner uuid := gen_random_uuid();
  v_drv_user   uuid := gen_random_uuid();
  v_shop       uuid := gen_random_uuid();
  v_drv        uuid := gen_random_uuid();
  v_ord        uuid := gen_random_uuid();
  v_ob         uuid;
  v_res        jsonb;
BEGIN
  INSERT INTO auth.users(id, email)
  SELECT v_owner, 'zz1434.owner@example.invalid'
  UNION ALL SELECT v_shop_owner, 'zz1434.shop@example.invalid'
  UNION ALL SELECT v_drv_user, 'zz1434.driver@example.invalid';

  UPDATE public.users SET role = 'owner', full_name = 'Fixture Owner', phone = '+20100031934',
         account_status = 'active' WHERE id = v_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1434shop', account_status = 'active' WHERE id = v_shop_owner;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1434drv', account_status = 'active' WHERE id = v_drv_user;

  ASSERT public._is_owner_uid(v_owner),
    'fixture: the payout owner is not an owner, so the payout would refuse with FORBIDDEN and measure the refusal instead of the settlement';

  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_shop, 'zz1434-shop', v_shop_owner, 'cafe', 'active');
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_drv, v_drv_user, 'zz1434 zero-hold captain');

  -- NO FREE COVER, deliberately. A captain with balance to spare lets _driver_insurance_consume take the
  -- zero row before the release sees it, the release returns false at NOT FOUND, and the -0.00 insert that
  -- trips CHECK (amount <> 0) is never reached - which is how the first version of this file passed on the
  -- body it exists to reject. Balance 200 fully reserved by another order is the production shape the
  -- header describes: the captain has nothing available, the hold is zero, and the release is what runs.
  INSERT INTO public.driver_insurance_accounts(driver_id, balance, reserved)
  VALUES (v_drv, 200, 200)
  ON CONFLICT (driver_id) DO UPDATE SET balance = 200, reserved = 200;
  INSERT INTO public.driver_insurance_reservations(driver_id, order_id, amount, status)
  VALUES (v_drv, gen_random_uuid(), 200, 'held');

  INSERT INTO public.orders(id, user_id, merchant_id, driver_id, status, payment_status, payment_method,
                            subtotal, delivery_fee, total_amount)
  VALUES (v_ord, v_owner, v_shop, v_drv, 'delivered', 'pending', 'cash', 200, 15, 215);

  INSERT INTO public.driver_obligations(driver_id, order_id, merchant_id, kind, amount, owed_to, due_at)
  VALUES (v_drv, v_ord, v_shop, 'goods', 200, 'merchant', now() - interval '3 hours')
  RETURNING id INTO v_ob;

  -- THE DEFECT'S ROW: a reservation held at zero, exactly what 749:1467-1469 left behind.
  INSERT INTO public.driver_insurance_reservations(driver_id, order_id, amount, status)
  VALUES (v_drv, v_ord, 0, 'held');

  PERFORM set_config('zz1434.ord', v_ord::text, true);
  PERFORM set_config('zz1434.ob', v_ob::text, true);
  PERFORM set_config('zz1434.drv', v_drv::text, true);
  PERFORM set_config('zz1434.owner', v_owner::text, true);

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.owner_set_insurance_enabled(true, '1434 fixture: switch on so the payout runs');
  PERFORM set_config('role', 'postgres', true);
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    'fixture: the owner could not open the insurance switch, got ' || v_res::text;
END $$;

-- The fixture is what it says it is, or nothing below measures anything.
SELECT is((SELECT status FROM public.driver_obligations WHERE id = current_setting('zz1434.ob')::uuid),
          'open', 'fixture: the obligation landed open');
SELECT is((SELECT amount FROM public.driver_insurance_reservations
            WHERE order_id = current_setting('zz1434.ord')::uuid), 0::numeric,
          'fixture: the reservation is held at zero');
SELECT is((SELECT status FROM public.driver_insurance_reservations
            WHERE order_id = current_setting('zz1434.ord')::uuid), 'held',
          'fixture: the zero reservation is in status held, which is the state the defect left');
SELECT is((SELECT balance - reserved FROM public.driver_insurance_accounts
            WHERE driver_id = current_setting('zz1434.drv')::uuid), 0::numeric,
          'fixture: the captain has NO free cover, so the payout cannot consume the zero row before the release sees it');

-- ── the settlement ────────────────────────────────────────────────────────
-- Caught rather than left to abort the file, so a red names the reason instead of stopping at 23514.
CREATE TEMP TABLE zz1434_call (res jsonb, err text) ON COMMIT DROP;
DO $$
DECLARE v_res jsonb;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', current_setting('zz1434.owner'), true);
  PERFORM set_config('role', 'authenticated', true);
  v_res := public.admin_settle_from_insurance(current_setting('zz1434.ob')::uuid,
                                              '1434: an order with a zero-amount hold must settle');
  PERFORM set_config('role', 'postgres', true);
  INSERT INTO zz1434_call(res) VALUES (v_res);
EXCEPTION WHEN others THEN
  PERFORM set_config('role', 'postgres', true);
  INSERT INTO zz1434_call(res, err) VALUES (NULL, SQLERRM);
END $$;

SELECT is((SELECT err FROM zz1434_call), NULL::text,
          'the settlement did not raise: a zero-amount hold no longer aborts the transaction it runs inside');
SELECT is((SELECT res->>'ok' FROM zz1434_call), 'true',
          'the settlement returned ok');
SELECT isnt((SELECT status FROM public.driver_insurance_reservations
              WHERE order_id = current_setting('zz1434.ord')::uuid), 'held',
          'the zero-amount hold is discharged, not left held under a settled order');
SELECT is((SELECT count(*)::integer FROM public.driver_insurance_ledger
            WHERE order_id = current_setting('zz1434.ord')::uuid AND amount = 0), 0,
          'no zero-amount row reached the ledger, which is the write CHECK (amount <> 0) refuses');
SELECT is((SELECT settled_via FROM public.driver_obligations WHERE id = current_setting('zz1434.ob')::uuid),
          'insurance_guarantee',
          'the obligation settled through the guarantee, so the order is not stranded open');

SELECT * FROM finish();
ROLLBACK;
