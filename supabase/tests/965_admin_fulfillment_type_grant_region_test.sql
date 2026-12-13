-- Run after migration 965.
-- A. Structural: the fulfillment-type setter checks MERCHANT_EDIT against the
--    store's region, and the region-less scope gate is gone.
-- B. Behavioural: an admin assigned to both regions, holding MERCHANT_EDIT for
--    region A only, is refused on the store in B and still flips the store in A.
--    Before 965 the permission check ran region-less, so any grant row counted
--    and B went through as well.
BEGIN;

DO $$
DECLARE
  d text := pg_get_functiondef('public.admin_set_merchant_fulfillment_type(uuid,text,text)'::regprocedure);
BEGIN
  IF position('admin_has_row_permission(''MERCHANT_EDIT'', public._merchant_region_id(p_merchant_id))' in d) = 0 THEN
    RAISE EXCEPTION '965: the setter does not check MERCHANT_EDIT against the store region';
  END IF;
  IF position('/* 965 */' in d) = 0 THEN
    RAISE EXCEPTION '965: the setter is not the 965 body';
  END IF;
  IF position('  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN' in d) > 0 THEN
    RAISE EXCEPTION '965: the region-less scope gate is still there';
  END IF;
  -- the dependency 965 declares: 655 owns the row helper and 655's rollback drops it,
  -- so a tree where it is missing has a setter that cannot authorize anyone.
  IF to_regprocedure('public.admin_has_row_permission(text,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '965: public.admin_has_row_permission(text,uuid,uuid) is missing, so the setter cannot authorize anyone';
  END IF;
END $$;

DO $$
DECLARE
  ow uuid := gen_random_uuid(); ad uuid := gen_random_uuid(); mu uuid := gen_random_uuid();
  ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid(); rc uuid := gen_random_uuid();
  ma uuid := gen_random_uuid(); mb uuid := gen_random_uuid(); mc uuid := gen_random_uuid();
  v jsonb;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,mu]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,ad,mu]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner'    WHERE id=ow;
  UPDATE public.users SET role='admin'    WHERE id=ad;
  UPDATE public.users SET role='merchant' WHERE id=mu;

  INSERT INTO public.regions(id,code,type,name_ar,name_en) VALUES
    (ra,'ZZ965A','area','965A','zz965A'),
    (rb,'ZZ965B','area','965B','zz965B'),
    (rc,'ZZ965C','area','965C','zz965C');

  -- A store's region comes from _merchant_region_id -> geo_region_for_point, so
  -- each fixture region gets one level-3 polygon, far from any real coverage
  -- (South Atlantic): the two points resolve HIGH and exactly to A / B.
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (ra,3,ST_Multi(ST_GeomFromText('POLYGON((-30.1 -30.1,-29.9 -30.1,-29.9 -29.9,-30.1 -29.9,-30.1 -30.1))',4326)),'zz965','zz965-a'),
    (rb,3,ST_Multi(ST_GeomFromText('POLYGON((-40.1 -40.1,-39.9 -40.1,-39.9 -39.9,-40.1 -39.9,-40.1 -40.1))',4326)),'zz965','zz965-b'),
    (rc,3,ST_Multi(ST_GeomFromText('POLYGON((-50.1 -50.1,-49.9 -50.1,-49.9 -49.9,-50.1 -49.9,-50.1 -50.1))',4326)),'zz965','zz965-c');

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
  -- In scope of BOTH regions, so the write-scope half of the gate passes for
  -- either store: the only thing that can refuse B is the grant's own region.
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES
    (ad,ra,'self'),(ad,rb,'self');
  -- MERCHANT_EDIT for region A only (it is not in the default admin set).
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (ad,'MERCHANT_EDIT',ra,ow);

  INSERT INTO public.merchants(id,owner_user_id,name,status,latitude,longitude) VALUES
    (ma,mu,'965 merchant A','active',-30.0,-30.0),
    (mb,mu,'965 merchant B','active',-40.0,-40.0),
    (mc,mu,'965 merchant C','active',-50.0,-50.0);

  ASSERT public._merchant_region_id(ma) = ra,
    '965: merchant A does not resolve to region A: ' || coalesce(public._merchant_region_id(ma)::text,'null');
  ASSERT public._merchant_region_id(mb) = rb,
    '965: merchant B does not resolve to region B: ' || coalesce(public._merchant_region_id(mb)::text,'null');
  ASSERT public._merchant_region_id(mc) = rc,
    '965: merchant C does not resolve to region C: ' || coalesce(public._merchant_region_id(mc)::text,'null');

  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);

  -- the region-less gate still sees the grant; the regional one does not
  ASSERT public.admin_has_permission('MERCHANT_EDIT'),
    '965: the region-less check no longer sees the region-A grant';
  ASSERT public.admin_has_permission('MERCHANT_EDIT', ra),
    '965: MERCHANT_EDIT missing for its own region A';
  ASSERT NOT public.admin_has_permission('MERCHANT_EDIT', rb),
    '965: MERCHANT_EDIT leaked into region B';

  -- B: refused
  BEGIN
    PERFORM public.admin_set_merchant_fulfillment_type(mb,'shipping','965 wrong region');
    RAISE EXCEPTION 'ZZ965a' USING ERRCODE='ZZ965';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'ZZ965%' THEN RAISE; END IF;
  END;

  PERFORM set_config('role','none',true);
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id=mb) = 'delivery',
    '965: the refused call changed the region-B store anyway';
  ASSERT NOT EXISTS (SELECT 1 FROM public.audit_log
                      WHERE action='MERCHANT_FULFILLMENT_TYPE_UPDATE' AND resource_id=mb::text),
    '965: the refused call wrote an audit row';

  -- C: a region the admin is not assigned to at all is refused by the scope
  -- half of the gate, which 965 keeps (regression guard for that half).
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.admin_set_merchant_fulfillment_type(mc,'shipping','965 out of scope');
    RAISE EXCEPTION 'ZZ965b' USING ERRCODE='ZZ965';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'ZZ965%' THEN RAISE; END IF;
  END;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id=mc) = 'delivery',
    '965: the out-of-scope call changed the region-C store anyway';

  -- A: allowed
  PERFORM set_config('role','authenticated',true);
  v := public.admin_set_merchant_fulfillment_type(ma,'shipping','965 own region');
  ASSERT v->>'fulfillment_type' = 'shipping', '965: the region-A store was refused: ' || v::text;

  PERFORM set_config('role','none',true);
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id=ma) = 'shipping',
    '965: the allowed change did not land';
  ASSERT (SELECT count(*) FROM public.audit_log
           WHERE action='MERCHANT_FULFILLMENT_TYPE_UPDATE' AND resource_id=ma::text AND actor=ad) = 1,
    '965: the allowed change is not audited';

  -- the refusal above is the grant's region, not a missing grant: an unscoped
  -- grant covers B for the same admin.
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES
    (ad,'MERCHANT_EDIT',ow);
  PERFORM set_config('role','authenticated',true);
  v := public.admin_set_merchant_fulfillment_type(mb,'shipping','965 unscoped grant');
  ASSERT v->>'fulfillment_type' = 'shipping', '965: an unscoped grant did not cover region B: ' || v::text;

  -- and C stays refused with the same unscoped grant in hand: its denial is the
  -- scope half, not the grant, which is the pair of states that tells the two
  -- halves of the gate apart.
  BEGIN
    PERFORM public.admin_set_merchant_fulfillment_type(mc,'shipping','965 out of scope, unscoped grant');
    RAISE EXCEPTION 'ZZ965c' USING ERRCODE='ZZ965';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'ZZ965%' THEN RAISE; END IF;
  END;
  PERFORM set_config('role','none',true);
  ASSERT (SELECT fulfillment_type FROM public.merchants WHERE id=mc) = 'delivery',
    '965: the out-of-scope store changed once an unscoped grant existed, so its earlier refusal was the grant, not the scope';

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;

SELECT 'PASS965: the fulfillment setter refuses a store outside the grant''s region, and allows one inside it' result;
ROLLBACK;
