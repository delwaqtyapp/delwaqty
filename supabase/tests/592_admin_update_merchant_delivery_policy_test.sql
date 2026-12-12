-- 592: admin_update_merchant_delivery_policy: permission, bounds, region scope, audit. Synthetic fixtures, rolled back. 1375: a per-merchant delivery fee is refused (DELIVERY_FEE_FIXED); min_order/minutes still land.
BEGIN;
CREATE TEMP TABLE t592 AS SELECT gen_random_uuid() owner_id, gen_random_uuid() admin_id, gen_random_uuid() plain_id, gen_random_uuid() m_id, gen_random_uuid() region_a;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz592-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t592 UNION ALL
SELECT admin_id,'zz592-admin@example.invalid','{"user_type":"admin"}'::jsonb FROM t592 UNION ALL
SELECT plain_id,'zz592-plain@example.invalid','{"user_type":"customer"}'::jsonb FROM t592;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM t592);
UPDATE public.users SET role='admin',user_type='admin',verification_status='approved' WHERE id=(SELECT admin_id FROM t592);
INSERT INTO public.regions(id,code,type,name_ar,name_en) SELECT region_a,'ZZ592A','city','592A','zz592A' FROM t592;
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) SELECT admin_id,owner_id,true FROM t592;
INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT admin_id,region_a,'self' FROM t592;
INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) SELECT admin_id,'MERCHANT_EDIT',owner_id FROM t592;
INSERT INTO public.merchants(id,owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating)
SELECT m_id,plain_id,'zz592','zz592m@example.invalid','000','grocery','active',true,15,0,30,5 FROM t592;
GRANT SELECT ON t592 TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t592;
  -- a customer is refused
  PERFORM set_config('request.jwt.claim.sub',t.plain_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.plain_id,'role','authenticated')::text,true);
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id, 20); RAISE EXCEPTION 'ZZ592a' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  -- a region admin whose merchant region cannot be resolved is refused
  PERFORM set_config('request.jwt.claim.sub',t.admin_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.admin_id,'role','authenticated')::text,true);
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id, 20); RAISE EXCEPTION 'ZZ592b' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  -- owner: bounds are enforced, a valid change lands
  PERFORM set_config('request.jwt.claim.sub',t.owner_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.owner_id,'role','authenticated')::text,true);
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id, 501); RAISE EXCEPTION 'ZZ592c' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id, NULL, -1); RAISE EXCEPTION 'ZZ592d' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id, NULL, NULL, 4); RAISE EXCEPTION 'ZZ592e' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id); RAISE EXCEPTION 'ZZ592f' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  BEGIN PERFORM public.admin_update_merchant_delivery_policy(t.m_id, 20, 50, 45, 'zz592 test'); RAISE EXCEPTION 'ZZ592g' USING ERRCODE='ZZ592';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ592%' THEN RAISE; END IF; END;
  PERFORM public.admin_update_merchant_delivery_policy(t.m_id, NULL, 50, 45, 'zz592 test');
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t592;
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE id=t.m_id AND delivery_fee=15 AND min_order=50 AND delivery_time_min=45), '592: valid change not applied (or refused change leaked)';
  ASSERT (SELECT count(*) FROM public.audit_log WHERE action='MERCHANT_DELIVERY_POLICY_UPDATE' AND resource_id=t.m_id::text AND actor=t.owner_id AND (before->>'delivery_fee')::numeric=15 AND (after->>'delivery_fee')::numeric=15)=1, '592: audit row missing';
  ASSERT NOT has_function_privilege('anon','public.admin_update_merchant_delivery_policy(uuid,numeric,numeric,integer,text)','execute'), '592: anon can execute';
END $$;
SELECT 'PASS592: delivery policy RPC gated, bounded, scoped, audited' result;
ROLLBACK;
