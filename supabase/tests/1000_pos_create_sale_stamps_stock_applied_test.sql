-- Run after 1000. Fixtures rolled back.
--
-- 1000: a sale created by pos_create_sale records, on each line, the units that line actually took
-- off the shelf, as stock_applied. Before 1000 the line carried no such key, so every reader of the
-- field - _pos_void_core (442:405-411), 365, 983, 998, cashier_return_sale (984:455, 856:373) - fell
-- back to qty, which is an inference rather than a record.
--
-- Verifies:
--   A. a tracked line stamps stock_applied = its qty, because 234:40-45 took exactly that many
--      units off the shelf;
--   B. an untracked line (stock_quantity NULL) stamps 0, because nothing came off a shelf for it;
--   C. the sale moves the tracked shelf 10 -> 8 and leaves the untracked product NULL;
--   D. voiding restores the tracked shelf 10 -> 8 -> 10, off the stamp;
--   E. the void gives the untracked product no stock figure.
--
-- On the body 985 installs this file fails at A's first assertion: items->0->>'stock_applied' is
-- NULL, because the key is absent. That is the point of the file. Note what A alone would not catch:
-- the shelf number happens to be right before 1000 too, because the void's COALESCE falls back to
-- qty and the line is tracked - the defect is the missing record, not yet a wrong number.
--
-- What this does not prove: the one case the defect actually gets wrong, a product untracked when
-- the sale was made and carrying a stock figure when it is voided. That needs the tracking state
-- changed between the two calls, and it is not faked here.
--
-- Fixture shape follows 691 (auth user + public.users + merchant + product + commission rule +
-- active cashier license), because 945's license gate is on the same path.

BEGIN;
-- Assertions must be forced on, not inherited: with plpgsql.check_asserts off every ASSERT below is
-- a no-op and this file passes while proving nothing.
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  p_tracked uuid := gen_random_uuid();
  p_untracked uuid := gen_random_uuid();
  v_res jsonb;
  v_sale uuid;
  v_s0 numeric;
  v_s1 numeric;
  v_shelf int;
  v_untracked int;
BEGIN
  INSERT INTO auth.users(id,email) VALUES (own, 'zz-test-1000-owner@example.invalid');
  INSERT INTO public.users(id,email,role,account_status)
    VALUES (own, 'zz-test-1000-owner@example.invalid', 'merchant', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mer, own, 'zz-test-1000 shop', 'restaurant', 'active');
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_tracked, mer, 'zz-test-1000 tracked', 10, 10, true);
  -- NULL stock_quantity is the untracked product: nothing comes off a shelf for it
  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (p_untracked, mer, 'zz-test-1000 untracked', 10, NULL, true);
  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);
  -- 945's license gate: _cashier_entitlement_ok must be true or the sale refuses
  -- CASHIER_LICENSE_REQUIRED before any line is priced.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (mer, 'zz-test-1000-lic-' || left(mer::text, 8), 'trial', 'active', now() + interval '30 days');

  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);

  SELECT public.pos_create_sale(mer, jsonb_build_array(
           jsonb_build_object('product_id', p_tracked, 'qty', 2),
           jsonb_build_object('product_id', p_untracked, 'qty', 3)),
         0, 'cash', NULL, NULL, 'zz-test-1000-key') INTO v_res;
  ASSERT (v_res->>'ok')::boolean IS TRUE,
    format('1000: the sale was not created: %s', coalesce(v_res::text, 'null'));
  v_sale := (v_res->>'sale_id')::uuid;

  SELECT (s.items->0->>'stock_applied')::numeric, (s.items->1->>'stock_applied')::numeric
    INTO v_s0, v_s1
    FROM public.pos_sales s WHERE s.id = v_sale;

  -- A. the tracked line: the stamp is present at all, then that it equals what moved.
  ASSERT v_s0 IS NOT NULL,
    '1000 A: the tracked line carries no stock_applied. This is the assertion the 945 body fails: '
    'the key is absent from the line builder, so every reader is left inferring qty.';
  ASSERT v_s0 = 2,
    format('1000 A: the tracked line must stamp the 2 units that came off the shelf, got %s', v_s0);

  -- B. the untracked line: qty is 3 and nothing moved, so the stamp has to be 0, not 3.
  ASSERT v_s1 IS NOT NULL AND v_s1 = 0,
    format('1000 B: the untracked line (qty 3, no shelf) must stamp 0, got %s', v_s1);

  -- C. the sale moved the tracked shelf and did not give the untracked product a figure.
  -- The shelf is read as the database owner, not as the caller: public.products grants
  -- no SELECT to authenticated, and a GRANT added so a test can read a table would be
  -- changing the database to suit the test. The sale and the void below still run as
  -- authenticated, which is the caller whose behaviour is under test.
  PERFORM set_config('role','none',true);
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p_tracked;
  SELECT stock_quantity INTO v_untracked FROM public.products WHERE id = p_untracked;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_shelf = 8,
    format('1000 C: the sale must take 2 off a shelf of 10, got %s', coalesce(v_shelf::text,'null'));
  ASSERT v_untracked IS NULL,
    format('1000 C: an untracked product must still be untracked after a sale, got %s', coalesce(v_untracked::text,'null'));

  -- D/E. the void restores what the stamp records, and only for a tracked product.
  SELECT public.pos_void_sale(v_sale, 'zz-test-1000 void') INTO v_res;
  ASSERT (v_res->>'ok')::boolean IS TRUE,
    format('1000 D: the void was not accepted: %s', coalesce(v_res::text, 'null'));
  PERFORM set_config('role','none',true);
  SELECT stock_quantity INTO v_shelf FROM public.products WHERE id = p_tracked;
  SELECT stock_quantity INTO v_untracked FROM public.products WHERE id = p_untracked;
  PERFORM set_config('role','authenticated',true);
  ASSERT v_shelf = 10,
    format('1000 D: the void must restore the 2 the stamp records, got shelf %s', coalesce(v_shelf::text,'null'));
  ASSERT v_untracked IS NULL,
    format('1000 E: a void must not give an untracked product a stock figure, got %s', coalesce(v_untracked::text,'null'));

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
