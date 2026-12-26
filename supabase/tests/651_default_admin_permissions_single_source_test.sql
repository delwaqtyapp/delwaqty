-- Run after migration 651. Fixtures rolled back.
--   A. _default_admin_permissions has 17 codes since 1433 (22 before it, less
--      the five ADMIN_* codes it retired - ADMIN_CREATE was never in the list),
--      no ADMIN_CREATE, all valid;
--   B. get_admin_permissions for an active admin lists the ladder's set for his
--      level, and nothing above it (display matches what has_permission grants).
--      Before 875 (December 5, 2026) B asserted the flat 22-code list, because
--      every active admin held all 22 from _default_admin_permissions(). 875
--      replaced that list with a ladder by level, so the expectation moved with
--      the contract: the set is now the level's own, and no level carries an
--      appointing code.
--   C. get_permission_matrix: admins only, 50 codes, owner_only split right.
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

  d := public._default_admin_permissions();
  -- 1433: 17, not 22. The ADMIN_* family left the default set - nothing on
  -- the server reads those codes, so handing them to every admin only told
  -- them they had authority they did not have. The count moves with that
  -- decision, not with a bug.
  IF array_length(d,1) <> 17 THEN
    RAISE EXCEPTION '651 A: expected 17 default codes (22 less the six ADMIN_* codes 1433 retired; ADMIN_CREATE was never in the list), got %', array_length(d,1);
  END IF;
  IF 'ADMIN_CREATE' = ANY(d) THEN
    RAISE EXCEPTION '651 A: ADMIN_CREATE must not be a default (649)';
  END IF;
  FOREACH c IN ARRAY d LOOP
    IF NOT public._valid_permission(c) THEN
      RAISE EXCEPTION '651 A: default code % is not a valid permission', c;
    END IF;
  END LOOP;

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
  IF jsonb_array_length(j->'all') <> 50 THEN
    RAISE EXCEPTION '651 C: expected 50 codes, got %', jsonb_array_length(j->'all');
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
