-- 711: admin_set_merchant_status: permission, region scope, validation, audit.
-- Synthetic fixtures, rolled back. Follows the 592 test style.
-- Verifies (ADM-004):
--   A. a customer is refused;
--   B. a small-region admin holding MERCHANT_SUSPEND is refused for a
--      shop whose region cannot be resolved (no coordinates: the shop
--      scopes to the root, which only the owner / country admin cover)
--      — this is the reported SIM TEST SHOP case;
--   C. an invalid status ('verified', which the UI also sends) is
--      refused with INVALID_STATUS instead of a raw constraint error;
--   D. an unknown merchant is refused with 'Merchant not found';
--   E. the owner suspends: the status lands and the audit row lands;
--   F. a country admin holding MERCHANT_SUSPEND reactivates the shop
--      (the delegate path that was impossible before 711);
--   G. anon cannot execute the RPC.
BEGIN;
CREATE TEMP TABLE t711 AS SELECT gen_random_uuid() owner_id, gen_random_uuid() admin_id, gen_random_uuid() small_id, gen_random_uuid() plain_id, gen_random_uuid() m_id, gen_random_uuid() region_a, gen_random_uuid() region_a_child;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz711-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t711 UNION ALL
SELECT admin_id,'zz711-admin@example.invalid','{"user_type":"admin"}'::jsonb FROM t711 UNION ALL
SELECT small_id,'zz711-small@example.invalid','{"user_type":"admin"}'::jsonb FROM t711 UNION ALL
SELECT plain_id,'zz711-plain@example.invalid','{"user_type":"customer"}'::jsonb FROM t711;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM t711);
UPDATE public.users SET role='admin',user_type='admin',verification_status='approved' WHERE id=(SELECT admin_id FROM t711);
UPDATE public.users SET role='admin',user_type='admin',verification_status='approved' WHERE id=(SELECT small_id FROM t711);
INSERT INTO public.regions(id,code,type,name_ar,name_en) SELECT region_a,'ZZ711A','city','711A','zz711A' FROM t711;
INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) SELECT region_a_child,'ZZ711AC','district','711AC','zz711AC',region_a FROM t711;
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) SELECT admin_id,owner_id,true FROM t711;
INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) SELECT small_id,admin_id,true FROM t711;
INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT admin_id,region_a,'descendants' FROM t711;
INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) SELECT small_id,region_a_child,'self' FROM t711;
INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) SELECT admin_id,'MERCHANT_SUSPEND',owner_id FROM t711;
INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) SELECT admin_id,'MERCHANT_SUSPEND',region_a,owner_id FROM t711;
INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) SELECT small_id,'MERCHANT_SUSPEND',region_a_child,owner_id FROM t711;
-- the country admin also needs the code on the real root: a shop with no
-- coordinates scopes there through _ops_scope_region (361), not to the
-- fixture root. Same pattern as the 683/684 tests. NOT EXISTS guards
-- the duplicate in case the earliest root resolves to the fixture row.
INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by)
SELECT admin_id,'MERCHANT_SUSPEND',r.id,owner_id FROM t711, public.regions r
 WHERE r.parent_region_id IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.admin_permission_grants g
                    WHERE g.admin_id = t711.admin_id
                      AND g.permission = 'MERCHANT_SUSPEND'
                      AND g.region_id IS NOT DISTINCT FROM r.id)
 ORDER BY r.created_at LIMIT 1;
-- the shop has no coordinates, exactly like the reported SIM TEST SHOP.
INSERT INTO public.merchants(id,owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating)
SELECT m_id,plain_id,'zz711','zz711m@example.invalid','000','grocery','active',true,15,0,30,5 FROM t711;
GRANT SELECT ON t711 TO authenticated;
SET LOCAL ROLE authenticated;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t711;
  -- A. a customer is refused
  PERFORM set_config('request.jwt.claim.sub',t.plain_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.plain_id,'role','authenticated')::text,true);
  BEGIN PERFORM public.admin_set_merchant_status(t.m_id, 'suspended'); RAISE EXCEPTION 'ZZ711a' USING ERRCODE='ZZ711';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ711%' THEN RAISE; END IF; END;
  -- B. a small-region admin is refused for the region-less shop
  PERFORM set_config('request.jwt.claim.sub',t.small_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.small_id,'role','authenticated')::text,true);
  BEGIN PERFORM public.admin_set_merchant_status(t.m_id, 'suspended'); RAISE EXCEPTION 'ZZ711b' USING ERRCODE='ZZ711';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM LIKE 'ZZ711%' THEN RAISE; END IF; END;
  -- C. an invalid status is refused with INVALID_STATUS
  PERFORM set_config('request.jwt.claim.sub',t.owner_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.owner_id,'role','authenticated')::text,true);
  BEGIN PERFORM public.admin_set_merchant_status(t.m_id, 'verified'); RAISE EXCEPTION 'ZZ711c' USING ERRCODE='ZZ711';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'ZZ711%' THEN RAISE; END IF;
    IF SQLERRM NOT LIKE 'INVALID_STATUS%' THEN RAISE EXCEPTION 'ZZ711c wrong error: %', SQLERRM; END IF;
  END;
  -- D. an unknown merchant is refused
  BEGIN PERFORM public.admin_set_merchant_status(gen_random_uuid(), 'suspended'); RAISE EXCEPTION 'ZZ711d' USING ERRCODE='ZZ711';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'ZZ711%' THEN RAISE; END IF;
    IF SQLERRM <> 'Merchant not found' THEN RAISE EXCEPTION 'ZZ711d wrong error: %', SQLERRM; END IF;
  END;
  -- E. the owner suspends
  PERFORM public.admin_set_merchant_status(t.m_id, 'suspended', 'zz711 test');
  -- F. the country admin reactivates (the delegate path)
  PERFORM set_config('request.jwt.claim.sub',t.admin_id::text,true);
  PERFORM set_config('request.jwt.claims',json_build_object('sub',t.admin_id,'role','authenticated')::text,true);
  PERFORM public.admin_set_merchant_status(t.m_id, 'active', 'zz711 test');
END $$;
RESET ROLE;
DO $$ DECLARE t record; BEGIN
  SELECT * INTO t FROM t711;
  ASSERT EXISTS (SELECT 1 FROM public.merchants WHERE id=t.m_id AND status='active'), '711: the delegate reactivate did not land (or a refused change leaked)';
  ASSERT (SELECT count(*) FROM public.audit_log WHERE action='MERCHANT_STATUS_UPDATE' AND resource_id=t.m_id::text AND actor=t.owner_id AND (before->>'status')='active' AND (after->>'status')='suspended')=1, '711: owner suspend audit row missing';
  ASSERT (SELECT count(*) FROM public.audit_log WHERE action='MERCHANT_STATUS_UPDATE' AND resource_id=t.m_id::text AND actor=t.admin_id AND (before->>'status')='suspended' AND (after->>'status')='active')=1, '711: delegate reactivate audit row missing';
  ASSERT NOT has_function_privilege('anon','public.admin_set_merchant_status(uuid,text,text)','execute'), '711: anon can execute';
END $$;
SELECT 'PASS711: merchant status RPC gated, scoped, validated, audited' result;
ROLLBACK;
