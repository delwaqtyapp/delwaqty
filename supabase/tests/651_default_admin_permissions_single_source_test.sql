-- Run after migration 651. Fixtures rolled back.
--   A. the flat 22-code list is gone (877), and every code the ladder hands out
--      is a code the gate knows. Before 877 this section asserted the flat list
--      itself: 22 codes, no ADMIN_CREATE. 877 removed the function, so what is
--      worth asserting now is that it stays removed and the ladder stays valid.
--   B. get_admin_permissions for an active admin lists the ladder's set for his
--      level, and nothing above it (display matches what has_permission grants).
--      Before 875 (December 5, 2026) B asserted the flat 22-code list, because
--      every active admin held all 22 from _default_admin_permissions(). 875
--      replaced that list with a ladder by level, so the expectation moved with
--      the contract: the set is now the level's own, and no level carries an
--      appointing code.
--   C. get_permission_matrix: admins only, 49 codes, owner_only split right.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  d text[];
  c text;
  j jsonb;
  ok boolean;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),(c1,c1::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,c1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES (r1,'T651-1','city','اختبار',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (a1,r1,o,'descendants');

  -- A. the flat list is gone (877), and the ladder is the only source.
  IF to_regprocedure('public._default_admin_permissions()') IS NOT NULL THEN
    RAISE EXCEPTION '651 A: the flat default list must stay gone (877)';
  END IF;
  FOREACH c IN ARRAY public._level_default_permissions('country') LOOP
    IF NOT public._valid_permission(c) THEN
      RAISE EXCEPTION '651 A: level code % is not a valid permission', c;
    END IF;
  END LOOP;
  IF 'ADMIN_CREATE' = ANY(public._level_default_permissions('country')) THEN
    RAISE EXCEPTION '651 A: ADMIN_CREATE must not be a default (649)';
  END IF;

  -- B. the admin sees exactly his level's set as effective.
  --    A city assignment sits at the center level, which holds 10 codes.
  IF public._admin_level_uid(a1) <> 'center' THEN
    RAISE EXCEPTION '651 B: an admin assigned to a city must sit at the center level, got %',
      public._admin_level_uid(a1);
  END IF;
  d := public._default_admin_permissions_for(a1);
  IF array_length(d,1) <> 10 THEN
    RAISE EXCEPTION '651 B: the center level holds 10 codes, got %', array_length(d,1);
  END IF;
  IF 'ADMIN_ASSIGN' = ANY(d) OR 'ADMIN_CREATE' = ANY(d) THEN
    RAISE EXCEPTION '651 B: no level hands an admin an appointing code (875)';
  END IF;
  PERFORM pg_temp.as_user(a1);
  j := public.get_admin_permissions(a1);
  FOREACH c IN ARRAY d LOOP
    IF NOT (j->'effective') ? c THEN
      RAISE EXCEPTION '651 B: effective set is missing default code %', c;
    END IF;
  END LOOP;
  IF jsonb_array_length(j->'effective') <> array_length(d,1) THEN
    RAISE EXCEPTION '651 B: expected % effective codes, got %', array_length(d,1),
      jsonb_array_length(j->'effective');
  END IF;
  -- and has_permission agrees for a default code in the admin's region
  IF NOT public.has_permission('ORDER_VIEW', r1) THEN
    RAISE EXCEPTION '651 B: has_permission must grant a default code in scope';
  END IF;
  IF public.has_permission('ADMIN_CREATE', r1) THEN
    RAISE EXCEPTION '651 B: has_permission must not grant ADMIN_CREATE by default';
  END IF;

  -- C. matrix
  j := public.get_permission_matrix();
  IF jsonb_array_length(j->'all') <> 49 THEN
    RAISE EXCEPTION '651 C: expected 49 codes, got %', jsonb_array_length(j->'all');
  END IF;
  IF NOT (j->'owner_only') ? 'FINANCIAL_VIEW' OR (j->'owner_only') ? 'ORDER_VIEW' THEN
    RAISE EXCEPTION '651 C: owner_only split is wrong';
  END IF;
  PERFORM pg_temp.as_user(c1);
  BEGIN
    PERFORM public.get_permission_matrix();
    RAISE EXCEPTION '651 C: a non-admin must be refused';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
END $$;

ROLLBACK;
