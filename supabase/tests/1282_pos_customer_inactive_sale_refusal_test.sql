-- Run after 1281. Fixtures rolled back.
--
-- ASSERT-only file: no plan(), no ok(). Every check is a plpgsql ASSERT, and plpgsql.check_asserts is
-- set below because ASSERT is a silent no-op when it is off - the file would pass green and prove
-- nothing. Same reasoning as 985's test, which is where this fixture's shape comes from.
--
-- WHAT THIS PROVES, and it is the ordering 1281 could not assert. A deferred sale against a customer
-- this shop can no longer charge is refused with CUSTOMER_INACTIVE; the refusal is cleared by
-- pos_customer_set_active (1281) rather than by a raw UPDATE; and the same sale then completes. So
-- the guard is a rule a shop can get out of, and the way out is the RPC.
--
-- WHICH BODY IS LIVE, measured rather than assumed: pos_create_sale is defined by 596, 690, 691, 692,
-- 693, 945, 985 and 1000, each a full CREATE OR REPLACE, so 1000's body is the one a sale runs. 985
-- carries the same guard, and its body is superseded before the chain ends. That is why both mutants
-- target the live body rather than one per migration: a mutant written against 985's body would be
-- replaced by 1000 before this file ran, and would prove nothing while looking like a red.
--
--   mutant A: supabase/mutants/1282_create_sale_without_customer_inactive_guard.sql - the whole IF
--             block deleted. The refusal assertion is what must go red.
--   mutant B: supabase/mutants/1282_create_sale_guard_ignores_is_active.sql - the block kept and the
--             `AND c.is_active` predicate removed, so the row is found and the refusal never fires.
--             This one proves the test is sensitive to the condition, not merely to the block.
--
-- STUB BOUNDARY: nothing is stubbed. This runs against the whole chain in CI. The fixture is 985's
-- shape: a real merchant through the signup trigger, a real cashier licence, an open shift, a priced
-- product with stock, and a customer of this shop.

BEGIN;

SET LOCAL plpgsql.check_asserts = on;

CREATE TEMP TABLE _t1282 ON COMMIT DROP AS SELECT gen_random_uuid() AS o1;
INSERT INTO auth.users(id, email, raw_user_meta_data)
SELECT o1, 'zz-test-1282-owner@example.invalid',
       '{"full_name":"zz-test-1282-owner","user_type":"merchant"}'::jsonb FROM _t1282;
UPDATE public.users u SET role = 'merchant', user_type = 'merchant', verification_status = 'approved'
  FROM auth.users a WHERE a.id = u.id AND a.email = 'zz-test-1282-owner@example.invalid';
UPDATE _t1282 SET o1 = (SELECT id FROM auth.users WHERE email = 'zz-test-1282-owner@example.invalid');

DO $t1282$
DECLARE
  o1 uuid := (SELECT o1 FROM _t1282);
  m1 uuid;
  c1 uuid;
  pid uuid;
  v_r jsonb;
  v_err text;
  v_sale jsonb;
  v_after jsonb;
BEGIN
  SELECT id INTO m1 FROM public.merchants WHERE owner_user_id = o1;
  ASSERT m1 IS NOT NULL, '1282: the merchant signup trigger did not create a store for the owner';

  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
  VALUES (m1, 'zz-1282-license', 'core_lifetime', 'active', NULL);
  INSERT INTO public.pos_shifts(merchant_id, opened_by, opening_float, client_op_id)
  VALUES (m1, o1, 100, gen_random_uuid());
  INSERT INTO public.pos_customers(merchant_id, name, phone, is_active)
  VALUES (m1, 'zz-1282 owes', '01000001282', true) RETURNING id INTO c1;
  INSERT INTO public.products(merchant_id, name, price, stock_quantity)
  VALUES (m1, 'zz-1282 p1', 10, 100) RETURNING id INTO pid;

  PERFORM set_config('request.jwt.claim.sub', o1::text, true);

  -- 1. the setter deactivates the customer, and that is the only way this file turns the flag off.
  v_r := public.pos_customer_set_active(m1, c1, false);
  ASSERT coalesce((v_r->>'ok')::boolean, false) AND (v_r->>'is_active')::boolean = false,
    '1282 setup: pos_customer_set_active did not deactivate the customer: ' || v_r::text;
  ASSERT (SELECT NOT is_active FROM public.pos_customers WHERE id = c1),
    '1282 setup: the setter answered ok but the column still reads active';

  -- 2. the sale must be refused, and refused with the code the registry names.
  BEGIN
    PERFORM public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1)),
      0, 'deferred', 'zz-1282 owes', NULL, 'zz-1282-key-1', NULL, NULL, c1);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err = 'CUSTOMER_INACTIVE',
    '1282: a deferred sale to a deactivated customer was not refused with CUSTOMER_INACTIVE, got '
    || coalesce(v_err, 'no error');

  -- 3. the setter clears it, and the refusal goes with it.
  v_r := public.pos_customer_set_active(m1, c1, true);
  ASSERT coalesce((v_r->>'ok')::boolean, false) AND (v_r->>'is_active')::boolean = true,
    '1282: pos_customer_set_active did not reactivate the customer: ' || v_r::text;

  v_sale := public.pos_create_sale(m1, jsonb_build_array(jsonb_build_object('product_id', pid, 'qty', 1)),
    0, 'deferred', 'zz-1282 owes', NULL, 'zz-1282-key-2', NULL, NULL, c1);
  ASSERT coalesce((v_sale->>'ok')::boolean, false) OR (v_sale->>'id') IS NOT NULL,
    '1282: the same sale was still refused after the setter cleared the flag: ' || v_sale::text;

  -- 4. and the state is what it says it is: the customer is active again, so this is not a test that
  --    passes because the sale never reaches the guard.
  SELECT jsonb_build_object('is_active', is_active) INTO v_after
    FROM public.pos_customers WHERE id = c1;
  ASSERT (v_after->>'is_active')::boolean,
    '1282: the customer is not active after the round trip, so step 3 proved nothing about the guard';
END
$t1282$;

ROLLBACK;
