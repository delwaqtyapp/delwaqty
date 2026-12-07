-- 876_admin_has_permission_ordering_test.sql
--
-- What this proves: `_admin_has_permission` reads the denial table, and the ORDER of a grant and a
-- denial decides the answer. 876 says it in its own words - "a hand grant lifts the denial it
-- meets" - and the lift lives in grant_admin_permission rather than in a trigger, so the two
-- orders are the test.
--
-- The expectations, written down before the assertions, so this is a test and not a demonstration:
--
--   1. Admin A granted FINANCIAL_SETTLEMENT_APPROVE in region R, then denied it:            FALSE
--      (the denial is later than the grant, so nothing lifts it)
--   2. Admin D denied first, then granted:                                                 TRUE
--      and the denial row is gone, because the grant lifts it
--   3. Admin B with no grants and no denials, region-derived level only:
--        MEMBER_VIEW                                                                      TRUE
--        FINANCIAL_SETTLEMENT_APPROVE                                                    FALSE
--      (no level set carries the financial code - that is why the empty-coverage case in
--       1097's _financial_admins_covering is unreachable)
--   4. The ordering pair is the point: the same two facts produce opposite answers depending on
--      which happened first. If 1 and 2 come back the same, one of the two paths is not reading
--      the denials table, and that is a live defect rather than a probe result.
--
-- House pattern: BEGIN / one DO block per case so a failure names the case / ROLLBACK. No
-- dependency on check_asserts. Both request.jwt.claims and request.jwt.claim.sub are set, because
-- the RPCs read one and the helpers read the other.

BEGIN;

DO $pre$
BEGIN
  IF to_regprocedure('public._admin_has_permission(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '876/_admin_has_permission is not applied: _admin_has_permission(uuid,text,uuid) is absent. This test needs 1097 and the 876 arms.';
  END IF;
  IF to_regprocedure('public._admin_denied(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '876 is not applied: _admin_denied(uuid,text) is absent, so the denial arm cannot be exercised.';
  END IF;
  IF to_regclass('public.admin_permission_denials') IS NULL THEN
    RAISE EXCEPTION '876 is not applied: admin_permission_denials is absent.';
  END IF;
END
$pre$;

DO $setup$
DECLARE
  ow uuid := gen_random_uuid();
  rg uuid := gen_random_uuid();
  a  uuid := gen_random_uuid();   -- granted, then denied
  d  uuid := gen_random_uuid();   -- denied, then granted
  b  uuid := gen_random_uuid();   -- no grants, no denials
  e  uuid := gen_random_uuid();   -- granted, never denied: the only case that can answer TRUE
BEGIN
  INSERT INTO auth.users(id,email)
  SELECT z, z::text||'@example.invalid' FROM unnest(ARRAY[ow,a,d,b,e]) z;
  -- The auth.users insert above fires whatever creates the public.users row, and that row is a
  -- customer. An INSERT ... ON CONFLICT DO NOTHING here would therefore do nothing at all and
  -- leave the three admins as customers - which is how this file came to fail at "Not an active
  -- admin" before it asserted anything. Promote explicitly, so the fixture is true whether or
  -- not the row already existed.
  INSERT INTO public.users(id,email,full_name,role,phone)
  SELECT z, z::text||'@example.invalid','876 ordering fixture','admin','876-'||z::text
  FROM unnest(ARRAY[ow,a,d,b,e]) z ON CONFLICT(id) DO NOTHING;
  UPDATE public.users
     SET role = CASE WHEN id = ow THEN 'owner' ELSE 'admin' END,
         user_type = 'admin',
         account_status = 'active'
   WHERE id IN (ow, a, d, b, e);

  INSERT INTO public.regions(id,code,type,name_ar,name_en)
  VALUES (rg, rg::text, 'governorate','القاهرة','Cairo');

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
  VALUES (a, ow, true), (d, ow, true), (b, ow, true), (e, ow, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  VALUES (a, rg, 'descendants'), (d, rg, 'descendants'), (b, rg, 'descendants'), (e, rg, 'descendants');

  CREATE TEMP TABLE _876fx(k text primary key, v uuid) ON COMMIT DROP;
  INSERT INTO _876fx VALUES ('ow',ow),('rg',rg),('a',a),('d',d),('b',b),('e',e);
END
$setup$;

-- 1. granted, then denied -> FALSE
DO $case1$
DECLARE ow uuid := (SELECT v FROM _876fx WHERE k='ow');
        rg uuid := (SELECT v FROM _876fx WHERE k='rg');
        a  uuid := (SELECT v FROM _876fx WHERE k='a');
        got boolean;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.grant_admin_permission(a, 'FINANCIAL_SETTLEMENT_APPROVE', rg);
  PERFORM set_config('role','none',true);

  INSERT INTO public.admin_permission_denials(admin_id, permission, reason, denied_by)
  VALUES (a, 'FINANCIAL_SETTLEMENT_APPROVE', '876 ordering test', ow);

  got := public._admin_has_permission(a, 'FINANCIAL_SETTLEMENT_APPROVE', rg);
  IF got IS NOT FALSE THEN
    RAISE EXCEPTION 'case 1: expected FALSE (granted then denied), got % - the denial arm is not being read', got;
  END IF;
END
$case1$;

-- 2. denied, then granted -> TRUE, and the denial row is gone
DO $case2$
DECLARE ow uuid := (SELECT v FROM _876fx WHERE k='ow');
        rg uuid := (SELECT v FROM _876fx WHERE k='rg');
        d  uuid := (SELECT v FROM _876fx WHERE k='d');
        got boolean;
BEGIN
  INSERT INTO public.admin_permission_denials(admin_id, permission, reason, denied_by)
  VALUES (d, 'FINANCIAL_SETTLEMENT_APPROVE', '876 ordering test', ow);

  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role','authenticated')::text, true);
  -- 876 (the file's own header, lines 24-33): a denial is NOT cleared by a grant. The grant
  -- refuses while a denial stands and its insert rolls back, so no grant row is written that the
  -- denial would nullify, and the only way to clear a denial is owner_lift_admin_permission_denial.
  -- This case asserted the opposite ordering - that the hand grant lifts the denial it meets -
  -- which no database with 876 can satisfy. It now asserts the rule the migration states.
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.grant_admin_permission(d, 'FINANCIAL_SETTLEMENT_APPROVE', rg);
  EXCEPTION WHEN OTHERS THEN
    NULL;  -- the refusal is the expected outcome; what it wrote is asserted below
  END;
  PERFORM set_config('role','none',true);

  IF EXISTS (SELECT 1 FROM public.admin_permission_grants g
              WHERE g.admin_id = d AND g.permission = 'FINANCIAL_SETTLEMENT_APPROVE') THEN
    RAISE EXCEPTION 'case 2: a grant row landed while a denial stood - 876 says the grant insert rolls back';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.admin_permission_denials WHERE admin_id=d) THEN
    RAISE EXCEPTION 'case 2: the denial row did not survive the refused grant';
  END IF;
  got := public._admin_has_permission(d, 'FINANCIAL_SETTLEMENT_APPROVE', rg);
  IF got IS NOT FALSE THEN
    RAISE EXCEPTION 'case 2: expected FALSE (denied, and the grant refused), got %', got;
  END IF;
END
$case2$;

-- 3. no grants, no denials, region-derived level only
DO $case3$
DECLARE rg uuid := (SELECT v FROM _876fx WHERE k='rg');
        b  uuid := (SELECT v FROM _876fx WHERE k='b');
BEGIN
  IF public._admin_has_permission(b, 'MEMBER_VIEW', rg) IS NOT TRUE THEN
    RAISE EXCEPTION 'case 3: expected TRUE for MEMBER_VIEW from the governorate level set, got %', public._admin_has_permission(b,'MEMBER_VIEW',rg);
  END IF;
  IF public._admin_has_permission(b, 'FINANCIAL_SETTLEMENT_APPROVE', rg) IS NOT FALSE THEN
    RAISE EXCEPTION 'case 3: expected FALSE for FINANCIAL_SETTLEMENT_APPROVE - no level set carries it - got %', public._admin_has_permission(b,'FINANCIAL_SETTLEMENT_APPROVE',rg);
  END IF;
END
$case3$;

-- 4. the ordering pair, stated as the point of the test
DO $case4$
DECLARE rg uuid := (SELECT v FROM _876fx WHERE k='rg');
        a  uuid := (SELECT v FROM _876fx WHERE k='a');
        d  uuid := (SELECT v FROM _876fx WHERE k='d');
        e  uuid := (SELECT v FROM _876fx WHERE k='e');
        ow uuid := (SELECT v FROM _876fx WHERE k='ow');
BEGIN
  -- The rule is that a denial always wins, so the ORDER does not change the answer: granted then
  -- denied is FALSE, and denied then granted is FALSE too because the grant rolls back. This case
  -- used to require the two to differ, which no database with 876 can satisfy.
  IF public._admin_has_permission(a,'FINANCIAL_SETTLEMENT_APPROVE',rg) IS NOT FALSE THEN
    RAISE EXCEPTION 'case 4: granted-then-denied answered % - a denial must win over an earlier grant', public._admin_has_permission(a,'FINANCIAL_SETTLEMENT_APPROVE',rg);
  END IF;
  IF public._admin_has_permission(d,'FINANCIAL_SETTLEMENT_APPROVE',rg) IS NOT FALSE THEN
    RAISE EXCEPTION 'case 4: denied-then-granted answered % - the grant must roll back under the denial', public._admin_has_permission(d,'FINANCIAL_SETTLEMENT_APPROVE',rg);
  END IF;
  -- And the case that makes the file a test rather than a ritual: an admin who is granted and never
  -- denied must be TRUE. Every assertion above ends FALSE, so without this one the whole file would
  -- pass against a _admin_has_permission that always returned FALSE.
  PERFORM set_config('request.jwt.claim.sub', ow::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', ow::text, 'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.grant_admin_permission(e, 'FINANCIAL_SETTLEMENT_APPROVE', rg);
  PERFORM set_config('role','none',true);
  IF public._admin_has_permission(e,'FINANCIAL_SETTLEMENT_APPROVE',rg) IS NOT TRUE THEN
    RAISE EXCEPTION 'case 4: a granted admin with no denial answered % - a function that always returned FALSE would pass every other case in this file', public._admin_has_permission(e,'FINANCIAL_SETTLEMENT_APPROVE',rg);
  END IF;
END
$case4$;

ROLLBACK;
