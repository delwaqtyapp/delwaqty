-- 590: set_commission_rate region scope. Synthetic fixtures, fully rolled back.
-- 1424: authority reads the verified region, so the fixture places its members
-- with source='verified' (the admin assertion), not 'manual' (discovery).
BEGIN;
CREATE TEMP TABLE t590r AS SELECT gen_random_uuid() owner_id, gen_random_uuid() admin_id, gen_random_uuid() in_id, gen_random_uuid() out_id, gen_random_uuid() none_id, gen_random_uuid() region_a, gen_random_uuid() region_b;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz590r-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t590r UNION ALL
SELECT admin_id,'zz590r-admin@example.invalid','{"user_type":"admin"}'::jsonb FROM t590r UNION ALL
SELECT in_id,'zz590r-in@example.invalid','{"user_type":"customer"}'::jsonb FROM t590r UNION ALL
SELECT out_id,'zz590r-out@example.invalid','{"user_type":"customer"}'::jsonb FROM t590r UNION ALL
SELECT none_id,'zz590r-none@example.invalid','{"user_type":"customer"}'::jsonb FROM t590r;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM t590r);
UPDATE public.users SET role='admin',user_type='admin',verification_status='approved' WHERE id=(SELECT admin_id FROM t590r);
INSERT INTO public.regions(id,code,type,name_ar,name_en)
SELECT region_a,'ZZ590A','city','590A','zz590A' FROM t590r UNION ALL SELECT region_b,'ZZ590B','city','590B','zz590B' FROM t590r;
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) SELECT admin_id,owner_id,true FROM t590r;
INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT admin_id,region_a,'self' FROM t590r;
INSERT INTO public.user_region_preferences(user_id,region_id,source)
SELECT in_id,region_a,'verified' FROM t590r UNION ALL SELECT out_id,region_b,'verified' FROM t590r;
INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) SELECT admin_id,'PLATFORM_REVENUE',owner_id FROM t590r;
GRANT SELECT ON t590r TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t590r;
  PERFORM set_config('request.jwt.claim.sub',t.admin_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.admin_id,'role','authenticated')::text,true);
  PERFORM public.set_commission_rate('account', 'merchant:'||t.in_id::text, 4);
  BEGIN PERFORM public.set_commission_rate('account', 'merchant:'||t.out_id::text, 4); RAISE EXCEPTION 'ZZ590r1' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.set_commission_rate('account', 'merchant:'||t.none_id::text, 4); RAISE EXCEPTION 'ZZ590r2' USING ERRCODE='ZZ590';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ590%' THEN RAISE; END IF; END;
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t590r;
  ASSERT (SELECT count(*) FROM public.commission_rules WHERE entity_type='account' AND entity_key='merchant:'||t.in_id::text AND is_active)=1, '590r: in-region rule missing';
  ASSERT NOT EXISTS (SELECT 1 FROM public.commission_rules WHERE entity_type='account' AND entity_key IN ('merchant:'||t.out_id::text,'merchant:'||t.none_id::text)), '590r: out-of-scope or unresolvable region was written';
END $$;
SELECT 'PASS590r: scoped admin limited to resolvable in-scope regions' result;
ROLLBACK;
