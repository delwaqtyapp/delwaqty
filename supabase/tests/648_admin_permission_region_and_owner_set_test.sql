-- Run after migration 648. Fixtures rolled back.
--   A. a region-scoped grant counts only inside its region (and descendants);
--      an unscoped grant counts everywhere; no region given = any row counts.
--   B. get_admin_permissions for the owner returns the full 49-code vocabulary.
--   C. the owner passes has_permission for every valid code.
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
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  j jsonb;
  code text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T648-1','city','اختبار ١',NULL),
    (r1c,'T648-1C','district','اختبار ١ج',r1),
    (r2,'T648-2','city','اختبار ٢',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (a1,r1,o,'descendants'),(a1,r2,o,'descendants');

  -- A. scoped grant for r1 only
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'MERCHANT_EDIT',r1,o);
  PERFORM pg_temp.as_user(a1);
  IF NOT public.has_permission('MERCHANT_EDIT', r1) THEN
    RAISE EXCEPTION '648 A: scoped grant must count in its own region';
  END IF;
  IF NOT public.has_permission('MERCHANT_EDIT', r1c) THEN
    RAISE EXCEPTION '648 A: scoped grant must count in a descendant region';
  END IF;
  IF public.has_permission('MERCHANT_EDIT', r2) THEN
    RAISE EXCEPTION '648 A: scoped grant must NOT count in another region the admin also covers';
  END IF;
  IF NOT public.has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION '648 A: no region given keeps the old behaviour (any row counts)';
  END IF;
  -- unscoped grant counts everywhere in scope
  PERFORM pg_temp.as_user(o);
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'ORDER_MANAGE',NULL,o);
  PERFORM pg_temp.as_user(a1);
  IF NOT (public.has_permission('ORDER_MANAGE', r1) AND public.has_permission('ORDER_MANAGE', r2)) THEN
    RAISE EXCEPTION '648 A: unscoped grant must count in every in-scope region';
  END IF;

  -- B/C. owner
  PERFORM pg_temp.as_user(o);
  j := public.get_admin_permissions(o);
  -- 766 grew the vocabulary to 50 (SETTLE); the owner holds every code, so
  -- this pin moves with it.
  IF jsonb_array_length(j->'effective') <> 50 THEN
    RAISE EXCEPTION '648 B: owner effective set must be all 50 codes, got %', jsonb_array_length(j->'effective');
  END IF;
  FOR code IN SELECT jsonb_array_elements_text(j->'effective') LOOP
    IF NOT public._valid_permission(code) THEN
      RAISE EXCEPTION '648 B: owner set lists a code the server does not know: %', code;
    END IF;
    IF NOT public.has_permission(code) THEN
      RAISE EXCEPTION '648 C: owner must pass has_permission(%)', code;
    END IF;
  END LOOP;
END $$;

ROLLBACK;
