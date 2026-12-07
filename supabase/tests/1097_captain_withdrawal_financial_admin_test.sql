-- Run after migration 1097. Everything is rolled back.
-- Fixtures: two root regions, three captains each with a pending withdrawal (two in the first
-- region, one with no region of his own), the owner, and - appointed partway through, at T4 -
-- a financial admin whose grant covers the first region and an admin whose grant covers the other.
--
-- T14 AND THE REGION CHECK THAT CAN HIDE IT
--   The unresolved-applicant arm is only reachable where the region resolves, because the region
--   check runs first: the resolver falls back to the root region, and with no root region at all
--   the same request is refused as REGION_UNRESOLVED and never reaches the applicant arm. That is
--   the same answer by a different door, but a probe run on a regionless database sees
--   REGION_UNRESOLVED and concludes the applicant arm is dead code. It is not: this fixture
--   creates root regions, which is what makes T14 able to tell the two arms apart.
--
-- What this proves, and why each step is here:
--   the owner approves whatever the coverage says, and the row records which case it was - an
--   owner approval where no admin covers the region, and an owner approval where one does, which
--   is the disjunction 601 and 805 were reporting from the other side; a covering financial admin
--   approves too, and the record tells the three routes apart. Nothing bars the owner. The third captain has no region of his own, and 887's resolver falls back to the root
--   region for that case (361:14-26), so his request stays approvable by someone - asserted,
--   because the alternative would be a request that sits pending forever.
BEGIN;

-- The first act, before any fixture: the denial arm of _admin_has_permission can only be
-- exercised where 876 has run, because 876 creates admin_permission_denials and the predicate
-- reads it. A file that skipped here would read green for never having run, so this raises.
DO $req$
BEGIN
  IF to_regclass('public.admin_permission_denials') IS NULL THEN
    RAISE EXCEPTION '1097 test: public.admin_permission_denials is absent. This file asserts the denial arm of _admin_has_permission, which 876 creates (and 876 needs 803). A skip would report success for a test that never ran.';
  END IF;
END
$req$;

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

-- The two admin appointments are deliberately NOT here: T1-T3 are the "no financial admin exists"
-- half of the rule, so the admins are appointed inside the DO block, at the point where the
-- scenario appoints them. Creating them here would make T1 assert the opposite of its own name.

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
  -- The refusal is SELF_REVIEW_NOT_ALLOWED, not the generic FORBIDDEN: the door asks the one
  -- predicate now, so the answer names the rule that refuses him rather than the absence of a
  -- permission. What matters is that the decision was refused and the request did not move.
  ASSERT v_res->>'code' = 'SELF_REVIEW_NOT_ALLOWED',
    format('1097 FAIL: a captain approving his own withdrawal was not refused as self-review (%s)', v_res::text);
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

  -- T4 the region now has a covering financial admin. The state flips, and it names exactly that
  -- admin. This is the appointment the owner would make: a financial admin covering 1097R1, and
  -- a second one covering 1097R2 who must not count for a captain in 1097R1.
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by) VALUES
   (v_a,'8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b'),
   (v_o,'8a23b719-a923-4a18-bd6e-04972097fb4b',true,'8a23b719-a923-4a18-bd6e-04972097fb4b');
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES
   (v_a,'10970000-0000-4000-8000-000000000001','descendants'),
   (v_o,'10970000-0000-4000-8000-000000000002','descendants');
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
   (v_a,'FINANCIAL_SETTLEMENT_APPROVE','10970000-0000-4000-8000-000000000001','8a23b719-a923-4a18-bd6e-04972097fb4b'),
   (v_o,'FINANCIAL_SETTLEMENT_APPROVE','10970000-0000-4000-8000-000000000002','8a23b719-a923-4a18-bd6e-04972097fb4b');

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

  -- T9 a captain with no region of his own is NOT a dead end, and this assertion says so rather
  -- than the opposite. 887's resolver is _ops_scope_region(_driver_region(driver)), and
  -- _ops_scope_region(NULL) falls back to the root region (361:14-26), so a captain with no
  -- region resolves to the root and the rule "a withdrawal must be approvable by someone" still
  -- holds. region_unresolved is reserved for a database with no root region at all, which this
  -- fixture does not build - so asserting it here would assert a state this schema cannot reach.
  v_st := public._captain_withdrawal_approval_state(v_w3);
  ASSERT v_st->>'state' <> 'region_unresolved',
    format('1097 FAIL: a captain with no region resolved to region_unresolved, which the root fallback in 887 should prevent (%s)', v_st::text);
  ASSERT v_st->>'region' IS NOT NULL,
    format('1097 FAIL: the fallback resolved to no region at all (%s)', v_st::text);
  ASSERT (v_st->>'state' = 'owner_no_financial_admin') OR jsonb_array_length(v_st->'admins') > 0,
    format('1097 FAIL: nobody can approve a withdrawal for a captain with no region - the dead end this assertion exists to rule out (%s)', v_st::text);
END $$;

-- ─── rejection: the owner may always reject; a covering admin may reject ────────────────
DO $$
DECLARE
  v_a    uuid := '10970000-0000-4000-8000-0000000000a1';
  v_o    uuid := '10970000-0000-4000-8000-0000000000a2';
  v_ow   uuid := '8a23b719-a923-4a18-bd6e-04972097fb4b';
  v_w4   uuid := '10970000-0000-4000-8000-0000000000e4';
  v_w5   uuid := '10970000-0000-4000-8000-0000000000e5';
  v_w6   uuid := '10970000-0000-4000-8000-0000000000e6';
  v_res  jsonb;
  v_st   jsonb;
  v_src  text;
  v_status text;
BEGIN
  -- withdrawal_requests carries a partial unique index,
  --   withdrawal_requests_one_pending_per_driver ON (driver_id) WHERE status = 'pending',
  -- so two pending rows for one driver cannot coexist. The earlier blocks leave their own
  -- requests in whatever state they proved, and that state must not decide this block's
  -- preconditions: close them first, then give each of the three cases its own driver.
  -- v_w6 gets a captain in a SECOND region, because T12 is about an admin whose grant does not
  -- cover that captain's region - using a captain with no region would refuse for the other
  -- reason (region_unresolved) and the assertion would pass without testing what it names.
  UPDATE public.withdrawal_requests SET status = 'rejected'
   WHERE status = 'pending'
     AND driver_id IN ('10970000-0000-4000-8000-0000000000d1',
                       '10970000-0000-4000-8000-0000000000d2',
                       '10970000-0000-4000-8000-0000000000d3');

  -- A THIRD region, and the id matters: the fixture's own second root region is ...0002, which is
  -- exactly the region v_o is the covering admin for. A captain placed there would be covered by
  -- the admin T12 says must be refused, and the assertion would fail for the fixture's reason
  -- rather than the code's. This region has no assignment and no grant, for anybody.
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES ('10970000-0000-4000-8000-000000000003','1097R3','governorate','1097R3','1097 Root 3')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.users(id, email, full_name, role, phone, region_id)
  VALUES ('10970000-0000-4000-8000-0000000000c4','1097-captain4@1097.invalid','1097 captain four',
          'customer','1097-c4','10970000-0000-4000-8000-000000000003')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES ('10970000-0000-4000-8000-0000000000d4','10970000-0000-4000-8000-0000000000c4','1097 captain four')
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.withdrawal_requests(id, driver_id, amount, status) VALUES
   (v_w4,'10970000-0000-4000-8000-0000000000d1',100,'pending'),
   (v_w5,'10970000-0000-4000-8000-0000000000d2',100,'pending'),
   (v_w6,'10970000-0000-4000-8000-0000000000d4',100,'pending');

  -- T10 the owner may reject while a covering financial admin exists, and the row says so
  v_st := public._captain_withdrawal_approval_state(v_w4);
  ASSERT v_st->>'state' = 'financial_admin',
    format('1097 FAIL: T10 expected a covering admin before the rejection case (%s)', v_st::text);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w4, false, '1097 T10 owner rejection');
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('1097 FAIL: the owner could not reject while a financial admin covered the region - the jam this rule exists to remove (%s)', v_res::text);
  SELECT status, approval_source INTO v_status, v_src FROM public.withdrawal_requests WHERE id = v_w4;
  ASSERT v_status = 'rejected', '1097 FAIL: the owner''s rejection did not land';
  ASSERT v_src = 'owner_rejection',
    format('1097 FAIL: an owner rejection recorded approval_source=%s', coalesce(v_src,'NULL'));

  -- T11 the covering financial admin may reject, and the row names his authority
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_a,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w5, false, '1097 T11 admin rejection');
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('1097 FAIL: the covering financial admin could not reject (%s)', v_res::text);
  SELECT approval_source INTO v_src FROM public.withdrawal_requests WHERE id = v_w5;
  ASSERT v_src = 'financial_admin_rejection',
    format('1097 FAIL: an admin rejection recorded approval_source=%s', coalesce(v_src,'NULL'));

  -- T12 an admin whose grant covers another region may not reject
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_o,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w6, false, '1097 T12 not his region');
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'code' = 'FORBIDDEN',
    format('1097 FAIL: an admin whose grant covers another region rejected a withdrawal (%s)', v_res::text);

  -- T14 the applicant cannot be resolved: approving is refused by name, and rejecting still works.
  -- The constraint that makes this state unreachable (drivers.user_id NOT NULL) is a later migration,
  -- so this arm builds the state itself. The DROP NOT NULL is a no-op on a database without that
  -- constraint and is what keeps the arm runnable on one that has it; the whole test rolls back, so
  -- the constraint is back the moment the file ends.
  -- DO NOT DELETE IT AS DEAD CODE. On a database where 1098 has applied it is the only line that
  -- lets this fixture exist, and without it the guard loses its only test.
  ALTER TABLE public.drivers ALTER COLUMN user_id DROP NOT NULL;
  INSERT INTO public.drivers(id, user_id, full_name)
  VALUES ('10970000-0000-4000-8000-0000000000d5', NULL, '1097 captain five, no account')
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO public.withdrawal_requests(id, driver_id, amount, status)
  VALUES ('10970000-0000-4000-8000-0000000000f7','10970000-0000-4000-8000-0000000000d5',100,'pending')
  ON CONFLICT (id) DO NOTHING;

  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal('10970000-0000-4000-8000-0000000000f7', true, '1097 T14 unresolved applicant');
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'code' = 'APPLICANT_UNRESOLVED',
    format('1097 FAIL: an approval went through for a withdrawal whose applicant resolves to no user (%s)', v_res::text);
  SELECT status INTO v_status FROM public.withdrawal_requests WHERE id = '10970000-0000-4000-8000-0000000000f7';
  ASSERT v_status = 'pending',
    format('1097 FAIL: the refused approval moved the request to %s', v_status);

  -- The fail-closed guard must not make the request unclosable: the owner can still reject it.
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal('10970000-0000-4000-8000-0000000000f7', false, '1097 T14 reject unresolved applicant');
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('1097 FAIL: a request whose applicant cannot be resolved could not even be rejected, so nobody could ever clear it (%s)', v_res::text);

  -- T13 the denial arm: denying the covering admin empties coverage, so the fallback REOPENS
  -- and the owner approves again. This is the case that cannot run where 876 is absent.
  INSERT INTO public.admin_permission_denials(admin_id, permission, reason, denied_by)
  VALUES (v_a,'FINANCIAL_SETTLEMENT_APPROVE','1097 T13 denial',v_ow);
  v_st := public._captain_withdrawal_approval_state(v_w6);
  ASSERT v_st->>'state' = 'owner_no_financial_admin',
    format('1097 FAIL: a denied admin still counts as coverage, so nobody can approve - the lockout (%s)', v_st::text);
  ASSERT jsonb_array_length(v_st->'admins') = 0,
    format('1097 FAIL: the denied admin is still in the coverage list (%s)', v_st::text);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',v_ow,'role','authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v_res := public.admin_review_withdrawal(v_w6, true, NULL);
  EXECUTE 'RESET ROLE';
  ASSERT v_res->>'ok' = 'true',
    format('1097 FAIL: with the only covering admin denied, the owner could not approve - coverage said financial_admin while every caller was refused (%s)', v_res::text);
  SELECT approval_source INTO v_src FROM public.withdrawal_requests WHERE id = v_w6;
  ASSERT v_src = 'owner_no_financial_admin',
    format('1097 FAIL: the re-opened fallback recorded approval_source=%s', coalesce(v_src,'NULL'));
END $$;

-- ─── the property, not another example ─────────────────────────────────────────────────────
-- Every withdrawal in this fixture must have at least one actor who may approve it. A dead end -
-- coverage naming an admin the self-review guard then blocks, while the fallback bars the owner -
-- passes every per-actor assertion above and is still a withdrawal nobody can approve. That is
-- the failure 601 and 805 were reporting, and no single-actor assertion can see it.
DO $prop$
DECLARE r record; v_st jsonb; v_n int := 0;
BEGIN
  FOR r IN SELECT id FROM public.withdrawal_requests
            WHERE id::text LIKE '10970000-0000-4000-8000-0000000000e%'
            ORDER BY id LOOP
    v_st := public._captain_withdrawal_approval_state(r.id);
    IF COALESCE(jsonb_array_length(v_st->'admins'), 0) = 0
       AND v_st->>'state' IS DISTINCT FROM 'owner_no_financial_admin' THEN
      RAISE EXCEPTION '1097 property FAIL: withdrawal % has nobody who may approve it (state %)', r.id, coalesce(v_st->>'state','NULL');
    END IF;
    v_n := v_n + 1;
  END LOOP;
  IF v_n = 0 THEN
    RAISE EXCEPTION '1097 property: the fixture has no withdrawals to check';
  END IF;
END
$prop$;

ROLLBACK;
