-- Run after 676. Fixtures rolled back.
-- Verifies:
--   A. the owner can approve an offer through the approvals center
--      (decide_approval_request no longer raises 'Unsupported request type');
--   B. the owner can publish an offer through the approvals center, and
--      publishing stamps starts_at when it is NULL;
--   C. a supervisor with no OFFER_APPROVE grant cannot approve one
--      (658's explicit-grant rule, owner passes / delegate needs a grant);
--   D. deciding an approval for an offer that does not exist raises
--      'Offer not found', not 'Unsupported request type'.
--
-- The merchant carries no coordinates, so its region is NULL: under 658 a
-- non-owner then needs an UNSCOPED grant, which the supervisor in C does
-- not hold. The owner path needs no region at all (owner bypass in
-- _exec_requires_grant). Without 676, A, B and D all fail with
-- 'Unsupported request type' and C fails with the same text instead of
-- the grant error, so this file is a regression test for the dead branch.

BEGIN;

DO $$
DECLARE
  own  uuid := gen_random_uuid();
  supA uuid := gen_random_uuid();
  supB uuid := gen_random_uuid();
  cust uuid := gen_random_uuid();
  merch uuid := gen_random_uuid();
  off1 uuid := gen_random_uuid();
  off2 uuid := gen_random_uuid();
  off3 uuid := gen_random_uuid();
  v_req uuid;
  v_err text;
  v_active boolean;
  v_starts timestamptz;
  v_audits int;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[own,supA,supB,cust]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own,  own::text||'@x.invalid',  'owner',    'active'),
    (supA, supA::text||'@x.invalid', 'admin',    'active'),
    (supB, supB::text||'@x.invalid', 'admin',    'active'),
    (cust, cust::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (supA, supB, true),
    (supB, own, true);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
    SELECT z, '00000000-0000-0000-0000-000000000101'::uuid, 'descendants', own
      FROM unnest(ARRAY[supA,supB]) z;

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open)
    VALUES (merch, cust, 'Test shop 676', cust::text||'@x.invalid', 'other', 'active', true);

  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value, is_active, starts_at)
    VALUES
      (off1, merch, 'Offer one 676', 'percentage', 10, false, NULL),
      (off2, merch, 'Offer two 676', 'percentage', 10, false, NULL),
      (off3, merch, 'Offer three 676', 'percentage', 10, false, NULL);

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

  -- ─── C. a zero-grant supervisor cannot approve offer 3 ─────────────────
  PERFORM set_config('request.jwt.claim.sub', supA::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supA,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_req := public.submit_approval_request(
    'offer_approve', 'offer', off3,
    jsonb_build_object('offer_id', off3::text), 'test 676C', supB);
  PERFORM set_config('request.jwt.claim.sub', supB::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supB,'role','authenticated')::text, true);
  BEGIN
    PERFORM public.decide_approval_request(v_req, 'approve', NULL);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%OFFER_APPROVE%',
    format('676: a supervisor without the grant decided an offer approval (%s)', v_err);
  SELECT is_active INTO v_active FROM public.offers WHERE id = off3;
  ASSERT v_active IS FALSE,
    '676: the failed approval still made the offer live';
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
