-- Run after 676. Fixtures rolled back.
-- Verifies:
--   A. the owner can approve an offer through the approvals center
--      (decide_approval_request no longer raises 'Unsupported request type');
--   B. the owner can publish an offer through the approvals center, and
--      publishing stamps starts_at when it is NULL;
--   C1. a supervisor inside the offer's region with no OFFER_APPROVE grant is
--       refused by the grant check (658's explicit-grant rule, owner passes /
--       delegate needs a grant);
--   C2. a supervisor holding OFFER_APPROVE but outside the offer's region is
--       refused by the region check. 803 orders region before grant, so one
--       fixture that is both out of region and ungranted cannot say which
--       condition it tripped: C1 and C2 each assert exactly one;
--   D. deciding an approval for an offer that does not exist raises
--      'Offer not found', not 'Unsupported request type'.
--
-- The merchant carries no coordinates, so its region is NULL and
-- _offer_exec_approve falls back to the root region (_ops_scope_region(NULL)),
-- which is non-NULL, so 803's region check runs for every non-owner. C1 places
-- an ungranted supervisor inside that region; C2 places a granted supervisor
-- outside it. Each condition needs its own requester as well as its own actor:
-- submit_approval_request only accepts a required approver who is an owner or
-- who supervises the requester (is_supervisor_of(approver, auth.uid())), so C1
-- submits as supD, supervised by supC, and C2 submits as supA, supervised by
-- supB. Naming the approver from a requester he does not supervise is refused
-- at submit, before any grant or region check runs. They also need separate
-- offers: approval_requests_pending_unique covers (request_type, entity_id)
-- while state is 'pending', and a decide that is refused rolls back inside the
-- test's exception block, so C1's request is still pending when C2 submits.
-- The owner path needs no region at all (owner bypass in
-- _exec_requires_grant). Without 676, A, B and D all fail with
-- 'Unsupported request type' and C fails with the same text instead of
-- the grant error, so this file is a regression test for the dead branch.

BEGIN;

DO $$
DECLARE
  own  uuid := gen_random_uuid();
  supA uuid := gen_random_uuid();
  supB uuid := gen_random_uuid();
  supC uuid := gen_random_uuid();
  supD uuid := gen_random_uuid();
  r676_root uuid := gen_random_uuid();
  r676_other uuid := gen_random_uuid();
  v_root uuid;
  cust uuid := gen_random_uuid();
  merch uuid := gen_random_uuid();
  off1 uuid := gen_random_uuid();
  off2 uuid := gen_random_uuid();
  off3 uuid := gen_random_uuid();
  off4 uuid := gen_random_uuid();
  v_req uuid;
  v_req2 uuid;
  v_err text;
  v_active boolean;
  v_starts timestamptz;
  v_audits int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[own,supA,supB,supC,supD,cust]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own,  own::text||'@x.invalid',  'owner',    'active'),
    (supA, supA::text||'@x.invalid', 'admin',    'active'),
    (supB, supB::text||'@x.invalid', 'admin',    'active'),
    (supC, supC::text||'@x.invalid', 'admin',    'active'),
    (supD, supD::text||'@x.invalid', 'admin',    'active'),
    (cust, cust::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (supA, supB, true),
    (supB, own, true),
    (supC, own, true),
    (supD, supC, true);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    SELECT z, '00000000-0000-0000-0000-000000000101'::uuid, 'descendants', own
      FROM unnest(ARRAY[supA]) z;

  -- C1 and C2 need two different region positions, and the offer's merchant has
  -- no coordinates, so _offer_exec_approve falls back to the root region
  -- (_ops_scope_region(NULL)). 1007 leaves the platform with exactly one root,
  -- so both fixture regions hang under it and v_root is read at run time rather
  -- than assumed.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
  INSERT INTO public.regions(id, code, type, name_ar, parent_region_id)
    VALUES (r676_root, 'T676-R', 'governorate', 'اختبار ٦٧٦',
            (SELECT id FROM public.regions WHERE parent_region_id IS NULL));
  v_root := public._ops_scope_region(NULL);
  INSERT INTO public.regions(id, code, type, name_ar, parent_region_id)
    VALUES (r676_other, 'T676-O', 'governorate', 'اختبار ٦٧٦ ب',
            (SELECT id FROM public.regions WHERE parent_region_id IS NULL));
  IF v_root IS NULL OR v_root = r676_other THEN
    RAISE EXCEPTION '676: could not separate the offer region from the out-of-region fixture';
  END IF;
  -- supC sits inside the offer's region and holds no grant; supB is moved
  -- outside it and is given OFFER_APPROVE, so each actor trips one condition.
  -- supB is moved off 0101 rather than given a second region: if 0101 happened
  -- to be the root region, a second assignment would leave him in scope and C2
  -- would approve the offer instead of refusing him.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (supC, v_root, 'descendants', own),
    (supB, r676_other, 'descendants', own);
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by)
    VALUES (supB, 'OFFER_APPROVE', NULL, own);

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open)
    VALUES (merch, cust, 'Test shop 676', cust::text||'@x.invalid', 'other', 'active', true);

  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value, is_active, starts_at)
    VALUES
      (off1, merch, 'Offer one 676', 'percentage', 10, false, NULL),
      (off2, merch, 'Offer two 676', 'percentage', 10, false, NULL),
      (off3, merch, 'Offer three 676', 'percentage', 10, false, NULL),
      (off4, merch, 'Offer four 676', 'percentage', 10, false, NULL);

  -- ─── A. owner approves offer 1 ──────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_req := public.submit_approval_request(
    'offer_approve', 'offer', off1,
    jsonb_build_object('offer_id', off1::text), 'test 676A', NULL::uuid);
  PERFORM public.decide_approval_request(v_req, 'approve', NULL);
  SELECT is_active INTO v_active FROM public.offers WHERE id = off1;
  ASSERT v_active IS TRUE,
    '676: the owner approving an offer did not make it live';
  SELECT count(*) INTO v_audits FROM public.activity_logs
   WHERE action = 'OFFER_APPROVED' AND resource_id = off1::text;
  ASSERT v_audits >= 1,
    '676: approving an offer wrote no OFFER_APPROVED audit row';
  PERFORM set_config('role','none',true);

  -- ─── B. owner publishes offer 2 ─────────────────────────────────────────
  PERFORM set_config('role','authenticated',true);
  v_req := public.submit_approval_request(
    'offer_publish', 'offer', off2,
    jsonb_build_object('offer_id', off2::text), 'test 676B', NULL::uuid);
  PERFORM public.decide_approval_request(v_req, 'approve', NULL);
  SELECT is_active, starts_at INTO v_active, v_starts FROM public.offers WHERE id = off2;
  ASSERT v_active IS TRUE,
    '676: the owner publishing an offer did not make it live';
  ASSERT v_starts IS NOT NULL,
    '676: publishing an offer did not stamp starts_at';
  PERFORM set_config('role','none',true);

  -- ─── C1. inside the offer's region, no OFFER_APPROVE grant ─────────────
  PERFORM set_config('request.jwt.claim.sub', supD::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supD,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_req := public.submit_approval_request(
    'offer_approve', 'offer', off3,
    jsonb_build_object('offer_id', off3::text), 'test 676C1', supC);
  PERFORM set_config('request.jwt.claim.sub', supC::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supC,'role','authenticated')::text, true);
  BEGIN
    PERFORM public.decide_approval_request(v_req, 'approve', NULL);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%OFFER_APPROVE has not been granted to you%',
    format('676 C1: a supervisor inside the region without the grant must be refused by the grant check (%s)', v_err);
  SELECT is_active INTO v_active FROM public.offers WHERE id = off3;
  ASSERT v_active IS FALSE,
    '676 C1: the failed approval still made the offer live';
  PERFORM set_config('role','none',true);

  -- ─── C2. holds OFFER_APPROVE, outside the offer's region ────────────────
  -- 803 checks region before grant, so this actor is refused on region even
  -- though he holds the permission. Asserting that message is the point: the
  -- grant message here would tell a supervisor who holds OFFER_APPROVE that he
  -- does not, which is why 803's order stands and the fixture was split.
  PERFORM set_config('request.jwt.claim.sub', supA::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supA,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_req2 := public.submit_approval_request(
    'offer_approve', 'offer', off4,
    jsonb_build_object('offer_id', off4::text), 'test 676C2', supB);
  PERFORM set_config('request.jwt.claim.sub', supB::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supB,'role','authenticated')::text, true);
  BEGIN
    PERFORM public.decide_approval_request(v_req2, 'approve', NULL);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%region is outside your scope%',
    format('676 C2: a supervisor holding the grant outside the region must be refused by the region check (%s)', v_err);
  ASSERT v_err NOT LIKE '%has not been granted to you%',
    format('676 C2: the region refusal must not also claim the grant is missing (%s)', v_err);
  SELECT is_active INTO v_active FROM public.offers WHERE id = off4;
  ASSERT v_active IS FALSE,
    '676 C2: the failed approval still made the offer live';
  PERFORM set_config('role','none',true);

  -- ─── D. unknown offer id ────────────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_req := public.submit_approval_request(
    'offer_approve', 'offer', gen_random_uuid(),
    jsonb_build_object('offer_id', gen_random_uuid()::text), 'test 676D', NULL::uuid);
  BEGIN
    PERFORM public.decide_approval_request(v_req, 'approve', NULL);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%Offer not found%',
    format('676: unknown offer did not raise Offer not found (%s)', v_err);
  ASSERT v_err NOT LIKE '%Unsupported request type%',
    '676: the dead branch is still there for unknown offers';
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
