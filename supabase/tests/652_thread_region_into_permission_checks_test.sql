-- Run after migration 652.
-- A. Structural: every patched policy and function now passes a region to the
--    permission check, and the marker count matches.
-- B. Behavioural (#1470): the argument has to be the ROW's region, not just
--    any region. An admin holding ORDER_CANCEL only for region A, and in
--    scope of both A and B, is refused on an order whose merchant sits in B
--    and still cancels the one in A. Before 652 the check ran region-less, so
--    any grant row counted and B went through as well.
BEGIN;

DO $$
DECLARE
  r record;
  d text;
  n int;
BEGIN
  -- policies: the two-argument form is present, the single-argument form is gone
  FOR r IN
    SELECT tablename, policyname, COALESCE(qual,'') || COALESCE(with_check,'') AS txt
      FROM pg_policies
     WHERE schemaname = 'public'
       AND (tablename, policyname) IN (
         ('delivery_zones','delivery_zones admin manage'),
         ('merchant_payment_accounts','merchant_payment_accounts_select'),
         ('merchants','merchants admin update'),
         ('offers','offers admin manage'),
         ('order_deposit_terms','order_deposit_terms_select'),
         ('order_items','order_items_select_admin'),
         ('order_payments','order_payments_select'),
         ('orders','Admins can update any order'),
         ('orders','Admins can view all orders'),
         ('rides','rides_select_scoped_admin'))
  LOOP
    -- 655 moves every region-passing policy check to admin_has_row_permission,
    -- so either helper satisfies "has a region argument" here; the single
    -- argument (region-less) form of either is what this test forbids.
    IF r.txt ~ 'admin_has_(row_)?permission\(''[A-Z_]+''::text\)' THEN
      RAISE EXCEPTION '652: policy %.% still has a region-less permission call', r.tablename, r.policyname;
    END IF;
    IF r.txt !~ 'admin_has_(row_)?permission\(''[A-Z_]+''::text, ' THEN
      RAISE EXCEPTION '652: policy %.% has no region argument', r.tablename, r.policyname;
    END IF;
  END LOOP;
  GET DIAGNOSTICS n = ROW_COUNT;

  -- functions: marker present, no region-less call left in the patched ones
  FOREACH d IN ARRAY ARRAY[
    'public.cancel_order(uuid,text)',
    'public.get_order_invoice(uuid)',
    'public.merchant_dispatch_order_driver(uuid)',
    'public.merchant_reject_order(uuid,text)',
    'public.merchant_statement(uuid,date,date,integer,integer)',
    'public.order_chat_join_admin(uuid)',
    'public.order_payment_summary(uuid)',
    'public.update_order_status(uuid,text)',
    'public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)',
    'public.admin_update_delivery_status(uuid,text,text)']
  LOOP
    -- A list member that no longer resolves used to make every check below
    -- evaluate to NULL and skip its RAISE: the guard read as protection while
    -- checking nothing. A dead signature is now a failure in itself.
    IF to_regprocedure(d) IS NULL THEN
      RAISE EXCEPTION '652: % does not exist (guard list names a signature the chain no longer has)', d;
    END IF;
    IF position('/* 652 */' in pg_get_functiondef(to_regprocedure(d))) = 0 THEN
      RAISE EXCEPTION '652: % is not patched', d;
    END IF;
    -- #1505 / #1506: a region-less call spelled with a literal NULL argument is
    -- the same hole as the one-argument form, whichever helper carries it (655
    -- moved the policies to admin_has_row_permission) and however the NULL is
    -- typed.
    IF pg_get_functiondef(to_regprocedure(d))
         ~ 'admin_has_(row_)?permission\(''[A-Z_]+''(::text)?,[[:space:]]*NULL(::uuid)?\)' THEN
      RAISE EXCEPTION '652: % still passes a literal NULL region', d;
    END IF;
  END LOOP;
  IF pg_get_functiondef('public.cancel_order(uuid,text)'::regprocedure) ~ 'admin_has_permission\(''ORDER_CANCEL''\)' THEN
    RAISE EXCEPTION '652: cancel_order still has a region-less call';
  END IF;
  IF pg_get_functiondef('public.update_order_status(uuid,text)'::regprocedure) ~ 'admin_has_permission\(''ORDER_(MANAGE|CANCEL)''\)' THEN
    RAISE EXCEPTION '652: update_order_status still has a region-less call';
  END IF;
END $$;

ROLLBACK;

-- ---------------------------------------------------------------------------
-- B. Behavioural: the region passed is the row's region (#1470).
-- Fixtures are synthetic and the whole block rolls back.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid(); ad uuid := gen_random_uuid();
  cu uuid := gen_random_uuid(); mu uuid := gen_random_uuid();
  ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid();
  ma uuid := gen_random_uuid(); mb uuid := gen_random_uuid();
  oa uuid := gen_random_uuid(); ob uuid := gen_random_uuid();
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,cu,mu]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,ad,cu,mu]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner'    WHERE id=ow;
  UPDATE public.users SET role='admin'    WHERE id=ad;
  UPDATE public.users SET role='merchant' WHERE id=mu;

  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES
    (ra,'ZZ652A','area','652A','zz652A'),
    (rb,'ZZ652B','area','652B','zz652B');

  -- A merchant's region comes from _merchant_region_id -> geo_region_for_point,
  -- so each fixture region gets one level-3 polygon, far from any real
  -- coverage (open water): the points resolve HIGH and exactly to A / B.
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (ra,3,ST_Multi(ST_GeomFromText('POLYGON((9.9 9.9,10.1 9.9,10.1 10.1,9.9 10.1,9.9 9.9))',4326)),'zz652','zz652-a'),
    (rb,3,ST_Multi(ST_GeomFromText('POLYGON((19.9 19.9,20.1 19.9,20.1 20.1,19.9 20.1,19.9 19.9))',4326)),'zz652','zz652-b');

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
  -- In scope of BOTH regions, so the write-scope half of cancel_order's gate
  -- passes for either order: the only thing that can refuse B is the
  -- permission's own region.
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES
    (ad,ra,'self'),(ad,rb,'self');
  -- ORDER_CANCEL for region A only (it is not in the default admin set).
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (ad,'ORDER_CANCEL',ra,ow);

  INSERT INTO public.merchants(id,owner_user_id,name,status,latitude,longitude) VALUES
    (ma,mu,'652 merchant A','active',10.0,10.0),
    (mb,mu,'652 merchant B','active',20.0,20.0);
  INSERT INTO public.orders(id,user_id,merchant_id,status,subtotal,total_amount,delivery_latitude,delivery_longitude) VALUES
    (oa,cu,ma,'pending',10,10,10.0,10.0),
    (ob,cu,mb,'pending',10,10,20.0,20.0);

  ASSERT public._merchant_region_id(ma) = ra,
    '652B: merchant A does not resolve to region A: ' || coalesce(public._merchant_region_id(ma)::text,'null');
  ASSERT public._merchant_region_id(mb) = rb,
    '652B: merchant B does not resolve to region B: ' || coalesce(public._merchant_region_id(mb)::text,'null');

  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);

  -- the permission itself: yes for A, no for B
  ASSERT public.admin_has_permission('ORDER_CANCEL', ra),
    '652B: ORDER_CANCEL missing for its own region A';
  ASSERT NOT public.admin_has_permission('ORDER_CANCEL', rb),
    '652B: ORDER_CANCEL leaked into region B';

  -- the RPC: B refused, A still cancels
  v := public.cancel_order(ob, '652 wrong region');
  ASSERT v->>'code' = 'FORBIDDEN', '652B: region-B order was cancelled: ' || v::text;
  v := public.cancel_order(oa, '652 own region');
  ASSERT (v->>'ok')::boolean, '652B: region-A order was refused: ' || v::text;

  -- and the refusal above is the region, not a missing grant: an unscoped
  -- grant lets the same admin cancel in B.
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES
    (ad,'ORDER_CANCEL',ow);
  PERFORM set_config('role','authenticated',true);
  v := public.cancel_order(ob, '652 unscoped grant');
  ASSERT (v->>'ok')::boolean, '652B: an unscoped grant did not cover region B: ' || v::text;

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;
ROLLBACK;
