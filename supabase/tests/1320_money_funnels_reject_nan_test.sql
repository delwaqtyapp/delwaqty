-- 1320: the three wallet funnels refuse a value that is not a finite number.
--
-- A BALANCE IS NOT A PLACE TO DISCOVER THAT AN AMOUNT WAS NEVER A NUMBER.
--
-- Each funnel is asked for four things and must answer all four the same way: NaN is refused,
-- Infinity is refused, the ordinary amount it exists for still goes through, and, for the two
-- signed posts, a negative amount still posts, because a debit is not a defect.
--
-- The two predicate forms are tested separately on purpose. A single test that only proved "NaN is
-- refused" would pass with the `> 0` form on all three, which would refuse every debit; and it
-- would pass with the abs form on the credit, which would let a negative credit through. The
-- assertions below fail for either of those mistakes.
--
-- WHAT HAS AND HAS NOT HAPPENED TO THIS FILE. Two claims, and both are true at
-- once. It HAS been run: the pgTAP job runs every .sql file under supabase/tests
-- because it exists, so this file ran in the job named "pgTAP RLS negative tests",
-- against a database the migration chain built, at the head it ships on. It has
-- NOT been run against production, and nothing in this file has touched a database
-- outside a CI run. The line that used to stand here said "UNEXECUTED. Nothing in
-- this file has been run", which was true when it was written and stopped being
-- true at the first green run: a sentence about the state of the work is only true
-- at the moment it is written, and every head after that is a chance for it to be
-- false.
BEGIN;

DO $$
DECLARE
  v_user uuid := gen_random_uuid();
  v_drv_user uuid := gen_random_uuid();
  v_m_user uuid := gen_random_uuid();
  v_drv uuid := gen_random_uuid();
  v_merchant uuid := gen_random_uuid();
  v_res jsonb;
  v_num numeric;
  v_raised boolean;
  v_msg text;
  v_balance numeric;
BEGIN
  INSERT INTO auth.users(id, email)
  SELECT x, e FROM unnest(
    ARRAY[v_user, v_drv_user, v_m_user],
    ARRAY['zz1320.user@example.invalid', 'zz1320.driver@example.invalid',
          'zz1320.merchant@example.invalid']) AS t(x, e);

  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1320user', phone = '+20100039931', account_status = 'active' WHERE id = v_user;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1320drv', phone = '+20100039932', account_status = 'active' WHERE id = v_drv_user;
  UPDATE public.users SET user_type = 'customer', verification_status = 'approved',
         username = 'zz1320shop', phone = '+20100039933', account_status = 'active' WHERE id = v_m_user;

  INSERT INTO public.drivers(id, user_id, full_name) VALUES (v_drv, v_drv_user, 'zz1320 captain');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status)
  VALUES (v_merchant, 'zz1320-shop', v_m_user, 'cafe', 'active');

  -- ── _wallet_credit: money in, so the strict form ──────────────────────────
  -- The kind is 'adjust' because 851:117 pins driver_commission_ledger.kind to
  -- topup/commission/commission_reversal/adjust/trip_start_no_scan_penalty, and the merchant ledger
  -- has its own list in the same place. An invented kind does not test the guard: it fails the
  -- ledger's own CHECK first, and an assertion that only asks "was something raised" cannot tell
  -- the two apart.
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);

  v_res := public._wallet_credit(v_user, 'NaN'::numeric, '1320 NaN', 'test_1320', NULL);
  ASSERT coalesce((v_res->>'ok')::boolean, true) = false,
    format('_wallet_credit must refuse NaN, it answered %s', v_res::text);
  ASSERT v_res->>'code' = 'INVALID_AMOUNT',
    format('_wallet_credit must refuse NaN as INVALID_AMOUNT, it answered %s', v_res->>'code');

  v_res := public._wallet_credit(v_user, 'Infinity'::numeric, '1320 Infinity', 'test_1320', NULL);
  ASSERT coalesce((v_res->>'ok')::boolean, true) = false,
    format('_wallet_credit must refuse Infinity, it answered %s', v_res::text);

  v_res := public._wallet_credit(v_user, -5, '1320 negative', 'test_1320', NULL);
  ASSERT coalesce((v_res->>'ok')::boolean, true) = false,
    'a credit is money in: a negative amount must still be refused, or the strict form was replaced by the abs form';

  -- 1166 refuses a credit that cannot name its reference before it looks at anything else, so the
  -- positive case has to carry a real reference_id. Without it the call answers REFERENCE_REQUIRED
  -- and this assertion fails for a reason that has nothing to do with the guard.
  v_res := public._wallet_credit(v_user, 10, '1320 ordinary', 'test_1320', gen_random_uuid());
  ASSERT coalesce((v_res->>'ok')::boolean, false),
    format('_wallet_credit must still credit 10, it answered %s', v_res::text);

  -- ── _dwallet_post: signed, so the abs form ───────────────────────────────
  v_raised := false;
  BEGIN
    v_num := public._dwallet_post(v_drv, 'adjust', 'NaN'::numeric, NULL, '1320 NaN', NULL);
  EXCEPTION WHEN others THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  ASSERT v_raised, '_dwallet_post must refuse NaN by raising, not by returning NULL: a silent no-op lets the caller believe the money moved';
  ASSERT position('finite number' in coalesce(v_msg, '')) > 0,
    format('_dwallet_post must say why it refused, it said %s', coalesce(v_msg, '(no message)'));

  v_num := public._dwallet_post(v_drv, 'adjust', -5, NULL, '1320 debit', NULL);
  ASSERT v_num = -5,
    format('_dwallet_post must still post a debit of 5, it returned %s', coalesce(v_num::text, 'null'));

  v_num := public._dwallet_post(v_drv, 'adjust', 3, NULL, '1320 credit', NULL);
  ASSERT v_num = -2,
    format('_dwallet_post must add a credit to the balance it holds, it returned %s', coalesce(v_num::text, 'null'));

  -- ── _mwallet_post: signed, same form, its own ledger ─────────────────────
  v_raised := false; v_msg := NULL;
  BEGIN
    v_num := public._mwallet_post(v_merchant, 'adjust', 'NaN'::numeric, NULL, '1320 NaN', NULL);
  EXCEPTION WHEN others THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  ASSERT v_raised, '_mwallet_post must refuse NaN by raising';
  ASSERT position('finite number' in coalesce(v_msg, '')) > 0,
    format('_mwallet_post must refuse NaN at its own guard, not by failing something else: it said %s', coalesce(v_msg, '(no message)'));

  v_num := public._mwallet_post(v_merchant, 'adjust', -5, NULL, '1320 debit', NULL);
  ASSERT v_num = -5,
    format('_mwallet_post must still post a debit of 5, it returned %s', coalesce(v_num::text, 'null'));

  v_raised := false; v_msg := NULL;
  BEGIN
    v_num := public._mwallet_post(v_merchant, 'adjust', 'Infinity'::numeric, NULL, '1320 Infinity', NULL);
  EXCEPTION WHEN others THEN
    v_raised := true; v_msg := SQLERRM;
  END;
  ASSERT v_raised, '_mwallet_post must refuse Infinity';
  ASSERT position('finite number' in coalesce(v_msg, '')) > 0,
    format('_mwallet_post must refuse Infinity at its own guard: it said %s', coalesce(v_msg, '(no message)'));
END
$$;

ROLLBACK;
