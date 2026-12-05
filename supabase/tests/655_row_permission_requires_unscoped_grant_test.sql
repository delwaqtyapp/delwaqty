-- Run after migration 655.
-- A. Semantics of admin_has_row_permission: a row whose region cannot be
--    resolved never accepts a region-scoped grant, and never the default
--    matrix; an unscoped grant still does, and a country-level admin keeps
--    working through the root region.
-- B. Structural: no policy is left passing a region to the old call, and the
--    10 RPCs 652 converted use the row helper.
--
-- The semantics are asserted on the helper rather than on a row because every
-- policy that passes a row region also pairs it with _admin_write_scope, which
-- already refuses a regional admin when that region is NULL. A row-level read
-- would therefore pass before and after 655 and prove nothing; the helper is
-- what 655 introduces, and B pins that nothing was left on the old call.
BEGIN;
DO $$
DECLARE
  ow uuid := gen_random_uuid();
  ad uuid := gen_random_uuid();   -- regional admin, region A only
  ca uuid := gen_random_uuid();   -- country-level admin (root, descendants)
  ua uuid := gen_random_uuid();   -- admin with no region assignment
  pl uuid := gen_random_uuid();   -- plain member
  root uuid; ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid();
BEGIN
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'no root region'; END IF;

  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,ad,ca,ua,pl]) z;
  INSERT INTO public.users(id,email,role)
    SELECT z, z::text||'@example.invalid','customer' FROM unnest(ARRAY[ow,ad,ca,ua,pl]) z
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=ow;
  UPDATE public.users SET role='admin' WHERE id IN (ad,ca,ua);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true),(ca,ow,true);

  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES
    (ra,'ZZ655A','area','655A','zz655A',root),
    (rb,'ZZ655B','area','655B','zz655B',root);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES
    (ad,ra,'self'),(ca,root,'descendants');
  -- ORDER_CANCEL is not in the default matrix (649 dropped ADMIN_CREATE too),
  -- so a grant is the only way either admin can hold it.
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (ad,'ORDER_CANCEL',ra,ow);

  PERFORM set_config('request.jwt.claim.sub', ad::text, true);
  PERFORM set_config('role','authenticated',true);

  -- A1: a regional admin's scoped grant does not reach an unresolved row...
  ASSERT NOT public.admin_has_row_permission('ORDER_CANCEL', NULL),
    '655: a region-scoped grant passed an unresolved row';
  -- ...while its own region still works, and another region still does not
  ASSERT public.admin_has_row_permission('ORDER_CANCEL', ra),
    '655: the scoped grant lost its own region';
  ASSERT NOT public.admin_has_row_permission('ORDER_CANCEL', rb),
    '655: the scoped grant passed another region';
  -- the coarse region-less gate is deliberately unchanged (dashboard/money
  -- RPCs call it that way); 655 only changes the row-level path
  ASSERT public.has_permission('ORDER_CANCEL'),
    '655: the coarse region-less gate changed';

  -- A2: an unscoped grant does reach it
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES (ad,'ORDER_CANCEL',ow);
  PERFORM set_config('role','authenticated',true);
  ASSERT public.admin_has_row_permission('ORDER_CANCEL', NULL),
    '655: an unscoped grant did not reach an unresolved row';

  -- A3: a country admin keeps root authority: defaults at the root, and a grant
  -- scoped at the root counts; a non-default permission without a grant does not
  PERFORM set_config('request.jwt.claim.sub', ca::text, true);
  ASSERT public.admin_has_row_permission('ORDER_VIEW', NULL),
    '655: a country admin lost a default permission on an unresolved row';
  ASSERT NOT public.admin_has_row_permission('ORDER_CANCEL', NULL),
    '655: a country admin got a non-default permission without a grant';
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES
    (ca,'ORDER_CANCEL',root,ow);
  PERFORM set_config('role','authenticated',true);
  ASSERT public.admin_has_row_permission('ORDER_CANCEL', NULL),
    '655: a root-scoped grant did not reach an unresolved row';

  -- A4: an admin with no region assignment has no footprint, even with an
  -- unscoped grant (same rule as has_permission)
  PERFORM set_config('role','none',true);
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ua,ow,true);
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES (ua,'ORDER_VIEW',ow);
  PERFORM set_config('request.jwt.claim.sub', ua::text, true);
  PERFORM set_config('role','authenticated',true);
  ASSERT NOT public.admin_has_row_permission('ORDER_VIEW', NULL),
    '655: an unassigned admin passed the row check';

  -- A5: a plain member has nothing
  PERFORM set_config('request.jwt.claim.sub', pl::text, true);
  ASSERT NOT public.admin_has_row_permission('ORDER_VIEW', NULL),
    '655: a non-admin passed the row check';

  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
END $$;

-- B1: no policy still passes a region to the old call. Literal NULL arguments
-- are coarse checks and are expected to stay.
DO $$
DECLARE r record; t text;
BEGIN
  FOR r IN
    SELECT tablename, policyname, COALESCE(qual,'') || ' ' || COALESCE(with_check,'') AS txt
      FROM pg_policies WHERE schemaname = 'public'
  LOOP
    t := replace(r.txt, ', NULL', '');
    IF t ~ 'admin_has_permission\((''[A-Za-z_]+''(::text)?), '
       OR t ~ '[^_]has_permission\((''[A-Za-z_]+''(::text)?), ' THEN
      RAISE EXCEPTION '655: policy %.% still passes a region to the old call', r.tablename, r.policyname;
    END IF;
  END LOOP;
END $$;

-- B2: the 10 RPCs 652 converted use the row helper
DO $$
DECLARE d text;
BEGIN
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
    -- A dead signature here used to skip the check silently: to_regprocedure
    -- returns NULL, position(...) returns NULL, and the RAISE never runs.
    IF to_regprocedure(d) IS NULL THEN
      RAISE EXCEPTION '655: % does not exist (guard list names a signature the chain no longer has)', d;
    END IF;
    IF position('admin_has_row_permission(' in pg_get_functiondef(to_regprocedure(d))) = 0 THEN
      RAISE EXCEPTION '655: % does not use the row helper', d;
    END IF;
  END LOOP;
END $$;

ROLLBACK;
