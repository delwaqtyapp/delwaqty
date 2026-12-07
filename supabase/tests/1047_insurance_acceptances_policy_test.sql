-- 1047 regression: reading order_insurance_acceptances as a plain customer
--
-- The defect this pins: 853:460-463's policy reads public.merchants.owner_user_id with
-- the invoking role's privileges, and 556:352/357 left authenticated with the id column
-- only. So the policy raises "permission denied for table merchants" for every
-- authenticated non-merchant, instead of returning no rows - on a table with zero rows
-- as much as on a full one, because the column privilege is checked at plan time.
--
-- WHEN THIS IS RED AND WHEN IT IS GREEN
--   - red on master: assertion 1 raises 42501 at the customer's SELECT. That is the
--     defect, and it is why assertion 6 exists - it recreates the old predicate under a
--     probe name and shows the same raise, so a green in 1 cannot come from the query
--     simply not evaluating the policy.
--   - green once 1047_order_insurance_acceptances_read_owns_helper.sql has applied.
--
-- Assertions 2 and 3 are the other half: a policy test that only proves the denial is
-- half a test, and this one must not close the door on the merchant or the captain.
--
-- Transactional: every write rolls back, including the policy DDL.

BEGIN;

DO $fx$
DECLARE
  v_owner       uuid := gen_random_uuid();
  v_driver_user uuid := gen_random_uuid();
  v_customer    uuid := gen_random_uuid();
  v_merchant    uuid := gen_random_uuid();
  v_driver      uuid := gen_random_uuid();
  v_order       uuid := gen_random_uuid();
BEGIN
  -- The three callers have to exist in auth.users: the policy compares auth.uid() with
  -- merchant and driver rows, and a claim naming a user that does not exist would make
  -- the assertions pass for the wrong reason.
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,       'zz-test-1047-owner@example.invalid'),
    (v_driver_user, 'zz-test-1047-driver@example.invalid'),
    (v_customer,    'zz-test-1047-customer@example.invalid')
  ON CONFLICT (id) DO NOTHING;

  -- handle_new_user pre-creates these as customers; force the fixture roles and create
  -- the rows if the trigger did not run.
  INSERT INTO public.users(id, email, full_name, role, user_type,
                           verification_status, account_status, status)
  VALUES
    (v_owner,       'zz-test-1047-owner@example.invalid',    'zz-1047-owner',    'customer', 'customer', 'approved', 'active', 'active'),
    (v_driver_user, 'zz-test-1047-driver@example.invalid',   'zz-1047-driver',   'customer', 'customer', 'approved', 'active', 'active'),
    (v_customer,    'zz-test-1047-customer@example.invalid', 'zz-1047-customer', 'customer', 'customer', 'approved', 'active', 'active')
  ON CONFLICT (id) DO UPDATE
    SET role = 'customer', user_type = 'customer', verification_status = 'approved',
        account_status = 'active', status = 'active';

  INSERT INTO public.merchants(id, owner_user_id, name, status)
  VALUES (v_merchant, v_owner, 'zz-test-1047', 'active');

  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES (v_driver, v_driver_user, 'zz-1047-driver');

  INSERT INTO public.order_insurance_acceptances(
    order_id, merchant_id, driver_id, goods_value, covered, shortfall, accepted_by)
  VALUES (v_order, v_merchant, v_driver, 100.00, 60.00, 40.00, v_owner);
END $fx$;

DO $t$
DECLARE
  v_owner       uuid;
  v_driver_user uuid;
  v_customer    uuid;
  v_merchant    uuid;
  v_driver      uuid;
  n             bigint;
  v_qual        text;
  v_raised      boolean := false;
  v_msg         text;
BEGIN
  SELECT owner_user_id INTO v_owner FROM public.merchants WHERE name = 'zz-test-1047';
  SELECT id INTO v_driver FROM public.drivers WHERE full_name = 'zz-1047-driver';
  SELECT user_id INTO v_driver_user FROM public.drivers WHERE id = v_driver;
  SELECT id INTO v_customer FROM public.users WHERE full_name = 'zz-1047-customer';
  v_merchant := (SELECT id FROM public.merchants WHERE name = 'zz-test-1047');

  -- 1. a plain authenticated customer gets no rows and, crucially, no error
  PERFORM set_config('request.jwt.claim.sub', v_customer::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.order_insurance_acceptances;
  ASSERT n = 0,
    '1047: a plain customer read ' || n || ' acceptance row(s), expected 0';

  -- 2. the merchant who owns the order still reads it
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.order_insurance_acceptances;
  ASSERT n = 1,
    '1047: the merchant owner read ' || n || ' acceptance row(s), expected 1';

  -- 3. and so does the captain the order was assigned to
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.sub', v_driver_user::text, true);
  PERFORM set_config('role', 'authenticated', true);
  SELECT count(*) INTO n FROM public.order_insurance_acceptances;
  ASSERT n = 1,
    '1047: the assigned captain read ' || n || ' acceptance row(s), expected 1';

  -- 4. the policy text itself: the helper is in, the merchants read is out
  PERFORM set_config('role', 'postgres', true);
  SELECT qual INTO v_qual FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'order_insurance_acceptances'
     AND policyname = 'order_insurance_acceptances_read';
  ASSERT v_qual LIKE '%_owns_merchant_row%',
    '1047: the policy does not call _owns_merchant_row: ' || coalesce(v_qual, 'no policy');
  ASSERT v_qual NOT LIKE '%public.merchants%',
    '1047: the policy still reads public.merchants: ' || coalesce(v_qual, 'no policy');

  -- 5. the preflight distinguishes the three states it has to: already fixed, missing,
  --    and the broken shape it exists to replace.
  BEGIN
    PERFORM public._order_insurance_acceptances_precheck_1047();
    ASSERT false, '1047: the preflight accepted a policy that already uses _owns_merchant_row';
  EXCEPTION WHEN raise_exception THEN
    ASSERT SQLERRM LIKE '1047: the policy already uses _owns_merchant_row%',
      '1047: the preflight refused for the wrong reason: ' || SQLERRM;
  END;

  DROP POLICY order_insurance_acceptances_read ON public.order_insurance_acceptances;
  BEGIN
    PERFORM public._order_insurance_acceptances_precheck_1047();
    ASSERT false, '1047: the preflight accepted a missing policy';
  EXCEPTION WHEN raise_exception THEN
    ASSERT SQLERRM LIKE '1047: order_insurance_acceptances_read is missing%',
      '1047: the preflight refused a missing policy for the wrong reason: ' || SQLERRM;
  END;

  CREATE POLICY order_insurance_acceptances_read ON public.order_insurance_acceptances
    FOR SELECT USING (
      EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = merchant_id AND m.owner_user_id = auth.uid())
      OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id AND d.user_id = auth.uid()));
  PERFORM public._order_insurance_acceptances_precheck_1047();  -- must not raise

  -- 6. and the shape it replaces really does raise for that customer, so assertion 1 is
  --    not passing because the policy happened not to be evaluated. The policy was put
  --    back to the old predicate at the end of assertion 5, so this measures exactly the
  --    text master runs rather than a stand-in.
  PERFORM set_config('request.jwt.claim.sub', v_customer::text, true);
  PERFORM set_config('role', 'authenticated', true);
  BEGIN
    SELECT count(*) INTO n FROM public.order_insurance_acceptances;
  EXCEPTION WHEN insufficient_privilege THEN
    v_raised := true;
    v_msg := SQLERRM;
  END;
  PERFORM set_config('role', 'postgres', true);
  ASSERT v_raised,
    '1047: the old inline merchants predicate did not raise for a plain customer, so assertion 1 proves nothing';
  ASSERT v_msg LIKE '%permission denied for table merchants%',
    '1047: the old predicate raised something other than the merchants denial: ' || coalesce(v_msg, 'nothing');

END $t$;

ROLLBACK;
