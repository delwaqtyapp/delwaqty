-- Run after migration 805. Everything is rolled back.
-- Fixtures: two root regions, two captains in the second one each with a pending
-- withdrawal, an admin whose grant covers only the first root region, an admin
-- whose grant covers the captains' region, and the owner.
BEGIN;

INSERT INTO public.regions(id, code, type, name_ar, name_en) VALUES
 ('80500000-0000-4000-8000-000000000001','805R1','governorate','805R1','805 Root 1'),
 ('80500000-0000-4000-8000-000000000002','805R2','governorate','805R2','805 Root 2')
ON CONFLICT (id) DO NOTHING;

INSERT INTO auth.users(id, email) VALUES
 ('80500000-0000-4000-8000-0000000000a1','805-admin-a@805.invalid'),
 ('80500000-0000-4000-8000-0000000000b1','805-admin-b@805.invalid'),
 ('80500000-0000-4000-8000-0000000000c1','805-captain1@805.invalid'),
 ('80500000-0000-4000-8000-0000000000c2','805-captain2@805.invalid'),
 ('8a23b719-a923-4a18-bd6e-04972097fb4b','805-owner@805.invalid')
ON CONFLICT (id) DO NOTHING;

UPDATE public.users SET role='admin', user_type='admin', account_status='active'
 WHERE id IN ('80500000-0000-4000-8000-0000000000a1','80500000-0000-4000-8000-0000000000b1');
UPDATE public.users SET region_id='80500000-0000-4000-8000-000000000002'
 WHERE id IN ('80500000-0000-4000-8000-0000000000c1','80500000-0000-4000-8000-0000000000c2');
UPDATE public.users SET role='owner' WHERE id='8a23b719-a923-4a18-bd6e-04972097fb4b'
  AND role IS DISTINCT FROM 'owner';

INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
 ('80500000-0000-4000-8000-0000000000a1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('80500000-0000-4000-8000-0000000000b1','8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
 ('80500000-0000-4000-8000-0000000000a1','80500000-0000-4000-8000-000000000001','descendants'),
 ('80500000-0000-4000-8000-0000000000b1','80500000-0000-4000-8000-000000000002','descendants');

INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
 ('80500000-0000-4000-8000-0000000000a1','FINANCIAL_SETTLEMENT_APPROVE','80500000-0000-4000-8000-000000000001','8a23b719-a923-4a18-bd6e-04972097fb4b'),
 ('80500000-0000-4000-8000-0000000000b1','FINANCIAL_SETTLEMENT_APPROVE','80500000-0000-4000-8000-000000000002','8a23b719-a923-4a18-bd6e-04972097fb4b');

INSERT INTO public.drivers(id, user_id, full_name) VALUES
 ('80500000-0000-4000-8000-0000000000d1','80500000-0000-4000-8000-0000000000c1','805 captain one'),
 ('80500000-0000-4000-8000-0000000000d2','80500000-0000-4000-8000-0000000000c2','805 captain two');

INSERT INTO public.withdrawal_requests(id, driver_id, amount, status) VALUES
 ('80500000-0000-4000-8000-0000000000e1','80500000-0000-4000-8000-0000000000d1',100,'pending'),
 ('80500000-0000-4000-8000-0000000000e2','80500000-0000-4000-8000-0000000000d2',100,'pending');

DO $$
DECLARE
  v_a uuid := '80500000-0000-4000-8000-0000000000a1';
  v_b uuid := '80500000-0000-4000-8000-0000000000b1';
  v_ow uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_w1 uuid := '80500000-0000-4000-8000-0000000000e1';
  v_w2 uuid := '80500000-0000-4000-8000-0000000000e2';
  v_res jsonb;
  v_status text;
BEGIN
  -- T1 an admin whose grant covers root 1 only must not approve a withdrawal
  -- for a captain in root 2. Against 749 alone this call succeeds, which is the
  -- hole 805 closes.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w1, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'code' = 'FORBIDDEN',
    format('805 FAIL: an admin whose grant covers one root region approved a withdrawal for a captain in another (%s)', v_res::text);
  SELECT status INTO v_status FROM public.withdrawal_requests WHERE id = v_w1;
  ASSERT v_status = 'pending', '805 FAIL: the refused approval changed the request status';

  -- T2 the admin whose grant covers the captain's region still approves
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_b,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w1, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true', format('805 FAIL: the admin whose grant covers the captain''s region could not approve (%s)', v_res::text);
  SELECT status INTO v_status FROM public.withdrawal_requests WHERE id = v_w1;
  ASSERT v_status = 'approved', '805 FAIL: the approval did not land';

  -- T3 the owner keeps his path
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w2, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true', format('805 FAIL: the owner could not approve a withdrawal (%s)', v_res::text);
END $$;

ROLLBACK;
