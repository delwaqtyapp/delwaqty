-- 860: omitting scope lands as 'self' and grants no country reach; naming
-- 'descendants' on a root still does. Tree: root R > child C. Called as
-- `authenticated` through _is_country_admin_uid and _admin_write_scope.
BEGIN;

CREATE TEMP TABLE t860 (own uuid, omit uuid, desc_ uuid, r uuid, c uuid, o2 uuid) ON COMMIT DROP;
INSERT INTO t860 SELECT gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  gen_random_uuid(), gen_random_uuid(), gen_random_uuid();

INSERT INTO auth.users(id, email)
  SELECT own, 'z860.own@example.invalid' FROM t860
  UNION ALL SELECT omit,  'z860.omit@example.invalid'  FROM t860
  UNION ALL SELECT desc_, 'z860.desc@example.invalid' FROM t860;
UPDATE public.users SET role = 'owner' WHERE id = (SELECT own FROM t860);
UPDATE public.users SET role = 'admin' WHERE id IN (SELECT omit FROM t860 UNION SELECT desc_ FROM t860);

-- This root is deliberate and must stay a root: the file exists to test that a
-- country admin's reach through a root differs from its reach through a child, so it
-- needs one of each inside its own transaction. It does not trip 1007's refusal because
-- every call here passes an explicit region, and _ops_scope_region returns a non-NULL
-- region without reading the regions table. Do not "fix" this by hanging it under the
-- seeded root - that would delete the case the file was written for.
INSERT INTO public.regions(id, code, type, name_ar, name_en)
  SELECT r, 'T860R', 'governorate', 'اختبار ٨٦٠ جذر', 'T860 root' FROM t860;
INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  SELECT c, 'T860C', 'city', 'اختبار ٨٦٠', 'T860 child', r FROM t860;
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
  SELECT omit, own, true, own FROM t860 UNION ALL SELECT desc_, own, true, own FROM t860;

-- the default itself
DO $$
BEGIN
  ASSERT (SELECT pg_get_expr(d.adbin, d.adrelid) FROM pg_attrdef d
            JOIN pg_attribute a ON a.attrelid = d.adrelid AND a.attnum = d.adnum
           WHERE d.adrelid = 'public.admin_region_assignments'::regclass AND a.attname = 'scope')
         = '''self''::text',
         '860: the scope column default must be self';
  ASSERT (SELECT is_nullable FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'admin_region_assignments'
             AND column_name = 'scope') = 'NO',
         '860: scope must stay NOT NULL';
END $$;

-- omit scope on a ROOT region: lands as self
INSERT INTO public.admin_region_assignments(admin_id, region_id, created_by)
  SELECT omit, r, own FROM t860;
-- say 'descendants' on the same root: country
INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
  SELECT desc_, r, 'descendants', own FROM t860;

SELECT set_config('z860.omit', omit::text, true), set_config('z860.desc', desc_::text, true),
       set_config('z860.r', r::text, true), set_config('z860.c', c::text, true)
  FROM t860;

DO $$
BEGIN
  ASSERT (SELECT scope FROM public.admin_region_assignments
           WHERE admin_id = current_setting('z860.omit')::uuid) = 'self',
         '860: an insert that omits scope must land as self';
  ASSERT (SELECT scope FROM public.admin_region_assignments
           WHERE admin_id = current_setting('z860.desc')::uuid) = 'descendants',
         '860: an insert that says descendants must keep it';
  ASSERT public._is_active_admin_uid(current_setting('z860.omit')::uuid),
         '860 fixture: the admin must be active before a refusal is asserted';
END $$;

CREATE TEMP TABLE r860 (who text, country boolean, on_root boolean, on_child boolean) ON COMMIT DROP;
GRANT ALL ON r860 TO authenticated;

DO $$
DECLARE w text;
BEGIN
  FOREACH w IN ARRAY ARRAY['omit', 'desc'] LOOP
    PERFORM set_config('request.jwt.claims',
      json_build_object('sub', current_setting('z860.' || w), 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', current_setting('z860.' || w), true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    INSERT INTO r860 VALUES (w,
      public._is_country_admin_uid(current_setting('z860.' || w)::uuid),
      public._admin_write_scope(current_setting('z860.r')::uuid),
      public._admin_write_scope(current_setting('z860.c')::uuid));
    EXECUTE 'RESET ROLE';
  END LOOP;
END $$;

DO $$
BEGIN
  ASSERT NOT (SELECT country FROM r860 WHERE who = 'omit'),
         '860: omitting scope on a root must NOT make a country admin';
  ASSERT (SELECT on_root FROM r860 WHERE who = 'omit'),
         '860: self on the root still covers the root';
  ASSERT NOT (SELECT on_child FROM r860 WHERE who = 'omit'),
         '860: self on the root must NOT reach the child region';
  ASSERT (SELECT country FROM r860 WHERE who = 'desc'),
         '860: descendants on a root is still a country admin';
  ASSERT (SELECT on_root AND on_child FROM r860 WHERE who = 'desc'),
         '860: a country admin reaches the root and the child';
  RAISE NOTICE '860 scope default: all assertions passed';
END $$;

ROLLBACK;
