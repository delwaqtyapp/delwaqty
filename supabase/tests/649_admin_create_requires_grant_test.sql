-- Run after migration 649. Fixtures rolled back.
--   A. non-owner admin without an explicit ADMIN_CREATE grant is refused
--      (the default matrix does not count);
--   B. with an explicit grant (unscoped, or scoped to a containing region)
--      the admin may create inside their branch;
--   C. a grant scoped to another region does not cover the target region;
--   D. the owner is always allowed.
BEGIN;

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
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  t1 uuid := gen_random_uuid();
  t2 uuid := gen_random_uuid();
  t3 uuid := gen_random_uuid();
  t4 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@example.invalid'),(a1,a1::text||'@example.invalid'),
    (t1,t1::text||'@example.invalid'),(t2,t2::text||'@example.invalid'),
    (t3,t3::text||'@example.invalid'),(t4,t4::text||'@example.invalid');
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users WHERE id IN (o,a1,t1,t2,t3,t4)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id = a1;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES (a1,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T649-1','city','اختبار ١',NULL),
    (r1c,'T649-1C','district','اختبار ١ج',r1),
    (r2,'T649-2','city','اختبار ٢',NULL);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,created_by,scope) VALUES (a1,r1,o,'descendants'),(a1,r2,o,'descendants');

  -- A. no explicit grant
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_create(%L,%L,%L,%L,%L)', a1, t1, a1, r1, 'descendants'),
    'admin without explicit ADMIN_CREATE');

  -- C. grant scoped to r2 does not cover r1
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'ADMIN_CREATE',r2,o);
  PERFORM pg_temp.must_fail(
    format('SELECT public._admin_exec_create(%L,%L,%L,%L,%L)', a1, t1, a1, r1, 'descendants'),
    'grant scoped to another region');

  -- B. grant scoped to r1 covers r1c; unscoped covers anything
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'ADMIN_CREATE',r1,o);
  PERFORM public._admin_exec_create(a1, t2, a1, r1c, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t2 AND supervisor_id = a1) THEN
    RAISE EXCEPTION '649 B: scoped grant must allow creating inside the region';
  END IF;
  DELETE FROM public.admin_permission_grants WHERE admin_id = a1;
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
    VALUES (a1,'ADMIN_CREATE',NULL,o);
  PERFORM public._admin_exec_create(a1, t3, a1, NULL, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t3) THEN
    RAISE EXCEPTION '649 B: unscoped grant must allow creating';
  END IF;

  -- D. owner always
  PERFORM public._admin_exec_create(o, t4, NULL, NULL, 'descendants');
  IF NOT EXISTS (SELECT 1 FROM public.admin_management WHERE admin_id = t4) THEN
    RAISE EXCEPTION '649 D: owner must be able to create admins';
  END IF;
END $$;

ROLLBACK;
