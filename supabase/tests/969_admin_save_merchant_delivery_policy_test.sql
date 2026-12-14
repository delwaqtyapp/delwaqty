-- Run after 592, 673 and 969. Synthetic fixtures, rolled back.
--   A. gates: a customer is refused, anon cannot execute, nothing-to-change refused.
--   B. combined save lands type + min order + minutes together, one audit row each kind. 1383: the delivery fee is the fixed platform price; setting one is refused (DELIVERY_FEE_FIXED).
--   C. a bad value anywhere (type valid, fee out of range) leaves NOTHING applied.
--   D. a failure AFTER the merchant row and the first audit row were written
--      (forced by a trigger on audit_log) rolls the whole save back.
--   E. the 673 guard is untouched: a non-admin authenticated merchant owner is still
--      refused a direct UPDATE of fulfillment_type, delivery_fee, min_order,
--      delivery_time_min.
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.sub', u::text, true);
END $f$;
CREATE FUNCTION pg_temp.no_user() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
END $f$;
CREATE FUNCTION pg_temp.assert_ctx(u uuid, r text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF auth.uid() IS DISTINCT FROM u THEN RAISE EXCEPTION 'harness: auth.uid() is %, expected %', auth.uid(), u; END IF;
  IF current_user <> r THEN RAISE EXCEPTION 'harness: current_user is %, expected %', current_user, r; END IF;
END $f$;

CREATE TEMP TABLE t969 AS SELECT gen_random_uuid() AS owner_id, gen_random_uuid() AS plain_id, gen_random_uuid() AS m_id;
GRANT SELECT ON t969 TO PUBLIC;
INSERT INTO auth.users(id,email,raw_user_meta_data)
SELECT owner_id,'zz969-owner@example.invalid','{"user_type":"owner"}'::jsonb FROM t969 UNION ALL
SELECT plain_id,'zz969-plain@example.invalid','{"user_type":"customer"}'::jsonb FROM t969;
UPDATE public.users SET role='owner',user_type='owner',verification_status='approved' WHERE id=(SELECT owner_id FROM t969);
INSERT INTO public.merchants(id,owner_user_id,name,email,phone,type,status,is_open,delivery_fee,min_order,delivery_time_min,rating,fulfillment_type)
SELECT m_id,plain_id,'zz969','zz969m@example.invalid','000','grocery','active',true,15,0,30,5,'delivery' FROM t969;

-- Forces a failure after the merchants row and the type audit row are written.
CREATE FUNCTION public.zz969_fail_audit() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN RAISE EXCEPTION 'ZZ969 forced audit failure'; END $f$;
CREATE TRIGGER zz969_fail_audit BEFORE INSERT ON public.audit_log
  FOR EACH ROW WHEN (NEW.reason = 'zz969-force-fail' AND NEW.action = 'MERCHANT_DELIVERY_POLICY_UPDATE')
  EXECUTE FUNCTION public.zz969_fail_audit();

DO $t$
BEGIN
  -- 1014: the save now takes p_clear_fields as a 7th argument, so the 6-arg
  -- signature no longer exists and these two assertions name the live one.
  ASSERT NOT has_function_privilege('anon','public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])','EXECUTE'), 'A: anon cannot execute';
  ASSERT has_function_privilege('authenticated','public.admin_save_merchant_delivery_policy(uuid,text,numeric,numeric,integer,text,text[])','EXECUTE'), 'A: authenticated can execute';
END $t$;

SET LOCAL ROLE authenticated;

-- A: a customer (the merchant's own owner) is refused
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM t969;
  PERFORM pg_temp.as_user(t.plain_id);
  PERFORM pg_temp.assert_ctx(t.plain_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, 'shipping', 20);
    RAISE EXCEPTION 'ZZ969 A: customer was allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Not authorized' THEN RAISE EXCEPTION 'A: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;

-- E: the 673 guard still refuses direct writes by that same non-admin owner
DO $t$
DECLARE t record; col text; n int;
BEGIN
  SELECT * INTO t FROM t969;
  PERFORM pg_temp.as_user(t.plain_id);
  PERFORM pg_temp.assert_ctx(t.plain_id, 'authenticated');
  FOREACH col IN ARRAY ARRAY['fulfillment_type','delivery_fee','min_order','delivery_time_min'] LOOP
    BEGIN
      IF col = 'fulfillment_type' THEN UPDATE public.merchants SET fulfillment_type='shipping' WHERE id=t.m_id;
      ELSIF col = 'delivery_fee' THEN UPDATE public.merchants SET delivery_fee=99 WHERE id=t.m_id;
      ELSIF col = 'min_order' THEN UPDATE public.merchants SET min_order=99 WHERE id=t.m_id;
      ELSE UPDATE public.merchants SET delivery_time_min=99 WHERE id=t.m_id;
      END IF;
      GET DIAGNOSTICS n = ROW_COUNT;
      RAISE EXCEPTION 'ZZ969 E: direct update of % was not refused (rows %)', col, n;
    EXCEPTION WHEN OTHERS THEN
      IF SQLERRM NOT LIKE (col || ' is managed by the admin RPCs') THEN
        RAISE EXCEPTION 'E: wrong result for %: % (%)', col, SQLERRM, SQLSTATE;
      END IF;
    END;
  END LOOP;
END $t$;

-- owner calls from here on
-- A2/C: nothing to change; bad value with a valid type changes nothing
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM t969;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL, NULL, NULL, NULL, 'only a reason');
    RAISE EXCEPTION 'ZZ969 A2: a lone reason was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Nothing to change' THEN RAISE EXCEPTION 'A2: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, 'shipping', 501);
    RAISE EXCEPTION 'ZZ969 C: out-of-range fee was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE 'DELIVERY_FEE_FIXED%' THEN RAISE EXCEPTION 'C: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, 'teleport', 20);
    RAISE EXCEPTION 'ZZ969 C: bad type was accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Invalid fulfillment type' THEN RAISE EXCEPTION 'C: wrong refusal: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;
RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, t969 t WHERE m.id=t.m_id
    AND m.fulfillment_type='delivery' AND m.delivery_fee=15 AND m.min_order=0 AND m.delivery_time_min=30),
    'C/E: a refused call or a refused direct write changed the merchant';
  ASSERT (SELECT count(*) FROM public.audit_log a, t969 t WHERE a.resource_id=t.m_id::text
    AND a.action IN ('MERCHANT_FULFILLMENT_TYPE_UPDATE','MERCHANT_DELIVERY_POLICY_UPDATE')) = 0,
    'C: a refused call left an audit row';
END $t$;

-- D: failure after writes rolls everything back
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record;
BEGIN
  SELECT * INTO t FROM t969;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(t.m_id, 'shipping', NULL, 50, 45, 'zz969-force-fail');
    RAISE EXCEPTION 'ZZ969 D: the forced failure did not happen';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%ZZ969 forced audit failure%' THEN RAISE EXCEPTION 'D: wrong error: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
END $t$;
RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, t969 t WHERE m.id=t.m_id
    AND m.fulfillment_type='delivery' AND m.delivery_fee=15 AND m.min_order=0 AND m.delivery_time_min=30),
    'D: a failed save left part of it applied';
  ASSERT (SELECT count(*) FROM public.audit_log a, t969 t WHERE a.resource_id=t.m_id::text
    AND a.action IN ('MERCHANT_FULFILLMENT_TYPE_UPDATE','MERCHANT_DELIVERY_POLICY_UPDATE')) = 0,
    'D: a failed save left an audit row';
END $t$;

-- B: the combined save lands everything together (trigger no longer matches)
SET LOCAL ROLE authenticated;
DO $t$
DECLARE t record; r jsonb;
BEGIN
  SELECT * INTO t FROM t969;
  PERFORM pg_temp.as_user(t.owner_id);
  PERFORM pg_temp.assert_ctx(t.owner_id, 'authenticated');
  r := public.admin_save_merchant_delivery_policy(t.m_id, 'shipping', NULL, 50, 45, 'zz969 ok');
  ASSERT r->>'fulfillment_type' = 'shipping' AND (r->>'delivery_fee')::numeric = 15
     AND (r->>'min_order')::numeric = 50 AND (r->>'delivery_time_min')::int = 45, 'B: returned values';
  -- type only, then a policy field only: a missing field keeps its value
  PERFORM public.admin_save_merchant_delivery_policy(t.m_id, 'delivery');
  PERFORM public.admin_save_merchant_delivery_policy(t.m_id, NULL, NULL, 60);
END $t$;
RESET ROLE;
SELECT pg_temp.no_user();
DO $t$
BEGIN
  ASSERT EXISTS(SELECT 1 FROM public.merchants m, t969 t WHERE m.id=t.m_id
    AND m.fulfillment_type='delivery' AND m.delivery_fee=15 AND m.min_order=60 AND m.delivery_time_min=45),
    'B: combined, type-only and policy-only saves did not land as expected';
  ASSERT (SELECT count(*) FROM public.audit_log a, t969 t WHERE a.resource_id=t.m_id::text
    AND a.action='MERCHANT_FULFILLMENT_TYPE_UPDATE') = 2, 'B: expected two type audit rows (combined, type-only)';
  ASSERT (SELECT count(*) FROM public.audit_log a, t969 t WHERE a.resource_id=t.m_id::text
    AND a.action='MERCHANT_DELIVERY_POLICY_UPDATE') = 2, 'B: expected two policy audit rows (combined, policy-only)';
END $t$;
-- F: the row-level permission is a real gate. A region admin in write scope of
-- BOTH regions, holding MERCHANT_EDIT for region A only, saves in A and is
-- refused in B. Scope alone would let B through, so this fails without the
-- admin_has_row_permission half of the gate.
DO $t$
DECLARE
  ad uuid := gen_random_uuid(); ow uuid; root uuid;
  ra uuid := gen_random_uuid(); rb uuid := gen_random_uuid();
  ma uuid := gen_random_uuid(); mb uuid := gen_random_uuid();
  pl uuid;
BEGIN
  SELECT owner_id, plain_id INTO ow, pl FROM t969;
  SELECT id INTO root FROM public.regions WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF root IS NULL THEN RAISE EXCEPTION 'harness: no root region'; END IF;
  INSERT INTO auth.users(id,email) VALUES (ad,'zz969-ad@example.invalid');
  INSERT INTO public.users(id,email,role) VALUES (ad,'zz969-ad@example.invalid','customer') ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role='admin' WHERE id=ad;
  INSERT INTO public.regions(id,code,type,name_ar,name_en,parent_region_id) VALUES
    (ra,'ZZ969A','area','969A','zz969A',root),(rb,'ZZ969B','area','969B','zz969B',root);
  INSERT INTO public.geo_admin_boundaries(region_id,level,geometry,source,source_ref) VALUES
    (ra,3,ST_Multi(ST_GeomFromText('POLYGON((9.9 9.9,10.1 9.9,10.1 10.1,9.9 10.1,9.9 9.9))',4326)),'zz969','zz969-a'),
    (rb,3,ST_Multi(ST_GeomFromText('POLYGON((19.9 19.9,20.1 19.9,20.1 20.1,19.9 20.1,19.9 19.9))',4326)),'zz969','zz969-b');
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (ad,ow,true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (ad,ra,'self'),(ad,rb,'self');
  INSERT INTO public.admin_permission_grants(admin_id,permission,region_id,granted_by) VALUES (ad,'MERCHANT_EDIT',ra,ow);
  INSERT INTO public.merchants(id,owner_user_id,name,status,latitude,longitude,fulfillment_type,delivery_fee) VALUES
    (ma,pl,'zz969 A','active',10.0,10.0,'delivery',15),
    (mb,pl,'zz969 B','active',20.0,20.0,'delivery',15);
  ASSERT public._merchant_region_id(ma) = ra, 'F: merchant A does not resolve to region A';
  ASSERT public._merchant_region_id(mb) = rb, 'F: merchant B does not resolve to region B';

  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.as_user(ad);
  PERFORM pg_temp.assert_ctx(ad, 'authenticated');
  ASSERT public._admin_write_scope(rb), 'F: harness: admin should be in write scope of B';
  ASSERT NOT public.admin_has_row_permission('MERCHANT_EDIT', rb), 'F: harness: grant leaked into B';
  ASSERT public.admin_has_row_permission('MERCHANT_EDIT', ra), 'F: harness: grant missing for A';

  BEGIN
    PERFORM public.admin_save_merchant_delivery_policy(mb, 'shipping');
    RAISE EXCEPTION 'ZZ969 F: region-B save was allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'Outside authorized region' THEN RAISE EXCEPTION 'F: wrong refusal for B: % (%)', SQLERRM, SQLSTATE; END IF;
  END;
  PERFORM public.admin_save_merchant_delivery_policy(ma, 'shipping');

  PERFORM set_config('role','none',true);
  PERFORM pg_temp.no_user();
  ASSERT EXISTS(SELECT 1 FROM public.merchants WHERE id=mb AND fulfillment_type='delivery' AND delivery_fee=15),
    'F: the refused region-B save changed the merchant';
  ASSERT EXISTS(SELECT 1 FROM public.merchants WHERE id=ma AND fulfillment_type='shipping' AND delivery_fee=15),
    'F: the region-A save did not land';
  ASSERT (SELECT count(*) FROM public.audit_log WHERE resource_id=mb::text
    AND action IN ('MERCHANT_FULFILLMENT_TYPE_UPDATE','MERCHANT_DELIVERY_POLICY_UPDATE')) = 0,
    'F: the refused region-B save left an audit row';
END $t$;
SELECT 'PASS969: combined delivery-policy save is atomic and the 673 guard still refuses direct writes' result;
ROLLBACK;
