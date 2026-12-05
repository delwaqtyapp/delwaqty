-- Run after migration 871. Fixtures rolled back.
-- Verifies that get_admin_permissions and admin_effective_permissions report
-- only what has_permission actually grants:
--   A1. an active admin with a region assignment: default matrix + his explicit
--       grant, every listed code really granted, and no unheld code listed.
--   A2. an active admin with NO region assignment: empty effective list, the raw
--       grant still reported, and has_permission refuses every code - which is
--       what the empty list now says (651 returns the default matrix for him).
--   A3. an inactive admin: empty list, as an array rather than SQL null.
--   A4. the owner: the full vocabulary, every entry really granted.
--   A5. a stranger: authorized false.
--   A6. admin_effective_permissions agrees with get_admin_permissions on all of
--       it, including the owner's null effective list (847's contract).
-- Scope note: 860 changed admin_region_assignments.scope's default to 'self', so
-- the fixture names the scope it means.
BEGIN;

CREATE FUNCTION pg_temp.as_uid(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    json_build_object('sub', u, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;

DO $$
DECLARE
  o  uuid := gen_random_uuid();  -- owner
  a1 uuid := gen_random_uuid();  -- active admin, region assigned, one extra grant
  a2 uuid := gen_random_uuid();  -- active admin, NO region assignment, one grant
  a3 uuid := gen_random_uuid();  -- inactive admin, one grant
  s  uuid := gen_random_uuid();  -- customer, never an admin
  root_r uuid;
  v jsonb;
  v_bad text[];
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT x, x::text || '@example.invalid' FROM unnest(ARRAY[o,a1,a2,a3,s]) x;
  -- handle_new_user creates the public.users row as 'customer'; roles are set
  -- with an explicit UPDATE, never by relying on the insert.
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,a2,a3,s)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='owner' WHERE id=o;
  UPDATE public.users SET role='admin' WHERE id IN (a1,a2,a3);

  SELECT r.id INTO root_r FROM public.regions r
   WHERE r.parent_region_id IS NULL ORDER BY r.created_at LIMIT 1;
  IF root_r IS NULL THEN
    RAISE EXCEPTION '871 fixture: a parentless region is required';
  END IF;

  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by)
    VALUES (a1,o,true,o),(a2,o,true,o),(a3,o,false,o);
  -- only a1 holds a region; the scope is explicit (860 moved the default to 'self')
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by)
    VALUES (a1,root_r,'descendants',o);
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'FINANCIAL_VIEW',NULL,o),(a2,'MEMBER_BAN',NULL,o),(a3,'ORDER_VIEW',NULL,o);

  IF NOT public._is_active_admin_uid(a1) OR NOT public._is_active_admin_uid(a2) THEN
    RAISE EXCEPTION '871 fixture: a1 and a2 must be active admins';
  END IF;
  IF public._is_active_admin_uid(a3) THEN
    RAISE EXCEPTION '871 fixture: a3 must be inactive';
  END IF;

  -- ============ A1. assigned admin: default matrix + grant, nothing more ============
  PERFORM pg_temp.as_uid(a1);
  v := public.get_admin_permissions(a1);
  IF (v ->> 'authorized')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '871 A1: the subject must be authorized to read himself, got %', v;
  END IF;
  IF NOT ((v -> 'effective') ? 'FINANCIAL_VIEW') THEN
    RAISE EXCEPTION '871 A1: the explicit grant must be listed, got %', v -> 'effective';
  END IF;
  IF NOT ((v -> 'effective') ? 'MEMBER_VIEW') THEN
    RAISE EXCEPTION '871 A1: the default matrix must be listed for an assigned admin, got %', v -> 'effective';
  END IF;
  IF (v -> 'effective') ? 'MEMBER_BAN' THEN
    RAISE EXCEPTION '871 A1: a code he does not hold must not be listed';
  END IF;
  -- every listed code must be one has_permission really grants
  SELECT array_agg(x) INTO v_bad
    FROM jsonb_array_elements_text(v -> 'effective') x
   WHERE NOT public.has_permission(x);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '871 A1: listed but refused by has_permission: %', v_bad;
  END IF;
  -- and every default code must really be reachable for an assigned admin
  SELECT array_agg(c) INTO v_bad
    FROM unnest(public._default_admin_permissions()) c
   WHERE NOT public.has_permission(c);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '871 A1: an assigned admin must reach every default code, refused: %', v_bad;
  END IF;

  -- ============ A2. unassigned active admin: nothing, and the display says so ============
  PERFORM pg_temp.as_uid(a2);
  v := public.get_admin_permissions(a2);
  IF (v ->> 'authorized')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '871 A2: the subject must be authorized to read himself, got %', v;
  END IF;
  IF jsonb_typeof(v -> 'effective') <> 'array' THEN
    RAISE EXCEPTION '871 A2: effective must be an array, got %', v -> 'effective';
  END IF;
  IF jsonb_array_length(v -> 'effective') <> 0 THEN
    RAISE EXCEPTION '871 A2: an unassigned admin must be shown nothing, got %', v -> 'effective';
  END IF;
  IF NOT ((v -> 'grants') ? 'MEMBER_BAN') THEN
    RAISE EXCEPTION '871 A2: the raw grant must still be reported, got %', v -> 'grants';
  END IF;
  IF public.has_permission('MEMBER_BAN') THEN
    RAISE EXCEPTION '871 A2: has_permission must refuse an unassigned admin, and the display now agrees';
  END IF;
  IF public.has_permission('MEMBER_VIEW') THEN
    RAISE EXCEPTION '871 A2: the default matrix must be refused for an unassigned admin';
  END IF;

  -- ============ A3. inactive admin: empty array, never null ============
  PERFORM pg_temp.as_uid(a3);
  v := public.get_admin_permissions(a3);
  IF jsonb_typeof(v -> 'effective') <> 'array' THEN
    RAISE EXCEPTION '871 A3: an inactive admin must get [] and not null, got %', v -> 'effective';
  END IF;
  IF jsonb_array_length(v -> 'effective') <> 0 THEN
    RAISE EXCEPTION '871 A3: an inactive admin must be shown nothing, got %', v -> 'effective';
  END IF;

  -- ============ A4. owner: the full vocabulary, every entry real ============
  PERFORM pg_temp.as_uid(o);
  v := public.get_admin_permissions(o);
  IF jsonb_array_length(v -> 'effective') < 40 THEN
    RAISE EXCEPTION '871 A4: the owner must be shown the vocabulary, got %', jsonb_array_length(v -> 'effective');
  END IF;
  SELECT array_agg(x) INTO v_bad
    FROM jsonb_array_elements_text(v -> 'effective') x
   WHERE NOT public.has_permission(x);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '871 A4: the owner was listed but refused: %', v_bad;
  END IF;

  -- ============ A5. a stranger is not authorized ============
  PERFORM pg_temp.as_uid(s);
  v := public.get_admin_permissions(a1);
  IF (v ->> 'authorized')::boolean IS NOT FALSE THEN
    RAISE EXCEPTION '871 A5: a customer must not read an admin''s permissions, got %', v;
  END IF;

  -- ============ A6. admin_effective_permissions agrees ============
  PERFORM pg_temp.as_uid(o);
  v := public.admin_effective_permissions(a2);
  IF jsonb_typeof(v -> 'effective') <> 'array' OR jsonb_array_length(v -> 'effective') <> 0 THEN
    RAISE EXCEPTION '871 A6: an unassigned admin must report no effective permissions, got %', v -> 'effective';
  END IF;
  IF jsonb_typeof(v -> 'role_permissions') <> 'array'
     OR jsonb_array_length(v -> 'role_permissions') <> 0 THEN
    RAISE EXCEPTION '871 A6: an unassigned admin must not be shown a role matrix, got %', v -> 'role_permissions';
  END IF;
  v := public.admin_effective_permissions(a1);
  IF jsonb_array_length(v -> 'role_permissions') = 0 THEN
    RAISE EXCEPTION '871 A6: an assigned admin keeps the default role list';
  END IF;
  IF NOT ((v -> 'effective') ? 'FINANCIAL_VIEW') THEN
    RAISE EXCEPTION '871 A6: an assigned admin keeps his grant, got %', v -> 'effective';
  END IF;
  v := public.admin_effective_permissions(o);
  IF (v -> 'effective') <> 'null'::jsonb THEN
    RAISE EXCEPTION '871 A6: the owner keeps a null effective list, got %', v -> 'effective';
  END IF;

  RAISE NOTICE '871 get_admin_permissions region truth: all assertions passed';
END $$;

ROLLBACK;
