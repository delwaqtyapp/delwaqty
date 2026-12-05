-- Run after migration 813. Fixtures rolled back.
-- Verifies workstream E (791):
--   L.  admin_order_list: a non-admin is refused (42501); an admin in scope sees
--       the order and the status filter works; an admin assigned outside the
--       order's region sees nothing.
--   D.  admin_order_detail: NOT_FOUND for an out-of-scope admin, and the order,
--       its ride, its offers and its audit rows for an in-scope admin.
--   C.  admin_force_cancel_order: MISSING_REASON, FORBIDDEN without
--       ORDER_CANCEL, TERMINAL_STATE on a closed order, and the positive path -
--       the order is cancelled through cancel_order, the ride follows, and the
--       audit row records the admin, the reason and what the finalizer did.
--   R.  admin_reassign_order_delivery: MISSING_REASON, FORBIDDEN without
--       ORDER_DISPATCH, RIDE_TERMINAL on a completed ride, SAME_DRIVER, and the
--       positive path - the ride moves, the order's driver follows through
--       sync_linked_delivery_order, both captains are notified, audit written.
--   O.  admin_order_delivery_offers: refused for a non-admin and for an
--       out-of-scope admin, and returns the captain names for an in-scope admin.
--   W.  The owner passes every check without holding any grant, which is the
--       standing requirement on the owner account.
-- Scope note: the fixture merchants carry no pin, so _merchant_region_id is
-- NULL. The orders RLS policy (361:5509, region-threaded by 652) is
-- admin_has_permission('ORDER_VIEW', _merchant_region_id(...))
-- AND _admin_write_scope(_merchant_region_id(...)), and _admin_write_scope(NULL)
-- returns false for everyone but the owner or a country admin (356:74-76:
-- "entity region unknown: owner/country only"). _merchant_region_id does NOT
-- map an unknown region to the root; _ops_scope_region does, and the write
-- RPCs use that one. So:
--   * ac is a country admin (scope 'descendants' on the parentless root
--     region), which is the only shape that can read a pinless merchant's
--     orders through RLS. The fixture passes scope explicitly: 860 changed
--     the column default from 'descendants' to 'self', so a bare insert no
--     longer produces a country admin.
--   * av (root region, scope 'self') and ar (child region, scope 'self') are
--     region-scoped admins and see ZERO rows for these orders. That is pinned
--     below as the real rule, not as a region mismatch.
-- Geospatial resolution itself is covered by 356/358.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

CREATE FUNCTION pg_temp.as_super() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $f$;

-- Runs a statement that MUST fail with the expected SQLSTATE.
CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501') RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

DO $$
DECLARE
  o    uuid := gen_random_uuid();  -- owner
  ac   uuid := gen_random_uuid();  -- root-scope admin, full grants
  av   uuid := gen_random_uuid();  -- root-scope admin, ORDER_VIEW only
  ar   uuid := gen_random_uuid();  -- child-region admin, full grants (out of scope)
  cx   uuid := gen_random_uuid();  -- customer, never an admin
  mu   uuid := gen_random_uuid();  -- merchant owner
  du1  uuid := gen_random_uuid();  -- captain one (user)
  du2  uuid := gen_random_uuid();  -- captain two (user)
  d1   uuid := gen_random_uuid();
  d2   uuid := gen_random_uuid();
  m1   uuid := gen_random_uuid();
  root_r uuid;
  child_r uuid := gen_random_uuid();
  ord1 uuid := gen_random_uuid();
  ord2 uuid := gen_random_uuid();
  ord3 uuid := gen_random_uuid();
  ord4 uuid := gen_random_uuid();
  ord5 uuid := gen_random_uuid();
  ride1 uuid := gen_random_uuid();
  ride3 uuid := gen_random_uuid();
  ride4 uuid := gen_random_uuid();
  ride5 uuid := gen_random_uuid();
  v_res jsonb;
  v_n int;
  v_cnt bigint;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(ac,ac::text||'@example.invalid'),
    (av,av::text||'@example.invalid'),(ar,ar::text||'@example.invalid'),
    (cx,cx::text||'@example.invalid'),(mu,mu::text||'@example.invalid'),
    (du1,du1::text||'@example.invalid'),(du2,du2::text||'@example.invalid');
  -- handle_new_user creates the public.users row as 'customer'; roles are set
  -- with an explicit UPDATE, never by relying on the insert.
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
     WHERE id IN (o,ac,av,ar,cx,mu,du1,du2)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id IN (ac,av,ar);

  IF NOT public._is_owner_uid(o) THEN
    RAISE EXCEPTION '813 fixture: o must be the owner';
  END IF;

  SELECT r.id INTO root_r FROM public.regions r
   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF root_r IS NULL THEN
    RAISE EXCEPTION '813 fixture: the database must have a root region';
  END IF;
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id)
    VALUES (child_r,'T813-C','governorate','اختبار ٧٩٢',root_r);

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by)
    VALUES (ac,o,true,o),(av,o,true,o),(ar,o,true,o);
  -- scope is explicit: 860 made the column default 'self', and only
  -- 'descendants' on a parentless region makes a country admin
  -- (_is_country_admin_uid, 356:31-43), which is what _admin_write_scope(NULL)
  -- requires.
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by)
    VALUES (ac,root_r,'descendants',o),(av,root_r,'self',o),(ar,child_r,'self',o);
  IF NOT public._is_country_admin_uid(ac) THEN
    RAISE EXCEPTION '813 fixture: ac must be a country admin, or a pinless merchant hides its orders from him';
  END IF;
  -- Unscoped grants: the region gate under test is _admin_write_scope, not the
  -- grant's own region.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (ac,'ORDER_VIEW',NULL,o),(ac,'ORDER_CANCEL',NULL,o),(ac,'ORDER_DISPATCH',NULL,o),
    (av,'ORDER_VIEW',NULL,o),
    (ar,'ORDER_VIEW',NULL,o),(ar,'ORDER_CANCEL',NULL,o),(ar,'ORDER_DISPATCH',NULL,o);
  -- _is_active_admin_uid reads admin_management.is_active, so this guard has to
  -- run after that row exists. Above the insert it only proved the fixture's
  -- own ordering; here it proves the admin the negative cases rely on.
  IF NOT public._is_active_admin_uid(ac) THEN
    RAISE EXCEPTION '813 fixture: ac must be an active admin before any negative assertion';
  END IF;

  -- merchants_status_check allows pending/active/suspended/rejected; 'approved'
  -- is not a merchant status, it is an approval outcome.
  INSERT INTO public.merchants(id,owner_user_id,name,status) VALUES (m1,mu,'متجر ٧٩٢','active');
  INSERT INTO public.drivers(id,user_id,full_name,phone,is_verified)
    VALUES (d1,du1,'Captain One','+201000000001',true),
           (d2,du2,'Captain Two','+201000000002',true);

  INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,payment_method,
                            subtotal,total_amount,dispatch_status,delivery_address,
                            delivery_latitude,delivery_longitude)
  VALUES
    (ord1,cx,m1,'preparing','pending','cash',100,110,'ASSIGNED','١ شارع الاختبار',30.0444,31.2357),
    (ord2,cx,m1,'cancelled','pending','cash',100,110,'PENDING_DISPATCH','١ شارع الاختبار',30.0444,31.2357),
    (ord3,cx,m1,'ready','pending','cash',100,110,'ASSIGNED','١ شارع الاختبار',30.0444,31.2357),
    (ord4,cx,m1,'ready','pending','cash',100,110,'ASSIGNED','١ شارع الاختبار',30.0444,31.2357),
    (ord5,cx,m1,'preparing','pending','cash',100,110,'ASSIGNED','١ شارع الاختبار',30.0444,31.2357);

  INSERT INTO public.rides(id,order_id,rider_id,driver_id,driver_name,merchant_id,status,
                           pickup_latitude,pickup_longitude,dropoff_latitude,dropoff_longitude)
  VALUES
    (ride1,ord1,cx,d1,'Captain One',m1,'arrived',30.0444,31.2357,30.0500,31.2400),
    (ride3,ord3,cx,d1,'Captain One',m1,'arrived',30.0444,31.2357,30.0500,31.2400),
    (ride4,ord4,cx,d1,'Captain One',m1,'completed',30.0444,31.2357,30.0500,31.2400),
    (ride5,ord5,cx,d1,'Captain One',m1,'arrived',30.0444,31.2357,30.0500,31.2400);

  INSERT INTO public.ride_requests(ride_id,driver_id,status)
    VALUES (ride1,d1,'accepted'),(ride1,d2,'offered');

  -- ===================== L. admin_order_list =====================
  PERFORM pg_temp.as_user(cx);
  PERFORM pg_temp.must_fail('SELECT public.admin_order_list()', '813 L1 non-admin list', '42501');
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_order_list(p_status => 'preparing');
  IF (v_res ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '813 L2: in-scope admin list must succeed, got %', v_res;
  END IF;
  IF (v_res ->> 'total')::int <> 2 THEN
    RAISE EXCEPTION '813 L2: two preparing orders expected, got %', v_res ->> 'total';
  END IF;
  IF NOT (v_res -> 'rows') @> jsonb_build_array(jsonb_build_object('id', ord1)) THEN
    RAISE EXCEPTION '813 L2: ord1 must be in the preparing list';
  END IF;
  IF (public.admin_order_list(p_status => 'preparing') ->> 'total')::int
     <> (SELECT count(*) FROM public.orders WHERE status='preparing') THEN
    RAISE EXCEPTION '813 L2: list total must match the rows the caller can see';
  END IF;
  PERFORM pg_temp.as_super();

  -- L3 pins the rule the fixture used to get wrong: an order whose merchant has
  -- no pin resolves to no region, and _admin_write_scope(NULL) is owner/country
  -- only. A region-scoped admin sees nothing here even when he is assigned to
  -- the root region itself, which is the case for av below.
  PERFORM pg_temp.as_user(ar);
  v_res := public.admin_order_list();
  IF (v_res ->> 'total')::int <> 0 THEN
    RAISE EXCEPTION '813 L3: a region-scoped admin must see no pinless-merchant orders, got %', v_res ->> 'total';
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(av);
  v_res := public.admin_order_list();
  IF (v_res ->> 'total')::int <> 0 THEN
    RAISE EXCEPTION '813 L3b: ORDER_VIEW on the root region is still not enough for a pinless merchant, got %', v_res ->> 'total';
  END IF;
  PERFORM pg_temp.as_super();

  -- ===================== D. admin_order_detail =====================
  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_order_detail(ord1);
  IF (v_res ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '813 D1: in-scope detail must succeed, got %', v_res;
  END IF;
  IF (v_res -> 'order' ->> 'id') <> ord1::text THEN
    RAISE EXCEPTION '813 D1: detail must return ord1';
  END IF;
  IF (v_res -> 'ride' ->> 'id') <> ride1::text THEN
    RAISE EXCEPTION '813 D1: detail must return the linked ride';
  END IF;
  IF jsonb_array_length(v_res -> 'offers') <> 2 THEN
    RAISE EXCEPTION '813 D1: two offers expected, got %', jsonb_array_length(v_res -> 'offers');
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ar);
  v_res := public.admin_order_detail(ord1);
  IF (v_res ->> 'ok')::boolean IS NOT FALSE OR (v_res ->> 'code') <> 'NOT_FOUND' THEN
    RAISE EXCEPTION '813 D2: out-of-scope detail must be NOT_FOUND, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  -- ===================== O. admin_order_delivery_offers =====================
  PERFORM pg_temp.as_user(cx);
  PERFORM pg_temp.must_fail('SELECT * FROM public.admin_order_delivery_offers(' || quote_literal(ord1::text) || ')', '813 O1 non-admin offers', '42501');
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ar);
  PERFORM pg_temp.must_fail('SELECT * FROM public.admin_order_delivery_offers(' || quote_literal(ord1::text) || ')', '813 O2 out-of-scope offers', '42501');
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ac);
  SELECT count(*), count(*) FILTER (WHERE captain_name IS NULL)
    INTO v_cnt, v_n
    FROM public.admin_order_delivery_offers(ord1);
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION '813 O3: in-scope admin must see two offers, got %', v_cnt;
  END IF;
  IF v_n <> 0 THEN
    RAISE EXCEPTION '813 O3: every offer must carry the captain name, % missing', v_n;
  END IF;
  PERFORM pg_temp.as_super();

  -- ===================== C. admin_force_cancel_order =====================
  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_force_cancel_order(ord1, '  ');
  IF (v_res ->> 'code') <> 'MISSING_REASON' THEN
    RAISE EXCEPTION '813 C1: a blank reason must be MISSING_REASON, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(av);
  v_res := public.admin_force_cancel_order(ord1, 'بدون صلاحية');
  IF (v_res ->> 'code') <> 'FORBIDDEN' THEN
    RAISE EXCEPTION '813 C2: an admin without ORDER_CANCEL must be FORBIDDEN, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_force_cancel_order(ord2, 'ملغي أصلا');
  IF (v_res ->> 'code') <> 'TERMINAL_STATE' THEN
    RAISE EXCEPTION '813 C3: an already-cancelled order must be TERMINAL_STATE, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_force_cancel_order(ord1, 'العميل اشتكى من تأخير');
  IF (v_res ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '813 C4: force-cancel must succeed for an in-scope admin, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  IF (SELECT status FROM public.orders WHERE id=ord1) <> 'cancelled' THEN
    RAISE EXCEPTION '813 C4: the order must be cancelled';
  END IF;
  IF (SELECT status FROM public.rides WHERE id=ride1) <> 'cancelled' THEN
    RAISE EXCEPTION '813 C4: the linked ride must be cancelled by the finalizer';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.audit_log
   WHERE action='ORDER_FORCE_CANCEL' AND resource='order' AND resource_id=ord1::text
     AND actor=ac AND reason='العميل اشتكى من تأخير'
     AND (after ? 'refunded') AND (after ? 'restocked') AND (after ? 'ride_status');
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '813 C4: exactly one audit row with the admin, the reason and the finalizer outcome was expected, got %', v_cnt;
  END IF;

  -- ===================== R. admin_reassign_order_delivery =====================
  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_reassign_order_delivery(ord3, d2, '');
  IF (v_res ->> 'code') <> 'MISSING_REASON' THEN
    RAISE EXCEPTION '813 R1: a blank reason must be MISSING_REASON, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(av);
  v_res := public.admin_reassign_order_delivery(ord3, d2, 'بدون صلاحية');
  IF (v_res ->> 'code') <> 'FORBIDDEN' THEN
    RAISE EXCEPTION '813 R2: an admin without ORDER_DISPATCH must be FORBIDDEN, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_reassign_order_delivery(ord4, d2, 'توصيل مكتمل');
  IF (v_res ->> 'code') <> 'RIDE_TERMINAL' THEN
    RAISE EXCEPTION '813 R3: a completed ride must be RIDE_TERMINAL, got %', v_res;
  END IF;
  v_res := public.admin_reassign_order_delivery(ord3, d1, 'نفس الكابتن');
  IF (v_res ->> 'code') <> 'SAME_DRIVER' THEN
    RAISE EXCEPTION '813 R4: reassigning to the same captain must be SAME_DRIVER, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(ac);
  v_res := public.admin_reassign_order_delivery(ord3, d2, 'الكابتن الأول تعب');
  IF (v_res ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '813 R5: reassign must succeed, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  IF (SELECT driver_id FROM public.rides WHERE id=ride3) <> d2 THEN
    RAISE EXCEPTION '813 R5: the ride must carry the new captain';
  END IF;
  IF (SELECT status FROM public.rides WHERE id=ride3) <> 'matched' THEN
    RAISE EXCEPTION '813 R5: the ride must be matched after reassign';
  END IF;
  IF (SELECT driver_id FROM public.orders WHERE id=ord3) <> d2 THEN
    RAISE EXCEPTION '813 R5: sync_linked_delivery_order must copy the captain onto the order';
  END IF;
  SELECT count(*) INTO v_cnt FROM public.notifications
   WHERE data ->> 'order_id' = ord3::text
     AND data ->> 'event' IN ('order_reassigned_away','order_reassigned_to');
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION '813 R5: both captains must be notified, got % rows', v_cnt;
  END IF;
  SELECT count(*) INTO v_cnt FROM public.audit_log
   WHERE action='ORDER_REASSIGN' AND resource='order' AND resource_id=ord3::text
     AND actor=ac AND reason='الكابتن الأول تعب';
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '813 R5: exactly one reassign audit row expected, got %', v_cnt;
  END IF;

  -- ===================== W. the owner passes everything =====================
  PERFORM pg_temp.as_user(o);
  v_res := public.admin_force_cancel_order(ord5, 'قرار المالك');
  IF (v_res ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '813 W1: the owner must force-cancel without any grant, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  PERFORM pg_temp.as_user(o);
  v_res := public.admin_order_list();
  IF (v_res ->> 'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '813 W2: the owner must list orders, got %', v_res;
  END IF;
  PERFORM pg_temp.as_super();

  RAISE NOTICE '813 admin order recovery: all assertions passed';
END $$;

ROLLBACK;
