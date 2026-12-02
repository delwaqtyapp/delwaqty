-- 613: merchant order RPC permission gates (audit C2). Synthetic fixtures,
-- transaction-wrapped: every fixture and effect rolls back.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); ad uuid := gen_random_uuid();
  mu uuid := gen_random_uuid(); cu uuid := gen_random_uuid();
  mid uuid := gen_random_uuid();
  o1 uuid := gen_random_uuid(); o2 uuid := gen_random_uuid();
  o3 uuid := gen_random_uuid(); o4 uuid := gen_random_uuid();
  root uuid; v jsonb; v_err text;
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;
  INSERT INTO auth.users(id,email) SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,mu,cu]) z;
  INSERT INTO public.users(id,email,role) SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,ad,mu,cu]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id=ad;
  UPDATE public.users SET role='merchant' WHERE id=mu;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (ad,root,'descendants');
  INSERT INTO public.merchants(id,owner_user_id,name,status,latitude,longitude) VALUES (mid,mu,'613 merchant','active',30.0,31.0);
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount,delivery_latitude,delivery_longitude)
    VALUES (o1,cu,mid,'pending',10,10,30.1,31.1),
           (o2,cu,mid,'pending',10,10,30.1,31.1),
           (o3,cu,mid,'pending',10,10,30.1,31.1),
           (o4,cu,mid,'pending',10,10,30.1,31.1);

  -- 613A: a view-only regional admin cannot reject.
  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o1, 'no thanks');
  ASSERT v->>'code' = 'FORBIDDEN', '613A: view-only admin rejected: ' || v::text;

  -- 613B: a view-only admin cannot dispatch (exception path).
  v_err := NULL;
  BEGIN PERFORM public.merchant_dispatch_order_driver(o1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized to dispatch this order', '613B: view-only admin dispatched: ' || coalesce(v_err,'null');

  -- 613C: ORDER_MANAGE covers neither rejection nor dispatch.
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (ad,'ORDER_MANAGE');
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o1, 'no thanks');
  ASSERT v->>'code' = 'FORBIDDEN', '613C: ORDER_MANAGE admin rejected: ' || v::text;
  v_err := NULL;
  BEGIN PERFORM public.merchant_dispatch_order_driver(o1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized to dispatch this order', '613C: ORDER_MANAGE admin dispatched: ' || coalesce(v_err,'null');

  -- 613D: ORDER_DISPATCH allows dispatch but not rejection.
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (ad,'ORDER_DISPATCH');
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_dispatch_order_driver(o3);
  ASSERT (v->>'ok')::boolean, '613D: ORDER_DISPATCH admin could not dispatch: ' || v::text;
  v := public.merchant_reject_order(o1, 'no thanks');
  ASSERT v->>'code' = 'FORBIDDEN', '613D: ORDER_DISPATCH admin rejected: ' || v::text;

  -- 613E: with ORDER_CANCEL added, the admin can reject.
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (ad,'ORDER_CANCEL');
  PERFORM set_config('role','authenticated',true);
  v := public.merchant_reject_order(o2, 'no thanks');
  ASSERT (v->'ok')::boolean, '613E: ORDER_CANCEL admin could not reject: ' || v::text;

  -- 613F: the real merchant owner path is unchanged (no permissions needed).
  PERFORM set_config('request.jwt.claim.sub', mu::text, true);
  v := public.merchant_reject_order(o4, 'no thanks');
  ASSERT (v->'ok')::boolean, '613F: merchant owner could not reject: ' || v::text;
  v := public.merchant_dispatch_order_driver(o4);
  ASSERT v->>'code' IS DISTINCT FROM 'FORBIDDEN', '613F: merchant owner dispatch blocked: ' || v::text;

  -- 613G: a stranger is still forbidden on both.
  PERFORM set_config('request.jwt.claim.sub', cu::text, true);
  v := public.merchant_reject_order(o1, 'x');
  ASSERT v->>'code' = 'FORBIDDEN', '613G: stranger rejected: ' || v::text;
  v_err := NULL;
  BEGIN PERFORM public.merchant_dispatch_order_driver(o1); v_err := 'NO_ERROR';
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; END;
  ASSERT v_err = 'Not authorized to dispatch this order', '613G: stranger dispatched: ' || coalesce(v_err,'null');

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;
ROLLBACK;
