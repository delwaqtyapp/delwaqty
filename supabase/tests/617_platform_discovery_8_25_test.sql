-- 617 pgTAP: Area A discovery fixes 8-25 (SQL half).
-- STAGING ONLY. Rolls everything back. Follows the 406 test conventions:
-- temp fixture table, auth.users rows, SET LOCAL ROLE authenticated +
-- request.jwt.claim.sub to act as each user.
-- NOTE (item 8): the duplicate-collapse count must be read as the table
-- owner (superuser), NOT as authenticated: the RLS policy admits country
-- admins only, so the reporting customer sees 0 rows by design.
-- NOTE (item 8b/12): several blocks run as authenticated on purpose — a
-- superuser-only run cannot catch the permission-denied failures the old
-- commission_rate_watch view (security_invoker) and the unrevoked helpers
-- had.
BEGIN;
CREATE TEMP TABLE t617 AS SELECT gen_random_uuid() AS owner_id,
  gen_random_uuid() AS staff_id, gen_random_uuid() AS customer_id,
  gen_random_uuid() AS merchant_id, gen_random_uuid() AS other_merchant_id,
  gen_random_uuid() AS driver_id, gen_random_uuid() AS country_admin_id,
  gen_random_uuid() AS region_admin_id, gen_random_uuid() AS region_root,
  gen_random_uuid() AS product_id, gen_random_uuid() AS product2_id, gen_random_uuid() AS reservation_id,
  gen_random_uuid() AS inventory_id, gen_random_uuid() AS ride_id;
INSERT INTO auth.users(id, email, raw_user_meta_data)
  SELECT owner_id, 'zz617-owner@example.invalid', '{"user_type":"merchant"}'::jsonb FROM t617
  UNION ALL SELECT staff_id, 'zz617-staff@example.invalid', '{"user_type":"admin"}'::jsonb FROM t617
  UNION ALL SELECT customer_id, 'zz617-customer@example.invalid', '{"user_type":"customer"}'::jsonb FROM t617
  UNION ALL SELECT country_admin_id, 'zz617-country-admin@example.invalid', '{"user_type":"admin"}'::jsonb FROM t617
  UNION ALL SELECT region_admin_id, 'zz617-region-admin@example.invalid', '{"user_type":"admin"}'::jsonb FROM t617;
UPDATE public.users u SET role = a.raw_user_meta_data->>'user_type',
  user_type = a.raw_user_meta_data->>'user_type', verification_status = 'approved'
  FROM auth.users a WHERE a.id = u.id AND a.email LIKE 'zz617-%@example.invalid';
-- Staff user gets the admin role (no store must be auto-created for them).
UPDATE public.users SET role = 'admin' WHERE id = (SELECT staff_id FROM t617);
-- Country admin: active admin + descendants assignment on a root region.
UPDATE public.users SET role = 'admin' WHERE id = (SELECT country_admin_id FROM t617);
-- Region admin: active admin + scope 'self' on the platform root, which is the
-- region _ops_scope_region(NULL) returns. 1007 makes that unambiguous: the
-- platform has exactly one root, so the subselect below can only return it.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
UPDATE public.users SET role = 'admin' WHERE id = (SELECT region_admin_id FROM t617);
-- 788: a delivery order needs a reachable recipient.
UPDATE public.users SET full_name='zz617 customer', phone='+201000000617'
  WHERE id = (SELECT customer_id FROM t617);
-- 1007: the platform root is the only root. The fixture region hangs under it.
INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  SELECT region_root, 'ZZ617R', 'governorate', '617 root', 'zz617 root',
    (SELECT id FROM public.regions WHERE parent_region_id IS NULL) FROM t617;
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
  SELECT country_admin_id, owner_id, true FROM t617
  UNION ALL SELECT region_admin_id, owner_id, true FROM t617;
-- The country admin keeps country status by holding his 'descendants'
-- assignment on the platform root, not on the fixture region, which now hangs
-- under it.
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  SELECT country_admin_id,
    (SELECT id FROM public.regions WHERE parent_region_id IS NULL), 'descendants' FROM t617
  UNION ALL SELECT region_admin_id,
    (SELECT id FROM public.regions WHERE parent_region_id IS NULL),
    'self' FROM t617;
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating)
  SELECT merchant_id, owner_id, 'zz617 store', 'zz617-owner@example.invalid',
    'restaurant', 'active', true, 15, 0, 30, 5.0 FROM t617;
INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open,
  delivery_fee, min_order, delivery_time_min, rating)
  SELECT other_merchant_id, owner_id, 'zz617 second store', 'zz617-owner@example.invalid',
    'restaurant', 'active', true, 15, 0, 30, 5.0 FROM t617;
INSERT INTO public.drivers(id, user_id, full_name, is_verified, is_online)
  SELECT driver_id, owner_id, 'zz617 driver', true, true FROM t617;
-- Item 9: one priced, available product with NULL stock (no decrement path).
INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
  SELECT product_id, merchant_id, 'zz617 product', 50, NULL, true FROM t617;
-- #1350: a second product with NO inventory row, so the country admin's INSERT
-- in 12c is a real insert and not a conflict.
INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
  SELECT product2_id, merchant_id, 'zz617 product 2', 50, NULL, true FROM t617;
DELETE FROM public.product_inventory WHERE product_id IN (SELECT product2_id FROM t617);
-- Item 12b: a reservation owned by the merchant owner (not the customer),
-- and an inventory row for the fixture product.
INSERT INTO public.reservations(id, user_id, merchant_id, party_size, reservation_time, status)
  SELECT reservation_id, owner_id, merchant_id, 2, now() + interval '1 day', 'pending' FROM t617;
-- the products insert trigger already created an inventory row; replace it so the fixture id is the real one
DELETE FROM public.product_inventory WHERE product_id IN (SELECT product_id FROM t617);
INSERT INTO public.product_inventory(id, product_id, merchant_id, stock_quantity, reserved_quantity,
  low_stock_threshold, is_in_stock)
  SELECT inventory_id, product_id, merchant_id, 10, 0, 2, true FROM t617;
GRANT SELECT ON t617 TO authenticated;

-- 8: report RPC inserts once per kind+reference+day; admin SELECT sees it.
-- The two reports run as the customer; the count is asserted as the table
-- owner (superuser) because the RLS policy admits country admins only.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  -- A non-party (the customer) and an unknown id are both refused.
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  ASSERT public.report_commission_rate_missing('merchant', 'merchant', t.merchant_id, 'merchant')->>'code' = 'INVALID_REFERENCE',
    '8: a non-party report must be refused';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  ASSERT public.report_commission_rate_missing('merchant', 'merchant', gen_random_uuid(), 'merchant')->>'code' = 'INVALID_REFERENCE',
    '8: an unknown reference must be refused';
  ASSERT public.report_commission_rate_missing('merchant', 'bogus', t.merchant_id, 'merchant')->>'code' = 'INVALID_REFERENCE',
    '8: an unknown reference type must be refused';
  -- The merchant owner is a party to their own store.
  PERFORM public.report_commission_rate_missing('merchant', 'merchant', t.merchant_id, 'merchant');
  PERFORM public.report_commission_rate_missing('merchant', 'merchant', t.merchant_id, 'merchant');
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  ASSERT (SELECT count(*) FROM public.commission_rate_missing_events
           WHERE kind = 'merchant' AND reference_id = t.merchant_id) = 1,
    '8: duplicate same-day report must collapse to one row';
END $$;
-- Country admin sees the event (grant + policy); the reporting customer
-- sees none (RLS), which is also why the count above cannot run as them.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.country_admin_id::text, true);
  ASSERT (SELECT count(*) FROM public.commission_rate_missing_events
           WHERE kind = 'merchant' AND reference_id = t.merchant_id) = 1,
    '8: country admin must see the reported event';
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  ASSERT (SELECT count(*) FROM public.commission_rate_missing_events
           WHERE kind = 'merchant' AND reference_id = t.merchant_id) = 0,
    '8: non-admin must not see the event (RLS)';
END $$;
RESET ROLE;

-- 8b: commission_rate_watch is queryable as authenticated. The old
-- security-invoker view failed every authenticated query with 42501
-- (no SELECT on commission_rules / platform_commissions); this block
-- runs as authenticated precisely so that failure would surface here.
-- A country admin gets rows (no active rule exists for any account type);
-- a plain customer gets zero rows, not an error.
-- CI seeds active rules for all three account types, so deactivate them for
-- this block and restore them right after.
CREATE TEMP TABLE t617_rules AS
  SELECT id FROM public.commission_rules
   WHERE entity_type = 'account_type' AND is_active;
GRANT SELECT ON t617_rules TO authenticated;
UPDATE public.commission_rules SET is_active = false
 WHERE id IN (SELECT id FROM t617_rules);
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v int; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.country_admin_id::text, true);
  SELECT count(*) INTO v FROM public.commission_rate_watch;
  ASSERT v >= 3, '8: country admin must see the missing-rule rows, got ' || v;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  SELECT count(*) INTO v FROM public.commission_rate_watch;
  ASSERT v = 0, '8: non-admin must see no watch rows';
END $$;
RESET ROLE;
UPDATE public.commission_rules SET is_active = true
 WHERE id IN (SELECT id FROM t617_rules);

-- 9: create_order replay compares merchant + item set (IDEMPOTENCY_MISMATCH).
-- Same key + same cart replays to the same order; same key + edited cart
-- raises; same key + different merchant raises; a different key creates a
-- new order. Duplicate identical lines replay cleanly (no GROUP BY collapse).
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; o1 uuid; o2 uuid; msg text; items jsonb; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  items := jsonb_build_array(jsonb_build_object('product_id', t.product_id, 'quantity', 2));
  v := public.create_order(t.merchant_id, items, 'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-1');
  ASSERT (v->>'ok')::boolean, '9: first create must succeed: ' || v::text;
  o1 := (v->>'order_id')::uuid;
  ASSERT (v->>'idempotent_replay')::boolean IS FALSE, '9: first create is not a replay';
  v := public.create_order(t.merchant_id, items, 'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-1');
  ASSERT (v->>'ok')::boolean AND (v->>'order_id')::uuid = o1 AND (v->>'idempotent_replay')::boolean,
    '9: same key + same cart must replay to the same order';
  -- Edited cart, same key: quantity 2 -> 3.
  BEGIN
    PERFORM public.create_order(t.merchant_id,
      jsonb_build_array(jsonb_build_object('product_id', t.product_id, 'quantity', 3)),
      'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-1');
    RAISE EXCEPTION 'ZZ617 edited replay accepted' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE 'IDEMPOTENCY_MISMATCH%', '9: edited cart must raise IDEMPOTENCY_MISMATCH, got ' || msg;
  END;
  -- Same key, different merchant.
  BEGIN
    PERFORM public.create_order(t.other_merchant_id, items, 'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-1');
    RAISE EXCEPTION 'ZZ617 merchant-swap replay accepted' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT;
    ASSERT msg LIKE 'IDEMPOTENCY_MISMATCH%', '9: merchant swap must raise IDEMPOTENCY_MISMATCH, got ' || msg;
  END;
  -- Different key, same cart: a new order.
  v := public.create_order(t.merchant_id, items, 'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-2');
  ASSERT (v->>'ok')::boolean, '9: different key must create: ' || v::text;
  o2 := (v->>'order_id')::uuid;
  ASSERT o2 <> o1, '9: different key must create a new order, not replay';
  -- Duplicate identical lines: two qty-1 lines of the same product.
  v := public.create_order(t.merchant_id,
    jsonb_build_array(
      jsonb_build_object('product_id', t.product_id, 'quantity', 1),
      jsonb_build_object('product_id', t.product_id, 'quantity', 1)),
    'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-3');
  ASSERT (v->>'ok')::boolean, '9: duplicate-lines create must succeed: ' || v::text;
  o1 := (v->>'order_id')::uuid;
  v := public.create_order(t.merchant_id,
    jsonb_build_array(
      jsonb_build_object('product_id', t.product_id, 'quantity', 1),
      jsonb_build_object('product_id', t.product_id, 'quantity', 1)),
    'zz617 street', 30.0, 31.0, 'cash', NULL, NULL, 'zz617-key-3');
  ASSERT (v->>'ok')::boolean AND (v->>'order_id')::uuid = o1 AND (v->>'idempotent_replay')::boolean,
    '9: duplicate identical lines must replay, not falsely mismatch';
END $$;
RESET ROLE;

-- 11: staff gets NULL and no new merchant row; owner resolves their store.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.staff_id::text, true);
  ASSERT public.resolve_my_merchant() IS NULL, '11: staff must not auto-create a store';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  ASSERT public.resolve_my_merchant() = t.merchant_id, '11: owner still resolves their store';
END $$;
RESET ROLE;
-- Read back as the table owner: authenticated has no SELECT on merchants.
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  ASSERT NOT EXISTS (SELECT 1 FROM public.merchants WHERE owner_user_id = t.staff_id),
    '11: no merchant row may exist for staff';
END $$;

-- 12: regional-admin pass-through is gone from is_merchant_owner itself;
-- the explicit helper preserves the scoped-admin path for RPCs.
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  ASSERT public.is_merchant_owner(t.merchant_id) IS FALSE,
    '12: non-owner must not be a merchant owner';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  ASSERT public.is_merchant_owner(t.merchant_id) IS TRUE,
    '12: real owner must still be a merchant owner';
END $$;

-- 12b: a country admin is NOT a merchant owner, but IS admitted via the
-- helper for a rewritten RPC. _admin_write_scope returns true for a country
-- admin before any region check, so this does not depend on the merchant's
-- (NULL) geo region.
-- NOTE: cashier_license_check is NOT called here. 419 deliberately revoked
-- its authenticated grant (helpers are called only from inside the
-- authorized SECURITY DEFINER RPCs), so an authenticated call raises
-- 42501 instead of exercising the rewrite. The license-check assertions
-- live in the 12b-license block below, run as the table owner with the
-- JWT claim switched — the same pattern as the 12 block.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.country_admin_id::text, true);
  ASSERT public.is_merchant_owner(t.merchant_id) IS FALSE,
    '12: country admin must not be a merchant owner';
  ASSERT public._merchant_owner_or_scoped_admin(t.merchant_id) IS TRUE,
    '12: country admin must be admitted via the scoped-admin helper';
END $$;
RESET ROLE;

-- 12b-license: the rewritten cashier_license_check body, exercised as the
-- table owner (superuser bypasses the 419 EXECUTE revoke; auth.uid() still
-- comes from the JWT claim, so the admission gate is genuinely tested).
-- Runs BEFORE the 12d fixtures insert a license: with no license row the
-- admitted admin gets LICENSE_REQUIRED; the customer is refused at the
-- gate with 'Not authorized'.
DO $$ DECLARE t record; v text; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.country_admin_id::text, true);
  v := public.cashier_license_check(t.merchant_id);
  ASSERT v = 'LICENSE_REQUIRED',
    '12b: admitted admin must reach the license check, got ' || COALESCE(v, 'NULL');
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  BEGIN
    PERFORM public.cashier_license_check(t.merchant_id);
    RAISE EXCEPTION 'ZZ617 customer admitted to license check' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v = MESSAGE_TEXT;
    ASSERT v = 'Not authorized', '12b: customer must get Not authorized, got ' || v;
  END;
END $$;

-- 12d fixtures (table owner): a ride linked to the merchant's block-9
-- order, and an issued cashier license for the merchant. The ride is what
-- the read-only rewritten RPCs return; the license is what
-- cashier_license_validate gates on (short_code is a 12-digit code, the
-- format 454 enforces; the fill trigger only fills a NULL short_code).
INSERT INTO public.rides(id, merchant_id, order_id, driver_id,
  pickup_latitude, pickup_longitude, dropoff_latitude, dropoff_longitude,
  status, service_type)
  SELECT ride_id, merchant_id,
    (SELECT id FROM public.orders WHERE merchant_id = t617.merchant_id LIMIT 1),
    driver_id, 30.05, 31.23, 30.06, 31.24, 'searching', 'courier' FROM t617;
INSERT INTO public.cashier_licenses(merchant_id, license_key, short_code, plan, status)
  SELECT merchant_id, 'ZZ617KEY', '617123456789', 'core_monthly', 'issued' FROM t617;

-- 12d: region-scoped admin (scope 'self' on the root region) is denied by
-- is_merchant_owner but admitted via _merchant_owner_or_scoped_admin, and
-- reaches the rewritten RPCs across cashier / delivery / POS. The fixture
-- merchant has no coordinates, so _merchant_region_id is NULL: admission
-- flows through _ops_scope_region -> root region (ADR-143 decision).
-- cashier_license_check is NOT called here (no authenticated grant, 419)
-- — see 12b-license / 12d-license, run as the table owner.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; v_msg text; v_oid uuid; v_n int; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.region_admin_id::text, true);
  ASSERT public.is_merchant_owner(t.merchant_id) IS FALSE,
    '12d: region admin must not be a merchant owner';
  ASSERT public._merchant_owner_or_scoped_admin(t.merchant_id) IS TRUE,
    '12d: region admin must be admitted via the scoped-admin helper';
  -- cashier: the customer gets NOT_AUTHORIZED on the fixture license (and
  -- does not activate it); the region admin validates it (activates it
  -- for the fixture device).
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.cashier_license_validate('617123456789', 'zz617-device');
  ASSERT (v->>'ok')::boolean IS FALSE AND v->>'reason' = 'NOT_AUTHORIZED',
    '12d: customer must get NOT_AUTHORIZED on the license, got ' || v::text;
  PERFORM set_config('request.jwt.claim.sub', t.region_admin_id::text, true);
  v := public.cashier_license_validate('617123456789', 'zz617-device');
  ASSERT (v->>'ok')::boolean AND v->>'merchant_id' = t.merchant_id::text,
    '12d: region admin must validate the license, got ' || v::text;
  -- delivery: the merchant-deliveries call returns the fixture ride; its
  -- order is the linked order for the next assertion. (The order id is
  -- read out of the function's own result, not from the orders table:
  -- the orders admin SELECT policy would not necessarily admit a
  -- region admin for a NULL-region merchant.)
  SELECT count(*) INTO v_n FROM public.get_merchant_deliveries(t.merchant_id, NULL);
  ASSERT v_n = 1, '12d: region admin must see the merchant delivery, got ' || v_n;
  SELECT order_id INTO v_oid FROM public.get_merchant_deliveries(t.merchant_id, NULL) LIMIT 1;
  ASSERT v_oid IS NOT NULL, '12d: fixture ride must carry its order id';
  ASSERT public.order_has_linked_delivery(v_oid) IS TRUE,
    '12d: region admin must see the linked delivery';
  v := public.merchant_ready_for_dispatch(gen_random_uuid(), t.merchant_id);
  ASSERT (v->>'reason') = 'order_not_found',
    '12d: admitted admin must pass the dispatch gate, got ' || v::text;
  -- POS/merchant: order contacts (rewritten, one-arg signature).
  SELECT count(*) INTO v_n FROM public.merchant_order_contacts(t.merchant_id);
  ASSERT v_n >= 1, '12d: region admin must read order contacts, got ' || v_n;
  -- The same calls as the customer: refused at each gate.
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  ASSERT public.order_has_linked_delivery(v_oid) IS FALSE,
    '12d: customer must not see the linked delivery';
  SELECT count(*) INTO v_n FROM public.get_merchant_deliveries(t.merchant_id, NULL);
  ASSERT v_n = 0, '12d: customer must see no merchant deliveries';
  v := public.merchant_ready_for_dispatch(gen_random_uuid(), t.merchant_id);
  ASSERT (v->>'reason') = 'FORBIDDEN',
    '12d: customer must be forbidden at the dispatch gate, got ' || v::text;
  BEGIN
    PERFORM public.merchant_order_contacts(t.merchant_id);
    RAISE EXCEPTION 'ZZ617 customer read order contacts' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_msg = MESSAGE_TEXT;
    ASSERT v_msg = 'Not authorized', '12d: customer must get Not authorized, got ' || v_msg;
  END;
END $$;
RESET ROLE;

-- 12d-license: cashier_license_check for the region admin, now that an
-- eligible (issued, no expiry) license exists: the admitted admin gets
-- NULL (eligible, no code to report); the customer is refused at the gate.
-- Table owner again (419 EXECUTE revoke for authenticated).
DO $$ DECLARE t record; v text; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.region_admin_id::text, true);
  v := public.cashier_license_check(t.merchant_id);
  ASSERT v IS NULL,
    '12d: admitted region admin must see the license as eligible, got ' || COALESCE(v, 'NULL');
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  BEGIN
    PERFORM public.cashier_license_check(t.merchant_id);
    RAISE EXCEPTION 'ZZ617 customer admitted to license check' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v = MESSAGE_TEXT;
    ASSERT v = 'Not authorized', '12d: customer must get Not authorized, got ' || v;
  END;
END $$;

-- 12c: scoped admin policies (12b in migration 617). A country admin can
-- read/update the merchant's reservation and write the merchant's
-- inventory; the customer sees neither row and cannot write inventory.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.country_admin_id::text, true);
  ASSERT (SELECT count(*) FROM public.reservations WHERE id = t.reservation_id) = 1,
    '12c: country admin must read the merchant reservation';
  UPDATE public.reservations SET status = 'confirmed' WHERE id = t.reservation_id;
  ASSERT (SELECT status FROM public.reservations WHERE id = t.reservation_id) = 'confirmed',
    '12c: country admin must update the merchant reservation';
  UPDATE public.product_inventory SET stock_quantity = 11 WHERE id = t.inventory_id;
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE id = t.inventory_id) = 11,
    '12c: country admin must update merchant inventory';
  -- #1350: the positive control for 12e. An in-scope country admin CAN insert,
  -- so an over-restrictive INSERT policy cannot hide behind the denial test.
  INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity)
    SELECT t.product2_id, t.merchant_id, 7 FROM t617;
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE product_id = t.product2_id) = 7,
    '12c: country admin must be able to insert merchant inventory';
  -- Region admin, same rows: the scoped policies admit them too. This pins
  -- the ADR-143 NULL-region decision: the fixture merchant has no
  -- coordinates, so _merchant_region_id is NULL and the policies pass
  -- ONLY because they route through _ops_scope_region (NULL -> root
  -- region), exactly as the pre-617 is_merchant_owner pass-through did.
  -- A direct _admin_write_scope(_merchant_region_id(...)) call would deny
  -- this admin (356: NULL region denies region admins).
  PERFORM set_config('request.jwt.claim.sub', t.region_admin_id::text, true);
  ASSERT public._merchant_region_id(t.merchant_id) IS NULL,
    '12c: fixture merchant must have a NULL geo region (pins the test)';
  ASSERT (SELECT count(*) FROM public.reservations WHERE id = t.reservation_id) = 1,
    '12c: region admin must read the merchant reservation (NULL region -> root)';
  UPDATE public.reservations SET party_size = 4 WHERE id = t.reservation_id;
  ASSERT (SELECT party_size FROM public.reservations WHERE id = t.reservation_id) = 4,
    '12c: region admin must update the merchant reservation (NULL region -> root)';
  UPDATE public.product_inventory SET stock_quantity = 12 WHERE id = t.inventory_id;
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE id = t.inventory_id) = 12,
    '12c: region admin must update merchant inventory (NULL region -> root)';
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  ASSERT (SELECT count(*) FROM public.reservations WHERE id = t.reservation_id) = 0,
    '12c: customer must not read the merchant reservation';
  BEGIN
    INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity)
      SELECT t.product_id, t.merchant_id, 5 FROM t617;
    RAISE EXCEPTION 'ZZ617 customer inventory insert accepted' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN insufficient_privilege THEN
    -- RLS WITH CHECK refusal: expected.
    NULL;
  END;
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  ASSERT (SELECT status FROM public.reservations WHERE id = t.reservation_id) = 'confirmed',
    '12c: reservation update must have landed';
  ASSERT (SELECT party_size FROM public.reservations WHERE id = t.reservation_id) = 4,
    '12c: region admin reservation update must have landed';
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE id = t.inventory_id) = 12,
    '12c: region admin inventory update must have landed';
  ASSERT (SELECT count(*) FROM public.product_inventory WHERE merchant_id = t.merchant_id) = 2,
    '12c: exactly the country admin insert landed; the customer insert did not';
END $$;

-- 12e: the negative half of 12c. An admin scoped to a DIFFERENT region is
-- denied on both tables: insert refused with 42501, update and delete touch
-- 0 rows. Security proved this against live; this pins it in CI. The admin
-- is assigned scope 'self' on a CHILD of the fixture root region, so they
-- are a region admin (not country) and they cover neither the earliest root
-- region (what a NULL merchant region resolves to) nor the fixture region.
CREATE TEMP TABLE t617e AS SELECT gen_random_uuid() AS out_admin_id,
  gen_random_uuid() AS child_region_id;
GRANT SELECT ON t617e TO authenticated;
DO $$ DECLARE t record; e record; BEGIN
  SELECT * INTO t FROM t617;
  SELECT * INTO e FROM t617e;
  INSERT INTO auth.users(id, email, raw_user_meta_data)
    VALUES (e.out_admin_id, 'zz617-out-admin@example.invalid', '{"user_type":"admin"}'::jsonb);
  UPDATE public.users SET role = 'admin', user_type = 'admin', verification_status = 'approved'
   WHERE id = e.out_admin_id;
  INSERT INTO public.regions(id, code, parent_region_id, type, name_ar, name_en)
    VALUES (e.child_region_id, 'ZZ617C', t.region_root, 'area', '617 child', 'zz617 child');
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
    VALUES (e.out_admin_id, t.owner_id, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
    VALUES (e.out_admin_id, e.child_region_id, 'self');
  -- Pins the fixture: an active region admin, not a country admin, and the
  -- write scope used by both policies says no for this merchant.
  ASSERT public._is_active_admin_uid(e.out_admin_id),
    '12e: fixture admin must be an active admin';
  ASSERT NOT public._is_country_admin_uid(e.out_admin_id),
    '12e: fixture admin must not be a country admin';
  ASSERT NOT public._admin_write_scope(
           public._ops_scope_region(public._merchant_region_id(t.merchant_id))),
    '12e: the out-of-scope admin must not pass the write scope for this merchant';
END $$;

SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; e record; n int; BEGIN
  SELECT * INTO t FROM t617;
  SELECT * INTO e FROM t617e;
  PERFORM set_config('request.jwt.claim.sub', e.out_admin_id::text, true);
  -- insert: refused by the scoped-admin WITH CHECK, SQLSTATE 42501
  BEGIN
    INSERT INTO public.product_inventory(product_id, merchant_id, stock_quantity)
      SELECT t.product_id, t.merchant_id, 5 FROM t617;
    RAISE EXCEPTION 'ZZ617 out-of-scope inventory insert accepted' USING ERRCODE = 'ZZ617';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  -- update / delete: silently 0 rows, the RLS USING clause filters the row out
  UPDATE public.product_inventory SET stock_quantity = 99 WHERE id = t.inventory_id;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '12e: out-of-scope inventory update must touch 0 rows, got ' || n;
  DELETE FROM public.product_inventory WHERE id = t.inventory_id;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '12e: out-of-scope inventory delete must touch 0 rows, got ' || n;
  UPDATE public.reservations SET status = 'cancelled' WHERE id = t.reservation_id;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, '12e: out-of-scope reservation update must touch 0 rows, got ' || n;
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t617;
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE id = t.inventory_id) = 12,
    '12e: out-of-scope admin must not have changed inventory stock';
  ASSERT (SELECT count(*) FROM public.product_inventory WHERE merchant_id = t.merchant_id) = 2,
    '12e: out-of-scope admin must not have inserted an inventory row';
  ASSERT (SELECT status FROM public.reservations WHERE id = t.reservation_id) = 'confirmed',
    '12e: out-of-scope admin must not have changed the reservation';
END $$;

-- 13: 0/1/2-store owners; explicit store must be owned.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.get_my_merchant_ledger();
  ASSERT v->>'code' = 'NO_MERCHANT', '13: zero-store owner gets NO_MERCHANT';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  v := public.get_my_merchant_ledger();
  ASSERT v->>'code' = 'MULTIPLE_MERCHANTS', '13: two-store owner without a store gets MULTIPLE_MERCHANTS';
  v := public.get_my_merchant_ledger(t.merchant_id);
  ASSERT (v->>'ok')::boolean AND (v->>'merchant_id')::uuid = t.merchant_id,
    '13: explicit owned store returns its ledger';
  ASSERT (v->>'merchant_name') = 'zz617 store',
    '13: ledger must name the store it belongs to';
  v := public.get_my_merchant_ledger(gen_random_uuid());
  ASSERT v->>'code' = 'NOT_OWNER', '13: unowned store id gets NOT_OWNER';
END $$;
RESET ROLE;

-- 14: summary is server-side over ALL rows; non-owner is forbidden.
-- An adjustment row counts toward the total; a withdrawal counts toward
-- neither the total nor the count (it is money out, reported separately).
INSERT INTO public.driver_earnings(driver_id, type, amount, currency)
  SELECT driver_id, 'trip', 100, 'EGP' FROM t617
  UNION ALL SELECT driver_id, 'trip', 50, 'EGP' FROM t617
  UNION ALL SELECT driver_id, 'bonus', 10, 'EGP' FROM t617
  UNION ALL SELECT driver_id, 'adjustment', -5, 'EGP' FROM t617
  UNION ALL SELECT driver_id, 'withdrawal', 30, 'EGP' FROM t617;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.get_driver_earnings_summary(t.driver_id);
  ASSERT v->>'code' = 'FORBIDDEN', '14: non-owner must be forbidden';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  v := public.get_driver_earnings_summary(t.driver_id);
  ASSERT (v->>'trip_net')::numeric = 150, '14: trip_net sums all trip rows, no LIMIT 30';
  ASSERT (v->>'bonus')::numeric = 10, '14: bonus summed';
  ASSERT (v->>'adjustments')::numeric = -5, '14: adjustments bucket summed';
  ASSERT (v->>'withdrawals')::numeric = 30, '14: withdrawals reported separately';
  ASSERT (v->>'total')::numeric = 155, '14: total is trip+bonus+adjustment, not withdrawals';
  ASSERT (v->>'count')::bigint = 4, '14: count covers exactly the rows in the total';
END $$;
RESET ROLE;

-- 16: manage_offer is owner-only; a non-owner create is refused.
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; BEGIN
  SELECT * INTO t FROM t617;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.manage_offer('create', jsonb_build_object(
    'merchant_id', t.merchant_id, 'title', 'zz617', 'discount_type', 'percentage',
    'discount_value', 10, 'minimum_order', 0));
  ASSERT v->>'code' = 'FORBIDDEN', '16: non-owner cannot create an offer';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  v := public.manage_offer('create', jsonb_build_object(
    'merchant_id', t.merchant_id, 'title', 'zz617', 'discount_type', 'percentage',
    'discount_value', 10, 'minimum_order', 0));
  ASSERT (v->>'ok')::boolean, '16: owner creates via RPC';
  ASSERT (SELECT count(*) FROM public.offers WHERE merchant_id = t.merchant_id AND title = 'zz617') = 1,
    '16: offer row exists';
END $$;
RESET ROLE;

-- 17: broad grants are gone from the sensitive zero-policy tables.
-- All 38 tables from migration 617's DO $do17$ list (not just the 4 the
-- first version checked): a table missing from the revoke list would be
-- caught here, because the list is the same one the migration uses.
DO $$ DECLARE
  t text;
  v_tables text[] := ARRAY[
    '_cashier_key_failures', 'admin_availability', 'admin_roles',
    'area_admin_performance_rules', 'area_admin_profiles',
    'area_admin_share_periods', 'area_admin_terms', 'auth_login_attempts',
    'campaign_seen', 'cashier_audit_log', 'cashier_permission_catalog',
    'cashier_policy_pins', 'cashier_role_ceiling', 'commission_rules',
    'customer_id_verifications', 'delivery_handoff_challenges',
    'delivery_incidents', 'delivery_proof_access_log',
    'direct_payment_events', 'dispatch_config', 'driver_delay_events',
    'identifier_lookup_attempts', 'merchant_fee_dues',
    'merchant_payment_methods', 'merchant_payment_settings',
    'notification_destinations', 'notification_push_config',
    'order_delivery_quotes', 'order_direct_payments', 'order_edit_events',
    'platform_commissions', 'radar_rules', 'radar_thresholds',
    'refusal_events', 'regions_name_fix_backup', 'ride_pricing',
    'whatsapp_otp_verifications', 'whatsapp_webhook_messages'];
BEGIN
  ASSERT array_length(v_tables, 1) = 38, '17: test list must stay 38 tables';
  FOREACH t IN ARRAY v_tables LOOP
    IF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = t) THEN
      ASSERT NOT has_table_privilege('authenticated', 'public.' || quote_ident(t), 'SELECT'),
        '17: authenticated must have no SELECT on ' || t;
      ASSERT NOT has_table_privilege('anon', 'public.' || quote_ident(t), 'SELECT'),
        '17: anon must have no SELECT on ' || t;
    END IF;
  END LOOP;
END $$;

-- 18: driver_directory no longer exposes vehicle_plate.
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'driver_directory'
      AND column_name = 'vehicle_plate'),
    '18: driver_directory must not have a vehicle_plate column';
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'driver_directory'
      AND column_name = 'vehicle_type'),
    '18: capability columns must remain';
  ASSERT (SELECT 'security_invoker=true' = ANY(reloptions) FROM pg_class WHERE oid = 'public.driver_directory'::regclass),
    '18: driver_directory must keep security_invoker=true';
  ASSERT (SELECT 'security_barrier=true' = ANY(reloptions) FROM pg_class WHERE oid = 'public.driver_directory'::regclass),
    '18: driver_directory must keep security_barrier=true';
END $$;

-- 19: atomic stock delta updates both tables; absolute set is consistent.
-- Authenticated cannot filter products by merchant_id (id-only grant), so
-- record the product id as the table owner first - and take it from the insert
-- itself. A lookup by name would match the fixture product above as well, and
-- SELECT ... INTO would then pick whichever row came back first (#1351).
CREATE TEMP TABLE t617_prod AS
  WITH ins AS (
    INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
      SELECT gen_random_uuid(), merchant_id, 'zz617 product', 50, 0, false FROM t617
      RETURNING id
  )
  SELECT id AS pid FROM ins;
GRANT SELECT ON t617_prod TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; v jsonb; v_pid uuid; BEGIN
  SELECT * INTO t FROM t617;
  SELECT pid INTO v_pid FROM t617_prod;
  PERFORM set_config('request.jwt.claim.sub', t.customer_id::text, true);
  v := public.adjust_stock(v_pid, 5);
  ASSERT v->>'code' = 'FORBIDDEN', '19: non-owner cannot adjust stock';
  PERFORM set_config('request.jwt.claim.sub', t.owner_id::text, true);
  v := public.set_stock_absolute(v_pid, 10);
  ASSERT (v->>'stock_quantity')::int = 10, '19: absolute set returns 10';
  v := public.adjust_stock(v_pid, -3);
  ASSERT (v->>'stock_quantity')::int = 7, '19: delta -3 lands on 7, not a stale-client value';
END $$;
RESET ROLE;
-- Read back as the table owner: authenticated has no SELECT on these columns.
DO $$ DECLARE v_pid uuid; BEGIN
  SELECT pid INTO v_pid FROM t617_prod;
  ASSERT (SELECT stock_quantity FROM public.product_inventory WHERE product_id = v_pid) = 7,
    '19: inventory row is 7';
  ASSERT (SELECT stock_quantity FROM public.products WHERE id = v_pid) = 7,
    '19: denormalised products row is 7 in the same transaction';
  ASSERT (SELECT is_available FROM public.products WHERE id = v_pid) IS TRUE,
    '19: products availability follows the stock';
END $$;

SELECT 'PASS617: commission alerting + watch view as authenticated, replay guard, staff gate, owner-only + scoped-admin helper/policies (country + region admin, NULL-region -> root pin, out-of-scope region admin denied), rewritten RPCs across cashier/delivery/POS, ledger with store name, earnings summary with adjustments, manage_offer, 38-table grant revokes, plate drop, stock RPCs' result;
ROLLBACK;
