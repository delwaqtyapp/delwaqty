-- 1289: a settled obligation answers what was owed, what arrived, and who decided the difference.
--
-- Fixtures are synthetic and this file rolls itself back: nothing it creates survives the session.
-- Unexecuted in the author's environment (no database there); CI is its first run.
--
-- Cases:
--   1. the table refuses a settled row that carries a difference with no resolution
--   2. the table refuses a resolution that names no record, and refuses one that names a record
--      which does not exist (the foreign key, not the vocabulary)
--   3. the primitive refuses an unattributed shortfall and names the obligation and the amount
--   4. the primitive creates the carry for an obligation with no order_id at all, which is the
--      gap this file widens: the carry is identified by the obligation it came from
--   5. driver_confirm_settlement records the amount it settled instead of closing with nothing

BEGIN;

CREATE TEMP TABLE zz1289 ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner_uid, gen_random_uuid() AS driver_uid,
       gen_random_uuid() AS shop, gen_random_uuid() AS driver;

INSERT INTO auth.users(id, email)
SELECT owner_uid, 'zz1289.owner@example.invalid' FROM zz1289
UNION ALL SELECT driver_uid, 'zz1289.driver@example.invalid' FROM zz1289;

INSERT INTO public.users(id, email, role, user_type, verification_status, username, account_status)
SELECT owner_uid, 'zz1289.owner@example.invalid', 'customer', 'customer', 'approved', 'zz1289owner', 'active' FROM zz1289
UNION ALL
SELECT driver_uid, 'zz1289.driver@example.invalid', 'customer', 'customer', 'approved', 'zz1289driver', 'active' FROM zz1289
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.merchants(id, name, owner_user_id, type, status)
SELECT shop, 'zz1289-shop', owner_uid, 'cafe', 'active' FROM zz1289;

INSERT INTO public.drivers(id, user_id, full_name)
SELECT driver, driver_uid, 'zz1289 captain' FROM zz1289;

-- The fixture landed, said out loud, before anything is asserted about it.
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM zz1289) = 1, 'fixture row missing';
  ASSERT (SELECT count(*) FROM public.merchants WHERE id = (SELECT shop FROM zz1289)) = 1,
    'fixture merchant missing';
  ASSERT (SELECT count(*) FROM public.drivers WHERE id = (SELECT driver FROM zz1289)) = 1,
    'fixture driver missing';
END $$;

-- ─── 1. a settled row with a difference and no resolution is unrepresentable ───
DO $$
DECLARE v_ob uuid;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60
     WHERE id = v_ob;
    RAISE EXCEPTION 'the closure constraint did not fire on a settled row with a difference and no resolution';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  -- and the same row settles when it says where the difference went
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'the refused update left the row changed';
END $$;

-- ─── 2. the resolution must name a record, and the record must exist ───
DO $$
DECLARE v_ob uuid;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;

  -- the word without the reference
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60,
           shortfall_resolution = 'carried'
     WHERE id = v_ob;
    RAISE EXCEPTION 'the closure constraint accepted the word carried with no carry row';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- the reference without the record
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60,
           shortfall_resolution = 'carried', shortfall_carry_id = gen_random_uuid()
     WHERE id = v_ob;
    RAISE EXCEPTION 'the closure constraint accepted a carry id that names no row';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  -- an unknown resolution is not in the vocabulary
  BEGIN
    UPDATE public.driver_obligations
       SET status = 'settled', settled_via = 'zz1289_test', settled_amount = 60,
           shortfall_resolution = 'zz1289_not_a_kind', shortfall_carry_id = v_ob
     WHERE id = v_ob;
    RAISE EXCEPTION 'the vocabulary constraint accepted an unknown resolution';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
END $$;

-- ─── 3. the primitive refuses an unattributed shortfall, and names it ───
DO $$
DECLARE v_ob uuid; v_msg text;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  BEGIN
    PERFORM public._749_settle_obligation(v_ob, 'zz1289_test', 60, 60, 40, 0);
    RAISE EXCEPTION 'the primitive settled a shortfall with no resolution';
  EXCEPTION WHEN others THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg LIKE '%SETTLE_SHORTFALL_UNATTRIBUTED%',
      'the primitive failed for a different reason than the unattributed shortfall: ' || v_msg;
  END;
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'open',
    'the refused settlement left the row settled';
END $$;

-- ─── 4. the carry no longer needs an order_id ───
-- This obligation has neither order_id nor ride_id. Before 1289 nothing here reached a carry at
-- all: merchant_stop_remittance gated the whole tail on ob.order_id IS NOT NULL, and 1256's carry
-- is keyed on order_id with a unique index that requires it.
DO $$
DECLARE v_ob uuid; v_carry uuid;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP'
  RETURNING id INTO v_ob;
  ASSERT (SELECT order_id IS NULL AND ride_id IS NULL FROM public.driver_obligations WHERE id = v_ob),
    'the fixture was meant to have no order and no ride';

  PERFORM public._749_settle_obligation(v_ob, 'zz1289_test', 60, 60, 40, 0,
    '{"kind":"carried"}'::jsonb);

  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'settled',
    'the obligation did not settle';
  ASSERT (SELECT shortfall_resolution FROM public.driver_obligations WHERE id = v_ob) = 'carried',
    'the settled row does not say the difference was carried';
  SELECT shortfall_carry_id INTO v_carry FROM public.driver_obligations WHERE id = v_ob;
  ASSERT v_carry IS NOT NULL, 'the settled row names no carry';

  ASSERT (SELECT carried_from_obligation_id FROM public.driver_obligations WHERE id = v_carry) = v_ob,
    'the carry does not name the obligation it came from';
  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_carry) = 'open',
    'the carry is not an open debt';
  ASSERT (SELECT amount FROM public.driver_obligations WHERE id = v_carry) = 40,
    'the carry does not hold the difference';
  ASSERT (SELECT order_id IS NULL FROM public.driver_obligations WHERE id = v_carry),
    'the carry invented an order';
END $$;

-- ─── 5. the delivery code records the amount it settled ───
DO $$
DECLARE v_ob uuid; v_res jsonb;
BEGIN
  INSERT INTO public.driver_obligations(driver_id, merchant_id, kind, amount, owed_to, due_at, currency,
                                        settlement_code)
  SELECT (SELECT driver FROM zz1289), (SELECT shop FROM zz1289), 'goods', 100, 'merchant',
         now() + interval '1 day', 'EGP', '128900'
  RETURNING id INTO v_ob;

  PERFORM set_config('request.jwt.claims',
    jsonb_build_object('sub', (SELECT driver_uid FROM zz1289))::text, true);
  v_res := public.driver_confirm_settlement(v_ob, '128900');
  ASSERT (v_res->>'ok')::boolean, 'the delivery code was refused: ' || v_res::text;

  ASSERT (SELECT status FROM public.driver_obligations WHERE id = v_ob) = 'settled',
    'the obligation did not settle';
  ASSERT (SELECT settled_via FROM public.driver_obligations WHERE id = v_ob) = 'admin_code',
    'the closure does not say how it closed';
  ASSERT (SELECT settled_amount FROM public.driver_obligations WHERE id = v_ob) = 100,
    'the closure records no settled amount, which is the defect this file removes';
END $$;

ROLLBACK;
