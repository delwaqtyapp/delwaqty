-- Run after 471, 522 and 632. Synthetic fixtures, rolled back.
-- DISPOSABLE-DATABASE-ONLY.
--
-- 632: cashier platform actions. Proves the owner dispatch path still works
-- through the extracted core, the admin path still needs ORDER_DISPATCH, a
-- staff dispatch needs can_request_delivery plus a verified device, a shop can
-- only act on its own orders (unknown ids look the same), every attempt is
-- audited, a staff product lands HIDDEN, publishing needs can_edit_product and
-- only audits real changes, and the price bound rejects garbage.
BEGIN;
DO $$
DECLARE
  v_root uuid;
  v_owner uuid := gen_random_uuid();   v_owner2 uuid := gen_random_uuid();
  v_cashier uuid := gen_random_uuid(); v_kitchen uuid := gen_random_uuid();
  v_off uuid := gen_random_uuid();     v_admin uuid := gen_random_uuid();
  v_cust uuid := gen_random_uuid();    v_susp_staff uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();       v_m2 uuid := gen_random_uuid();
  v_m_susp uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();      v_b2 uuid := gen_random_uuid();
  v_dev uuid := gen_random_uuid();     v_dev_susp uuid := gen_random_uuid();
  v_salt bytea; v_secret text;
  v_o1 uuid := gen_random_uuid();      v_o2 uuid := gen_random_uuid();
  v_o3 uuid := gen_random_uuid();      v_o4 uuid := gen_random_uuid();
  v_o5 uuid := gen_random_uuid();      v_o6 uuid := gen_random_uuid();
  v_r jsonb; v_err text; v_n int; v_pid uuid; v_avail boolean; v_status text;
  v_ride uuid; v_changed boolean;
BEGIN
  -- ── fixtures ──────────────────────────────────────────────────────────
  SELECT id INTO v_root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO auth.users(id, email) VALUES
    (v_owner,'z632.owner@example.invalid'),(v_owner2,'z632.owner2@example.invalid'),
    (v_cashier,'z632.cashier@example.invalid'),(v_kitchen,'z632.kitchen@example.invalid'),
    (v_off,'z632.off@example.invalid'),(v_admin,'z632.admin@example.invalid'),
    (v_cust,'z632.cust@example.invalid'),(v_susp_staff,'z632.suspstaff@example.invalid');
  UPDATE public.users SET role='admin' WHERE id = v_admin;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (v_admin, v_owner, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (v_admin, v_root, 'descendants');
  INSERT INTO public.merchants(id, name, owner_user_id, type, status, latitude, longitude, address, delivery_fee, delivery_time_min) VALUES
    (v_m,'z632-shop',v_owner,'food','active',30.0444,31.2357,'z632 pickup',20,30),
    (v_m2,'z632-other',v_owner2,'food','active',30.0500,31.2400,'z632 other',20,30),
    (v_m_susp,'z632-susp',v_owner,'food','active',30.0500,31.2400,'z632 susp',20,30);
  INSERT INTO public.branches(id, merchant_id, name, is_primary) VALUES
    (v_b1, v_m, 'z632-b1', true), (v_b2, v_m_susp, 'z632-b2', true);
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, grace_days) VALUES
    (v_m,'632-K1','core_monthly','active',3),
    (v_m_susp,'632-K2','core_monthly','suspended',3);
  INSERT INTO public.merchant_staff(merchant_id,user_id,username,full_name,role,branch_id,must_change_password,permissions) VALUES
    (v_m,v_cashier,'z632cashier','Z Cashier','cashier',v_b1,false,'{}'),
    (v_m,v_kitchen,'z632kitchen','Z Kitchen','kitchen',v_b1,false,'{}'),
    (v_m,v_off,'z632off','Z Off','cashier',v_b1,false,'{}'),
    (v_m_susp,v_susp_staff,'z632cs','Z Cashier S','cashier',v_b2,false,'{}');
  UPDATE public.merchant_staff SET is_active = false WHERE user_id = v_off;
  v_salt := extensions.gen_random_bytes(16);
  v_secret := encode(extensions.gen_random_bytes(32),'hex');
  INSERT INTO public.cashier_devices(id, merchant_id, name, branch_id, secret_salt, secret_hash, permissions) VALUES
    (v_dev, v_m, 'z632 counter', NULL, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}'),
    (v_dev_susp, v_m_susp, 'z632 susp counter', v_b2, v_salt, public._cashier_device_secret_hash(v_salt, v_secret), '{}');
  INSERT INTO public.orders(id, user_id, merchant_id, status, payment_method, payment_status,
                            subtotal, total_amount, delivery_address, delivery_latitude, delivery_longitude)
  VALUES
    (v_o1, v_cust, v_m,      'preparing', 'cash', 'pending', 100, 120, 'z632 drop 1', 30.0500, 31.2400),
    (v_o2, v_cust, v_m,      'preparing', 'cash', 'pending', 100, 120, NULL,          NULL,    NULL),
    (v_o3, v_cust, v_m,      'delivered', 'cash', 'pending', 100, 120, 'z632 drop 3', 30.0500, 31.2400),
    (v_o4, v_cust, v_m,      'preparing', 'cash', 'pending', 100, 120, 'z632 drop 4', 30.0500, 31.2400),
    (v_o5, v_cust, v_m2,     'preparing', 'cash', 'pending', 100, 120, 'z632 drop 5', 30.0600, 31.2500),
    (v_o6, v_cust, v_m_susp, 'preparing', 'cash', 'pending', 100, 120, 'z632 drop 6', 30.0500, 31.2400);

  -- ── 632A: the owner path still dispatches (no device, 1-arg call) ──────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_r := public.merchant_dispatch_order_driver(v_o1);
  ASSERT COALESCE((v_r->>'ok')::boolean,false), '632A: owner dispatch failed: ' || v_r::text;
  ASSERT v_r->>'ride_id' IS NOT NULL, '632A: no ride: ' || v_r::text;
  v_ride := (v_r->>'ride_id')::uuid;
  SELECT status INTO v_status FROM public.orders WHERE id = v_o1;
  ASSERT v_status = 'ready', '632A: order status not advanced: ' || v_status;

  -- ── 632B: the owner through the cashier wrapper, same ride ────────────
  v_r := public.cashier_dispatch_order(v_o1);
  ASSERT COALESCE((v_r->>'ok')::boolean,false), '632B: owner wrapper failed: ' || v_r::text;
  ASSERT (v_r->>'ride_id')::uuid = v_ride, '632B: a second ride was created: ' || v_r::text;

  -- ── 632C: cashier with the flag and a device; a bad order is audited ──
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  v_r := public.cashier_dispatch_order(v_o2, v_dev, v_secret);
  ASSERT v_r->>'reason' = 'MISSING_DELIVERY_LOCATION', '632C: cashier dispatch: ' || v_r::text;

  -- ── 632D: no device, no dispatch ──────────────────────────────────────
  BEGIN
    v_r := public.cashier_dispatch_order(v_o4);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'DEVICE_REQUIRED', '632D: staff without a device: ' || v_err;

  -- ── 632E: another shop's order, and an unknown id, look the same ──────
  BEGIN
    v_r := public.cashier_dispatch_order(v_o5, v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632E: cross-shop dispatch: ' || v_err;
  BEGIN
    v_r := public.cashier_dispatch_order(gen_random_uuid(), v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632E: unknown order id leaked: ' || v_err;

  -- ── 632F: kitchen has no can_request_delivery ─────────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_kitchen,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_dispatch_order(v_o4, v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632F: kitchen dispatched: ' || v_err;

  -- ── 632G: a delivered order is refused by the core AND audited ────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  v_r := public.cashier_dispatch_order(v_o3, v_dev, v_secret);
  ASSERT v_r->>'reason' = 'INVALID_ORDER_STATE', '632G: delivered order dispatched: ' || v_r::text;

  -- ── 632H: every attempt left a row (632B ok, 632C and 632G refused) ───
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'order.dispatch';
  ASSERT v_n = 3, '632H: dispatch audit rows: ' || v_n;
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'order.dispatch' AND (details->>'ok')::boolean IS FALSE;
  ASSERT v_n = 2, '632H: refused attempts not recorded: ' || v_n;

  -- ── 632I: a staff product lands hidden ────────────────────────────────
  v_r := public.cashier_add_product(jsonb_build_object(
           'merchant_id', v_m, 'name','z632 tea','name_ar','شاي','price', 15,
           'stock_quantity', 12, 'category','drinks'), v_dev, v_secret);
  ASSERT COALESCE((v_r->>'ok')::boolean,false), '632I: add product failed: ' || v_r::text;
  ASSERT (v_r->>'hidden')::boolean, '632I: not reported hidden: ' || v_r::text;
  v_pid := (v_r->>'product_id')::uuid;
  SELECT is_available INTO v_avail FROM public.products WHERE id = v_pid;
  ASSERT v_avail IS FALSE, '632I: staff product is live without approval';

  -- ── 632J: kitchen cannot add products ─────────────────────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_kitchen,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_add_product(jsonb_build_object('merchant_id', v_m, 'name','z632 x','price', 5),
                                      v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632J: kitchen added a product: ' || v_err;

  -- ── 632K: garbage prices are refused before the cast ──────────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cashier,'role','authenticated')::text, true);
  v_r := public.cashier_add_product(jsonb_build_object('merchant_id', v_m, 'name','z632 big','price', 99999999999),
                                    v_dev, v_secret);
  ASSERT v_r->>'reason' = 'INVALID_PRODUCT', '632K: huge price accepted: ' || v_r::text;
  v_r := public.cashier_add_product(jsonb_build_object('merchant_id', v_m, 'name','z632 broken'), v_dev, v_secret);
  ASSERT v_r->>'reason' = 'INVALID_PRODUCT', '632K: missing price accepted: ' || v_r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM public.products WHERE merchant_id = v_m AND name IN ('z632 big','z632 broken')),
    '632K: invalid product row written';

  -- ── 632L: publishing needs can_edit_product (cashier has none) ────────
  BEGIN
    v_r := public.cashier_set_product_visible(v_pid, true, v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632L: cashier published a product: ' || v_err;

  -- ── 632M: the owner publishes; a second identical call is not audited ─
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_owner,'role','authenticated')::text, true);
  v_r := public.cashier_set_product_visible(v_pid, true);
  ASSERT COALESCE((v_r->>'ok')::boolean,false), '632M: owner publish failed: ' || v_r::text;
  ASSERT (v_r->>'changed')::boolean, '632M: first publish not reported as a change: ' || v_r::text;
  SELECT is_available INTO v_avail FROM public.products WHERE id = v_pid;
  ASSERT v_avail IS TRUE, '632M: product still hidden after owner publish';
  v_r := public.cashier_set_product_visible(v_pid, true);
  ASSERT (v_r->>'changed')::boolean IS FALSE, '632M: no-op reported as a change: ' || v_r::text;
  SELECT count(*) INTO v_n FROM public.cashier_audit_log
   WHERE merchant_id = v_m AND action = 'product.visibility' AND entity_id = v_pid::text;
  ASSERT v_n = 1, '632M: fake transition audited: ' || v_n;

  -- ── 632N: inactive staff and a suspended shop are refused ─────────────
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_off,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_dispatch_order(v_o4, v_dev, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632N: inactive staff dispatched: ' || v_err;
  -- the actor is a live staff member of the SUSPENDED shop, on that shop's own
  -- device, so the refusal can only be the entitlement gate.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_susp_staff,'role','authenticated')::text, true);
  BEGIN
    v_r := public.cashier_dispatch_order(v_o6, v_dev_susp, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632N: suspended shop dispatched: ' || v_err;
  BEGIN
    v_r := public.cashier_add_product(jsonb_build_object('merchant_id', v_m_susp, 'name','z632 s','price', 5),
                                      v_dev_susp, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632N: suspended shop added a product: ' || v_err;
  -- and a staff member of the suspended shop cannot publish either
  BEGIN
    v_r := public.cashier_set_product_visible(gen_random_uuid(), true, v_dev_susp, v_secret);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'NOT_ALLOWED', '632N: suspended shop published: ' || v_err;

  -- ── 632O: the admin path still needs ORDER_DISPATCH ───────────────────
  PERFORM set_config('role','authenticated', true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_admin,'role','authenticated')::text, true);
  BEGIN
    v_r := public.merchant_dispatch_order_driver(v_o4);
    v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized to dispatch this order', '632O: view-only admin dispatched: ' || v_err;
  PERFORM set_config('role','none', true);
  INSERT INTO public.admin_permission_grants(admin_id, permission) VALUES (v_admin, 'ORDER_DISPATCH');
  PERFORM set_config('role','authenticated', true);
  v_r := public.merchant_dispatch_order_driver(v_o4);
  ASSERT COALESCE((v_r->>'ok')::boolean,false), '632O: ORDER_DISPATCH admin refused: ' || v_r::text;
  PERFORM set_config('role','none', true);

  -- ── 632P: grants ──────────────────────────────────────────────────────
  ASSERT NOT has_function_privilege('authenticated','public._cashier_order_dispatch_core(uuid)','EXECUTE'),
    '632P: clients can call the dispatch core';
  ASSERT NOT has_function_privilege('anon','public.cashier_dispatch_order(uuid,uuid,text)','EXECUTE'),
    '632P: anon can dispatch';
  ASSERT NOT has_function_privilege('anon','public.cashier_add_product(jsonb,uuid,text)','EXECUTE'),
    '632P: anon can add products';
  ASSERT has_function_privilege('authenticated','public.cashier_add_product(jsonb,uuid,text)','EXECUTE'),
    '632P: authenticated cannot add products';
  ASSERT has_function_privilege('authenticated','public.merchant_dispatch_order_driver(uuid)','EXECUTE'),
    '632P: the merchant driver lost its grant';

  PERFORM set_config('request.jwt.claims', '', true);
  RAISE NOTICE '632 platform actions: all assertions passed';
END
$$;
ROLLBACK;
