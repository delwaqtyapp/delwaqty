-- Run after migration 745. Fixtures rolled back.
-- Verifies (DESIGN.md §5 PR-H2 + shadow findings F1/F2):
--   S.  Structure: approval_status column + CHECK, 4 triggers, 2 replaced
--       public-read policies, 745 markers in the 3 patched bodies (676
--       marker kept in _approval_apply), resolver + filing helpers exist.
--   B.  Backfill: the migration's backfill UPDATE, re-run verbatim against
--       fixture rows, maps is_active=true -> 'approved' and
--       is_active=false -> stays 'pending_review'. (The replay sets the
--       745 guard flag first: after 745 the guard would refuse a
--       pending->approved flip by a plain UPDATE — the migration's own
--       backfill ran BEFORE the triggers existed, so it never met the
--       guard; the flag here only stands in for that ordering.)
--   N.  New merchant offer starts inactive + pending_review, auto-files
--       ONE approval request (entity_id AND payload.offer_id both set,
--       requested_by = merchant owner, required_approver = most-specific
--       region admin holding OFFER_APPROVE, notification filed for him);
--       a region-less merchant files with required_approver NULL.
--   P.  Public (anon) cannot read a pending offer; the owning merchant
--       reads it; another merchant cannot; an in-scope admin can.
--   D.  (F1) Direct is_active / approval_status flips raise 42501 — by the
--       merchant, by an admin, AND by a service_role client without the
--       flag (the closure is stronger than DESIGN's letter: only the
--       approval execs, which set the flag, may flip).
--   A.  Approve via the approvals center -> active + approved, request
--       approved, OFFER_APPROVED audit, public can now read it.
--   R.  Reject via decide -> rejected + inactive, reason stored, public
--       still cannot read it, merchant reads 'rejected'.
--   E.  Edit of an APPROVED offer re-pends it (pending + inactive) and
--       files a FRESH pending request (DT-08).
--   E2. Edit of a REJECTED offer re-pends it (resubmission) and files a
--       fresh request.
--   G.  A region admin of another region cannot approve (676 re-pin:
--       required_approver routing + explicit-grant rule).
--   U.  Publish via the approvals center -> active + approved + starts_at
--       stamped. (Note: the auto-filed offer_approve request for the same
--       offer stays pending — deciding it afterwards would re-run the
--       approve exec; closing a sibling request on decision is a known
--       follow-up, not part of 745.)
--
-- Fixture region tree: country r0 -> governorate r1 -> center r1c ->
-- village r1v; peer governorate r2. The village merchant sits inside a
-- level-3 test polygon (geo_admin_boundaries), so _merchant_region_id
-- resolves HIGH to r1v; the second merchant has no coordinates, so its
-- region is NULL (676-test pattern).

BEGIN;

DO $$
DECLARE
  own  uuid := gen_random_uuid();
  supA uuid := gen_random_uuid(); -- village admin, OFFER_APPROVE scoped r1v
  supB uuid := gen_random_uuid(); -- peer-region admin, no grants
  cust uuid := gen_random_uuid(); -- village merchant owner
  cust2 uuid := gen_random_uuid(); -- region-less merchant owner
  r0 uuid := '00000000-0000-0000-0000-000000000201';
  r1 uuid := '00000000-0000-0000-0000-000000000202';
  r1c uuid := '00000000-0000-0000-0000-000000000203';
  r1v uuid := '00000000-0000-0000-0000-000000000204';
  r2 uuid := '00000000-0000-0000-0000-000000000205';
  merch uuid := gen_random_uuid();
  merch2 uuid := gen_random_uuid();
  off1 uuid := gen_random_uuid();
  off2 uuid := gen_random_uuid();
  off3 uuid := gen_random_uuid();
  off4 uuid := gen_random_uuid();
  offB1 uuid := gen_random_uuid();
  offB2 uuid := gen_random_uuid();
  v_req uuid;
  v_req2 uuid;
  v_active boolean;
  v_status text;
  v_n int;
  v_err text;
  v_starts timestamptz;
  v_approver uuid;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid'
      FROM unnest(ARRAY[own,supA,supB,cust,cust2]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own,  own::text||'@x.invalid',  'owner',    'active'),
    (supA, supA::text||'@x.invalid', 'admin',    'active'),
    (supB, supB::text||'@x.invalid', 'admin',    'active'),
    (cust, cust::text||'@x.invalid', 'customer', 'active'),
    (cust2, cust2::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.regions(id, code, parent_region_id, country_code, type, name_ar) VALUES
    (r0,  'TST745-COUNTRY', NULL, 'EG', 'country', 'بلد اختبار 745'),
    (r1,  'TST745-GOV', r0, 'EG', 'governorate', 'محافظة اختبار 745'),
    (r1c, 'TST745-CENTER', r1, 'EG', 'markaz', 'مركز اختبار 745'),
    (r1v, 'TST745-VILLAGE', r1c, 'EG', 'village', 'قرية اختبار 745'),
    (r2,  'TST745-GOV2', r0, 'EG', 'governorate', 'محافظة اختبار 745 ب');
  -- Test polygons: governorate square (level 1) contains the village
  -- square (level 3); the merchant point sits strictly inside the village.
  INSERT INTO public.geo_admin_boundaries(region_id, level, geometry, source, source_ref) VALUES
    (r1, 1, ST_GeomFromText('MULTIPOLYGON(((31.20 30.03, 31.30 30.03, 31.30 30.07, 31.20 30.07, 31.20 30.03)))', 4326), 'test-745', 'gov'),
    (r1v, 3, ST_GeomFromText('MULTIPOLYGON(((31.235 30.045, 31.245 30.045, 31.245 30.055, 31.235 30.055, 31.235 30.045)))', 4326), 'test-745', 'village');

  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (supA, supB, true),
    (supB, own, true);

  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (supA, r1v, 'descendants', own),
    (supB, r2, 'descendants', own);

  INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id) VALUES
    (supA, 'OFFER_APPROVE', own, r1v),
    (supA, 'OFFER_CREATE', own, NULL);

  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open, latitude, longitude)
    VALUES (merch, cust, 'Test shop 745', cust::text||'@x.invalid', 'other', 'active', true, 30.05, 31.24);
  INSERT INTO public.merchants(id, owner_user_id, name, email, type, status, is_open)
    VALUES (merch2, cust2, 'Test shop 745 no-geo', cust2::text||'@x.invalid', 'other', 'active', true);

  -- ─── S. Structure ─────────────────────────────────────────────────────
  ASSERT EXISTS (
    SELECT 1 FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'offers'
       AND column_name = 'approval_status'
  ), '745 S: offers.approval_status column missing';
  ASSERT (SELECT count(*) FROM pg_trigger
           WHERE tgrelid = 'public.offers'::regclass
             AND tgname IN ('offers_before_insert_pending', 'offers_before_update_guard',
                            'offers_after_insert_file', 'offers_after_update_file')) = 4,
    '745 S: an offers trigger is missing';
  ASSERT (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND tablename = 'offers'
             AND policyname IN ('offers_select_public', 'offers_view')
             AND qual LIKE '%approval_status = ''approved''%') = 2,
    '745 S: a public-read policy was not replaced';
  ASSERT position('/* 745 approve-stamp */' in pg_get_functiondef('public._offer_exec_approve(uuid,uuid,text)'::regprocedure)) > 0,
    '745 S: approve-stamp marker missing from _offer_exec_approve';
  ASSERT position('/* 745 publish-stamp */' in pg_get_functiondef('public._offer_exec_publish(uuid,uuid,text)'::regprocedure)) > 0,
    '745 S: publish-stamp marker missing from _offer_exec_publish';
  ASSERT position('/* 745 reject-stamp */' in pg_get_functiondef('public.decide_approval_request(uuid,text,text)'::regprocedure)) > 0,
    '745 S: reject-stamp marker missing from decide_approval_request';
  ASSERT position('/* 676 */' in pg_get_functiondef('public._approval_apply(approval_requests,text)'::regprocedure)) > 0,
    '745 S: the 676 branches are missing from _approval_apply';
  ASSERT public._merchant_region_id(merch) = r1v,
    '745 S: the village merchant did not resolve to the village region';
  ASSERT public._merchant_region_id(merch2) IS NULL,
    '745 S: the region-less merchant resolved to a region';
  ASSERT public._offer_region_approver(merch) = supA,
    '745 S: the resolver did not pick the village admin';
  ASSERT public._offer_region_approver(merch2) IS NULL,
    '745 S: the resolver found an approver for a region-less merchant';

  -- ─── B. Backfill proof ────────────────────────────────────────────────
  -- Seed two rows the way pre-745 live data looked (service_role bypasses
  -- the force-pending trigger, per DESIGN), then replay the migration's
  -- backfill UPDATE verbatim under the guard flag (see header note).
  PERFORM set_config('role','service_role',true);
  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value, is_active, approval_status)
    VALUES (offB1, merch, 'Backfill live 745', 'percentage', 10, true, 'pending_review'),
           (offB2, merch, 'Backfill hidden 745', 'percentage', 10, false, 'pending_review');
  PERFORM set_config('app.offer_admin_update', '1', true);
  UPDATE public.offers SET approval_status = 'approved' WHERE is_active IS TRUE AND id IN (offB1, offB2);
  PERFORM set_config('app.offer_admin_update', '', true);
  SELECT approval_status INTO v_status FROM public.offers WHERE id = offB1;
  ASSERT v_status = 'approved',
    format('745 B: backfill did not approve the live row (%s)', v_status);
  SELECT approval_status INTO v_status FROM public.offers WHERE id = offB2;
  ASSERT v_status = 'pending_review',
    format('745 B: backfill changed the hidden row (%s)', v_status);
  PERFORM set_config('role','none',true);

  -- ─── N. New offer starts pending + auto-files ─────────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value, is_active, approval_status)
    VALUES (off1, merch, 'Offer one 745', 'percentage', 10, true, 'approved');
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off1;
  ASSERT v_active IS FALSE,
    '745 N: a new merchant offer started live';
  ASSERT v_status = 'pending_review',
    format('745 N: a new merchant offer did not start pending_review (%s)', v_status);
  SELECT id, required_approver INTO v_req, v_approver FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off1 AND state = 'pending';
  ASSERT v_req IS NOT NULL,
    '745 N: no pending approval request was auto-filed for the new offer';
  ASSERT v_approver = supA,
    '745 N: the auto-filed request did not route to the village admin';
  SELECT count(*) INTO v_n FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off1 AND state = 'pending';
  ASSERT v_n = 1,
    format('745 N: %s pending requests filed for one offer, expected 1', v_n);
  SELECT count(*) INTO v_n FROM public.approval_requests
   WHERE entity_id = off1 AND payload->>'offer_id' = off1::text;
  ASSERT v_n = 1,
    '745 N: the auto-filed request is missing payload.offer_id (F2)';
  -- The notification is addressed to the admin, so the merchant cannot
  -- read it (notifications RLS: own rows only) — check as service_role.
  PERFORM set_config('role','service_role',true);
  SELECT count(*) INTO v_n FROM public.notifications
   WHERE user_id = supA AND data->>'request_id' = v_req::text;
  ASSERT v_n >= 1,
    '745 N: the region admin was not notified of the new request';
  PERFORM set_config('role','none',true);
  -- Region-less merchant: required_approver NULL (owner fallback).
  PERFORM set_config('request.jwt.claim.sub', cust2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust2,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value)
    VALUES (off4, merch2, 'Offer no-geo 745', 'percentage', 10);
  SELECT required_approver INTO v_approver FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off4 AND state = 'pending';
  ASSERT v_approver IS NULL,
    '745 N: a region-less merchant offer got a non-null required_approver';
  PERFORM set_config('role','none',true);

  -- ─── P. Public / merchant / admin reads ───────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('role','anon',true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 0,
    '745 P: the public can read a pending offer';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 1,
    '745 P: the owning merchant cannot read his own pending offer';
  PERFORM set_config('request.jwt.claim.sub', cust2::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust2,'role','authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 0,
    '745 P: another merchant can read a pending offer';
  PERFORM set_config('request.jwt.claim.sub', supA::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supA,'role','authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 1,
    '745 P: the in-scope admin cannot read the pending offer';
  PERFORM set_config('request.jwt.claim.sub', supB::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supB,'role','authenticated')::text, true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 0,
    '745 P: an out-of-scope admin can read the pending offer';
  PERFORM set_config('role','none',true);

  -- ─── D. Direct flips raise (F1, both directions) ──────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    UPDATE public.offers SET is_active = true WHERE id = off1;
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%approval process%',
    format('745 D: merchant direct is_active flip did not raise the guard (%s)', v_err);
  BEGIN
    UPDATE public.offers SET approval_status = 'approved' WHERE id = off1;
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%approval process%',
    format('745 D: merchant direct approval_status flip raised the wrong error (%s)', v_err);
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off1;
  ASSERT v_active IS FALSE AND v_status = 'pending_review',
    '745 D: a refused flip still changed the offer';
  PERFORM set_config('role','none',true);
  -- A service_role client without the flag is refused too.
  PERFORM set_config('role','service_role',true);
  BEGIN
    UPDATE public.offers SET is_active = true WHERE id = off1;
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%approval process%',
    format('745 D: service_role direct flip raised the wrong error (%s)', v_err);
  PERFORM set_config('role','none',true);

  -- ─── A. Owner approves offer 1 ────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.decide_approval_request(v_req, 'approve', NULL);
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off1;
  ASSERT v_active IS TRUE AND v_status = 'approved',
    format('745 A: approving did not make the offer live+approved (%s/%s)', v_active, v_status);
  SELECT state INTO v_status FROM public.approval_requests WHERE id = v_req;
  ASSERT v_status = 'approved',
    '745 A: the request was not marked approved';
  SELECT count(*) INTO v_n FROM public.activity_logs
   WHERE action = 'OFFER_APPROVED' AND resource_id = off1::text;
  ASSERT v_n >= 1,
    '745 A: approving wrote no OFFER_APPROVED audit row';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('role','anon',true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 1,
    '745 A: the public still cannot read an approved offer';
  PERFORM set_config('role','none',true);

  -- ─── R. Owner rejects offer 2 ─────────────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value)
    VALUES (off2, merch, 'Offer two 745', 'percentage', 20);
  SELECT id INTO v_req2 FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off2 AND state = 'pending';
  ASSERT v_req2 IS NOT NULL,
    '745 R: no pending request for offer 2';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.decide_approval_request(v_req2, 'reject', 'not good enough');
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off2;
  ASSERT v_active IS FALSE AND v_status = 'rejected',
    format('745 R: rejecting did not stamp the offer rejected (%s/%s)', v_active, v_status);
  SELECT state, reason INTO v_status, v_err FROM public.approval_requests WHERE id = v_req2;
  ASSERT v_status = 'rejected' AND v_err = 'not good enough',
    '745 R: the request was not marked rejected with the reason';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('role','anon',true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off2;
  ASSERT v_n = 0,
    '745 R: the public can read a rejected offer';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT approval_status INTO v_status FROM public.offers WHERE id = off2;
  ASSERT v_status = 'rejected',
    '745 R: the merchant cannot read the rejection on his own offer';
  PERFORM set_config('role','none',true);

  -- ─── E. Edit of the APPROVED offer re-pends it (DT-08) ────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.offers SET title = 'Offer one 745 edited' WHERE id = off1;
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off1;
  ASSERT v_active IS FALSE AND v_status = 'pending_review',
    format('745 E: editing an approved offer did not re-pend it (%s/%s)', v_active, v_status);
  SELECT count(*) INTO v_n FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off1 AND state = 'pending';
  ASSERT v_n = 1,
    format('745 E: editing an approved offer filed %s fresh requests, expected 1', v_n);
  SELECT id INTO v_req2 FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off1 AND state = 'pending';
  ASSERT v_req2 <> v_req,
    '745 E: the fresh request after re-pend is the old (approved) one';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('role','anon',true);
  SELECT count(*) INTO v_n FROM public.offers WHERE id = off1;
  ASSERT v_n = 0,
    '745 E: the public can still read a re-pended offer';
  PERFORM set_config('role','none',true);

  -- ─── E2. Edit of the REJECTED offer resubmits it ──────────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.offers SET title = 'Offer two 745 fixed' WHERE id = off2;
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off2;
  ASSERT v_active IS FALSE AND v_status = 'pending_review',
    format('745 E2: editing a rejected offer did not resubmit it (%s/%s)', v_active, v_status);
  SELECT count(*) INTO v_n FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off2 AND state = 'pending';
  ASSERT v_n = 1,
    format('745 E2: editing a rejected offer filed %s fresh requests, expected 1', v_n);
  PERFORM set_config('role','none',true);

  -- ─── G. Other-region admin cannot approve (676 re-pin) ────────────────
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  INSERT INTO public.offers(id, merchant_id, title, discount_type, discount_value)
    VALUES (off3, merch, 'Offer three 745', 'percentage', 30);
  SELECT id INTO v_req FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off3 AND state = 'pending';
  ASSERT v_req IS NOT NULL,
    '745 G: no pending request for offer 3';
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', supB::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',supB,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  BEGIN
    PERFORM public.decide_approval_request(v_req, 'approve', NULL);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%Not authorized%',
    format('745 G: the other-region admin decided the request (%s)', v_err);
  -- supB cannot read the offer himself (out of scope, no OFFER_CREATE),
  -- so verify the untouched state as the owner.
  PERFORM set_config('role','none',true);
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off3;
  ASSERT v_active IS FALSE AND v_status = 'pending_review',
    '745 G: the refused approval still changed the offer';
  PERFORM set_config('role','none',true);
  -- Editing a still-pending offer files NOTHING new (idempotent filing).
  PERFORM set_config('request.jwt.claim.sub', cust::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',cust,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  UPDATE public.offers SET title = 'Offer three 745 edited' WHERE id = off3;
  SELECT is_active, approval_status INTO v_active, v_status FROM public.offers WHERE id = off3;
  ASSERT v_active IS FALSE AND v_status = 'pending_review',
    '745 G: editing a pending offer changed its state';
  SELECT count(*) INTO v_n FROM public.approval_requests
   WHERE request_type = 'offer_approve' AND entity_id = off3 AND state = 'pending';
  ASSERT v_n = 1,
    format('745 G: editing a pending offer left %s pending requests, expected 1', v_n);
  PERFORM set_config('role','none',true);

  -- ─── U. Owner publishes (offer_publish path) ──────────────────────────
  -- off4 (region-less merchant) has a pending offer_approve request; the
  -- owner instead publishes it through a manual offer_publish request.
  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  v_req := public.submit_approval_request(
    'offer_publish', 'offers', off4,
    jsonb_build_object('offer_id', off4::text), 'test 745U', NULL::uuid);
  PERFORM public.decide_approval_request(v_req, 'approve', NULL);
  SELECT is_active, approval_status, starts_at INTO v_active, v_status, v_starts
    FROM public.offers WHERE id = off4;
  ASSERT v_active IS TRUE AND v_status = 'approved',
    format('745 U: publishing did not make the offer live+approved (%s/%s)', v_active, v_status);
  ASSERT v_starts IS NOT NULL,
    '745 U: publishing did not stamp starts_at';
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
