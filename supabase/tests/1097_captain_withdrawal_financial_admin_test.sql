-- Run after migration 1097. Everything is rolled back.
-- Fixtures: two root regions, three captains in the first one each with a pending withdrawal,
-- the owner, a financial admin whose grant covers the captains' region, and an admin whose
-- grant covers the other root region.
--
-- What this proves, and why each step is here:
--   while no financial admin covers the captain's region the owner approves, and the row says
--   it was an owner approval under the fallback; the moment one covering admin exists the owner
--   is refused, and only a covering financial admin approves; the record tells the two approvals
--   apart. The third captain has no region at all, and that is refused by name rather than
--   silently falling back to the owner.
BEGIN;

INSERT INTO public.regions(id, code, type, name_ar, name_en) VALUES
 ('10970000-0000-4000-8000-000000000001','1097R1','governorate','1097R1','1097 Root 1'),
 ('10970000-0000-4000-8000-000000000002','1097R2','governorate','1097R2','1097 Root 2')
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users(id, email) VALUES
 ('10970000-0000-4000-8000-0000000000a1','1097-finadmin@1097.invalid'),
 ('10970000-0000-4000-8000-0000000000a2','1097-otheradmin@1097.invalid'),
 ('10970000-0000-4000-8000-0000000000c1','1097-captain1@1097.invalid'),
 ('10970000-0000-4000-8000-0000000000c2','1097-captain2@1097.invalid'),
 ('10970000-0000-4000-8000-0000000000c3','1097-captain3@1097.invalid'),
 ('8a23b719-a923-4a18-bd6e-04972097fb4b','1097-owner@1097.invalid')
ON CONFLICT (id) DO NOTHING;

UPDATE public.users SET role='admin', user_type='admin', account_status='active'
 WHERE id IN ('10970000-0000-4000-8000-0000000000a1','10970000-0000-4000-8000-0000000000a2');
UPDATE public.users SET region_id='10970000-0000-4000-8000-000000000001'
 WHERE id IN ('10970000-0000-4000-8000-0000000000c1','10970000-0000-4000-8000-0000000000c2');
UPDATE public.users SET region_id=NULL WHERE id='10970000-0000-4000-8000-0000000000c3';
UPDATE public.users SET role='owner' WHERE id='8a23b719-a923-4a18-bd6e-04972097fb4b'
  AND role IS DISTINCT FROM 'owner';

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
 ('10970000-0000-4000-8000-0000000000a1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('10970000-0000-4000-8000-0000000000a2','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
 ('10970000-0000-4000-8000-0000000000a1','10970000-0000-4000-8000-000000000001','descendants'),
 ('10970000-0000-4000-8000-0000000000a2','10970000-0000-4000-8000-000000000002','descendants');

INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
 ('10970000-0000-4000-8000-0000000000a1','FINANCIAL_SETTLEMENT_APPROVE','10970000-0000-4000-8000-000000000001','8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('10970000-0000-4000-8000-0000000000a2','FINANCIAL_SETTLEMENT_APPROVE','10970000-0000-4000-8000-000000000002','8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.drivers(id, user_id, full_name) VALUES
 ('10970000-0000-4000-8000-0000000000d1','10970000-0000-4000-8000-0000000000c1','1097 captain one'),
 ('10970000-0000-4000-8000-0000000000d2','10970000-0000-4000-8000-0000000000c2','1097 captain two'),
 ('10970000-0000-4000-8000-0000000000d3','10970000-0000-4000-8000-0000000000c3','1097 captain three');

INSERT INTO public.withdrawal_requests(id, driver_id, amount, status) VALUES
 ('10970000-0000-4000-8000-0000000000e1','10970000-0000-4000-8000-0000000000d1',100,'pending'),
 ('10970000-0000-4000-8000-0000000000e2','10970000-0000-4000-8000-0000000000d2',100,'pending'),
 ('10970000-0000-4000-8000-0000000000e3','10970000-0000-4000-8000-0000000000d3',100,'pending');

DO $$
DECLARE
  v_a    uuid := '10970000-0000-4000-8000-0000000000a1';
  v_o    uuid := '10970000-0000-4000-8000-0000000000a2';
  v_cap  uuid := '10970000-0000-4000-8000-0000000000c1';
  v_ow   uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_w1   uuid := '10970000-0000-4000-8000-0000000000e1';
  v_w2   uuid := '10970000-0000-4000-8000-0000000000e2';
  v_w3   uuid := '10970000-0000-4000-8000-0000000000e3';
  v_res  jsonb;
  v_st   jsonb;
  v_status text;
  v_src  text;
BEGIN
  -- T1 before any financial admin covers the region, the state says the owner is the approver
  -- and names no admin. Both the door and the report read this one function.
  v_st := public._captain_withdrawal_approval_state(v_w1);
  ASSERT v_st->>'state' = 'owner_no_financial_admin',
    format('1097 FAIL: with no covering financial admin the state was %s, not owner_no_financial_admin (%s)',
           coalesce(v_st->>'state','NULL'), v_st::text);
  ASSERT jsonb_array_length(v_st->'admins') = 0,
    format('1097 FAIL: the state named admins although the grant covers another region (%s)', v_st::text);

  -- T2 an authenticated captain is not an approver, admin or not
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_cap,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w1, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'code' = 'FORBIDDEN',
    format('1097 FAIL: a captain approved his own withdrawal under the fallback (%s)', v_res::text);
  SELECT status INTO v_status FROM public.withdrawal_requests WHERE id = v_w1;
  ASSERT v_status = 'pending', '1097 FAIL: the refused approval changed the request';

  -- T3 with no financial admin, the owner approves and the row records the fallback
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w1, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('1097 FAIL: the owner could not approve while no financial admin existed (%s)', v_res::text);
  SELECT status, approval_source INTO v_status, v_src FROM public.withdrawal_requests WHERE id = v_w1;
  ASSERT v_status = 'approved', '1097 FAIL: the owner''s approval did not land';
  ASSERT v_src = 'owner_no_financial_admin',
    format('1097 FAIL: an owner approval under the fallback recorded approval_source=%s', coalesce(v_src,'NULL'));

  -- T4 the region now has a covering financial admin (already inserted above, active and granted
  -- on region 1097R1). The state flips, and it names exactly that admin.
  v_st := public._captain_withdrawal_approval_state(v_w2);
  ASSERT v_st->>'state' = 'financial_admin',
    format('1097 FAIL: with a covering financial admin the state was %s (%s)',
           coalesce(v_st->>'state','NULL'), v_st::text);
  ASSERT v_st->'admins' @> to_jsonb(v_a),
    format('1097 FAIL: the covering financial admin is not in the state''s admin list (%s)', v_st::text);
  ASSERT NOT (v_st->'admins' @> to_jsonb(v_o)),
    format('1097 FAIL: an admin granted on another region counts as covering this one (%s)', v_st::text);

  -- T5 THE FALLBACK ENDS: the same owner, the same door, now refused, and nothing changed.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w2, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'code' = 'FORBIDDEN',
    format('1097 FAIL: the owner approved after a financial admin was appointed (%s)', v_res::text);
  SELECT status INTO v_status FROM public.withdrawal_requests WHERE id = v_w2;
  ASSERT v_status = 'pending', '1097 FAIL: the refused owner approval changed the request';

  -- T6 an admin whose grant covers a different region is not the approver either
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_o,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w2, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'code' = 'FORBIDDEN',
    format('1097 FAIL: an admin whose grant covers another region approved (%s)', v_res::text);

  -- T7 the covering financial admin approves, and the row says which approver it was
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w2, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('1097 FAIL: the covering financial admin could not approve (%s)', v_res::text);
  SELECT status, approval_source INTO v_status, v_src FROM public.withdrawal_requests WHERE id = v_w2;
  ASSERT v_status = 'approved', '1097 FAIL: the financial admin''s approval did not land';
  ASSERT v_src = 'financial_admin',
    format('1097 FAIL: a financial admin approval recorded approval_source=%s', coalesce(v_src,'NULL'));

  -- T8 the two approvals are distinguishable in the record, which is the audit requirement
  ASSERT (SELECT count(DISTINCT approval_source) FROM public.withdrawal_requests
           WHERE id IN (v_w1, v_w2)) = 2,
    '1097 FAIL: the owner fallback and the financial admin approval look identical in the record';

  -- T9 a captain with no region is refused by name rather than falling back to the owner
  v_st := public._captain_withdrawal_approval_state(v_w3);
  ASSERT v_st->>'state' = 'region_unresolved',
    format('1097 FAIL: a captain with no region resolved to %s (%s)',
           coalesce(v_st->>'state','NULL'), v_st::text);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w3, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT coalesce(v_res->>'ok','false') <> 'true',
    format('1097 FAIL: an unresolved region fell back to the owner instead of refusing (%s)', v_res::text);
  SELECT status INTO v_status FROM public.withdrawal_requests WHERE id = v_w3;
  ASSERT v_status = 'pending', '1097 FAIL: the unresolved-region refusal changed the request';
END $$;

ROLLBACK;
