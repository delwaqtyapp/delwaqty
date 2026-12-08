-- 417 actual-role staging run (transaction-wrapped, fixtures rolled back).
-- Serial functional matrix with real roles on live staging; the concurrency
-- race itself, the retarget/delete-under-lock hardening and the live
-- PostgREST one-arg POST were proven by the worker's local rig
-- (run_payout_tests.sh + evidence log, both reviewers GO). The one-arg
-- default resolution is covered here by a positional one-arg SQL call plus
-- the pg_proc catalog assertion.
BEGIN;
DO $$
DECLARE
  u1 uuid := gen_random_uuid(); u2 uuid := gen_random_uuid(); u3 uuid := gen_random_uuid();
  u4 uuid := gen_random_uuid(); adm uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid(); m2a uuid := gen_random_uuid(); m2b uuid := gen_random_uuid();
  m3 uuid := gen_random_uuid();
  v_root uuid := '00000000-0000-0000-0000-000000000001';
  v_r jsonb; v_id uuid; v_id2 uuid; v_n integer;
BEGIN
  -- fixtures
  INSERT INTO auth.users(id,email) SELECT g, g::text||'@x.i' FROM unnest(ARRAY[u1,u2,u3,u4,adm]) g;
  INSERT INTO public.users(id,email,role)
    -- 1022: the payout gate is the owner's, and this suite drives payout rows
    -- through approve/reject to set up the race cases, so the actor is the
    -- owner. Nothing here asserts a delegation refusal; the one FORBIDDEN case
    -- below is the unauthenticated caller.
    SELECT g, g::text||'@x.i', CASE WHEN g=adm THEN 'owner' ELSE 'merchant' END
    FROM unnest(ARRAY[u1,u2,u3,u4,adm]) g
    ON CONFLICT(id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active) VALUES (adm,u4,true);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope) VALUES (adm,v_root,'descendants');
  -- 1022: the actor is the owner now, so 610's region gate and 971's authority
  -- helper no longer decide these calls. The fixture below is kept because it
  -- documents what the money path requires of a delegated admin and because
  -- the region rows are still read when the owner's approval records authority.
  -- 610 M2: admin_review_payout resolves the merchant's region through
  -- _member_verified_region_id (971), which reads user_region_preferences and
  -- nothing else.
  -- With no row there for a merchant owner the approve path answers
  -- REGION_UNKNOWN (or REGION_FORBIDDEN) and never reaches the happy path this
  -- file exists to prove, so the fixture gives the three merchant owners a
  -- region inside the country admin's scope.
  -- 'verified' because user_region_preferences.source is CHECKed to
  -- detected/manual/verified (baseline:439) and 971 moved the money exits to the
  -- AUTHORITY helper, which counts only a verified row: a 'detected' or 'manual'
  -- row is the member's own choice. The product path that writes 'verified' is
  -- admin_assign_region_by_id (baseline:3837); this fixture writes the row
  -- directly because there is no admin session here to call it with. No
  -- merchant-side RPC was found that creates this row for a merchant owner, and
  -- that absence is still a money-list finding rather than something this
  -- fixture hides.
  INSERT INTO public.user_region_preferences(user_id,region_id,source)
    SELECT g, v_root, 'verified' FROM unnest(ARRAY[u1,u2,u3]) g;
  -- 557/651: approving a payout moves merchant money and needs an explicit
  -- grant; the default admin set deliberately excludes it (651:33-44).
  INSERT INTO public.admin_permission_grants(admin_id,permission) VALUES (adm,'FINANCIAL_SETTLEMENT_APPROVE');
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES
    (m1,u1,'417-a','grocery'),(m2a,u2,'417-b1','grocery'),(m2b,u2,'417-b2','grocery'),(m3,u3,'417-c','grocery');
  INSERT INTO public.merchant_ledger(merchant_id,entry_type,amount,description) VALUES
    (m1,'credit',500,'417 fixture'),(m2a,'credit',200,'417 fixture'),(m3,'credit',100,'417 fixture');

  -- unauthenticated
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub','',true);
  v_r := public.merchant_request_payout(100);
  ASSERT v_r->>'code' = 'UNAUTHENTICATED', '417: unauthenticated not refused';
  v_r := public.admin_review_payout(gen_random_uuid(), true);
  ASSERT v_r->>'code' = 'FORBIDDEN', '417: unauthenticated review not refused';

  -- U1: keyed request, duplicate retry, conflict, blank/oversize key,
  -- pending-exists, insufficient balance, invalid amount
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v_r := public.merchant_request_payout(100, NULL, '417-K1');
  ASSERT (v_r->>'ok')::boolean, '417: first request failed: ' || v_r::text;
  v_id := (v_r->>'id')::uuid;
  v_r := public.merchant_request_payout(100, NULL, '417-K1');
  ASSERT (v_r->>'ok')::boolean AND (v_r->>'duplicate')::boolean AND (v_r->>'id')::uuid = v_id,
    '417: idempotent retry not returned as duplicate';
  ASSERT (SELECT count(*) FROM public.merchant_payout_requests WHERE merchant_id=m1) = 1,
    '417: duplicate retry inserted a second row';
  v_r := public.merchant_request_payout(150, NULL, '417-K1');
  ASSERT v_r->>'code' = 'IDEMPOTENCY_CONFLICT', '417: key+amount conflict not detected';
  v_r := public.merchant_request_payout(100, NULL, '   ');
  ASSERT v_r->>'code' = 'INVALID_IDEMPOTENCY_KEY', '417: blank key accepted';
  v_r := public.merchant_request_payout(100, NULL, repeat('k',129));
  ASSERT v_r->>'code' = 'INVALID_IDEMPOTENCY_KEY', '417: oversize key accepted';
  v_r := public.merchant_request_payout(60);
  ASSERT v_r->>'code' = 'PENDING_EXISTS', '417: second pending allowed';
  v_r := public.merchant_request_payout(100000, m2a);
  ASSERT v_r->>'code' = 'FORBIDDEN', '417: foreign merchant not refused';
  -- 1023: the amount is over the balance (500) but inside both caps (5000 per
  -- request, 10000 per day), so this still tests the balance guard. At 100000
  -- the cap check answers first and the case would be asserting the wrong rule;
  -- 1023's own suite covers an amount that is over both.
  v_r := public.merchant_request_payout(600, m1);
  ASSERT v_r->>'code' = 'INSUFFICIENT_BALANCE', '417: over-balance request allowed';
  v_r := public.merchant_request_payout(0, m1);
  ASSERT v_r->>'code' = 'INVALID_AMOUNT', '417: zero amount accepted';

  -- U4: no merchant at all
  PERFORM set_config('request.jwt.claim.sub', u4::text, true);
  v_r := public.merchant_request_payout(10);
  ASSERT v_r->>'code' = 'NO_MERCHANT', '417: ownerless caller not refused';

  -- U2: ambiguous one-arg; explicit resolves
  PERFORM set_config('request.jwt.claim.sub', u2::text, true);
  v_r := public.merchant_request_payout(50);
  ASSERT v_r->>'code' = 'AMBIGUOUS_MERCHANT' AND (v_r->>'owned_merchants')::int = 2,
    '417: ambiguity not detected: ' || v_r::text;
  v_r := public.merchant_request_payout(50, m2a);
  ASSERT (v_r->>'ok')::boolean, '417: explicit merchant request failed: ' || v_r::text;

  -- merchant cannot review
  v_r := public.admin_review_payout(v_id, true);
  ASSERT v_r->>'code' = 'FORBIDDEN', '417: merchant could review payouts';

  -- admin: NULL decision, approve happy path.
  -- 1055 moved the debit off the approve and onto the mark-paid, because the debit
  -- belongs where the money moves. So the approve is asserted to post nothing and the
  -- one debit is asserted where it now lands, in that order: an approve that still
  -- debited and a mark-paid that did not would each pass a single-sided assertion.
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  v_r := public.admin_review_payout(v_id, NULL);
  ASSERT v_r->>'code' = 'INVALID_DECISION', '417: NULL decision acted on';
  ASSERT (SELECT status FROM public.merchant_payout_requests WHERE id=v_id) = 'pending',
    '417: NULL decision changed status';
  v_r := public.admin_review_payout(v_id, true);
  ASSERT (v_r->>'ok')::boolean, '417: approve failed: ' || v_r::text;
  ASSERT (SELECT status FROM public.merchant_payout_requests WHERE id=v_id) = 'approved', '417: not approved';
  ASSERT (SELECT count(*) FROM public.merchant_ledger WHERE merchant_id=m1 AND entry_type='debit') = 0,
    '417: the approve posted a debit - 1055 posts it at mark-paid';
  v_r := public.admin_review_payout(v_id, true);
  ASSERT v_r->>'code' = 'INVALID_STATE', '417: double review allowed';
  v_r := public.admin_mark_payout_paid(v_id, '417 transfer', '417-TRX-1');
  ASSERT (v_r->>'ok')::boolean, '417: mark-paid failed: ' || v_r::text;
  ASSERT (SELECT amount FROM public.merchant_ledger WHERE merchant_id=m1 AND entry_type='debit') = 100,
    '417: mark-paid posted no debit';

  -- U1 one-arg call now that nothing is pending (positional default
  -- resolution; PostgREST proven by worker rig + catalog assertion below)
  PERFORM set_config('request.jwt.claim.sub', u1::text, true);
  v_r := public.merchant_request_payout(50);
  ASSERT (v_r->>'ok')::boolean, '417: one-arg call failed: ' || v_r::text;
  v_id2 := (v_r->>'id')::uuid;

  -- U3: approve-time balance recheck (NO-GO #126 core)
  PERFORM set_config('request.jwt.claim.sub', u3::text, true);
  v_r := public.merchant_request_payout(80, m3);
  ASSERT (v_r->>'ok')::boolean, '417: u3 request failed';
  v_id2 := (v_r->>'id')::uuid;
  PERFORM set_config('role','none',true);
  INSERT INTO public.merchant_ledger(merchant_id,entry_type,amount,description) VALUES (m3,'debit',70,'417 race sim');
  PERFORM set_config('role','authenticated',true);
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  v_r := public.admin_review_payout(v_id2, true);
  ASSERT v_r->>'code' = 'INSUFFICIENT_BALANCE' AND (v_r->>'balance')::numeric = 30,
    '417: approve-time recheck missing: ' || v_r::text;
  ASSERT (SELECT status FROM public.merchant_payout_requests WHERE id=v_id2) = 'pending',
    '417: insufficient approve changed status';
  -- restore funds, approve succeeds; then reject path on a fresh request
  PERFORM set_config('role','none',true);
  DELETE FROM public.merchant_ledger WHERE merchant_id=m3 AND entry_type='debit' AND description='417 race sim';
  PERFORM set_config('role','authenticated',true);
  v_r := public.admin_review_payout(v_id2, true);
  ASSERT (v_r->>'ok')::boolean, '417: funded approve failed';
  -- 1055's index covers pending AND approved, so the rejected 10 below cannot be created
  -- at all while the 80 sits at approved - the request is refused PENDING_EXISTS before
  -- the reject path is reached. Paying the 80 is what frees the merchant's one live slot,
  -- and it is also the only thing that posts the 80's debit, which is why the count in
  -- the assertion further down is one rather than zero.
  v_r := public.admin_mark_payout_paid(v_id2, '417 transfer', '417-TRX-2');
  ASSERT (v_r->>'ok')::boolean, '417: mark-paid of the 80 failed: ' || v_r::text;
  PERFORM set_config('request.jwt.claim.sub', u3::text, true);
  v_r := public.merchant_request_payout(10, m3);
  -- Checked here rather than two assertions later. Without this, a request that is
  -- refused leaves v_id2 NULL, admin_review_payout(NULL, ...) returns ok=false, and the
  -- failure surfaces at the reject assertion below - which names the wrong step and
  -- discards the response that says why. The message carries v_r for that reason.
  ASSERT (v_r->>'ok')::boolean, '417: the reject fixture could not create its request: ' || v_r::text;
  v_id2 := (v_r->>'id')::uuid;
  PERFORM set_config('request.jwt.claim.sub', adm::text, true);
  v_r := public.admin_review_payout(v_id2, false, '417 reject test');
  ASSERT (v_r->>'ok')::boolean, '417: reject failed';
  ASSERT (SELECT status FROM public.merchant_payout_requests WHERE id=v_id2) = 'rejected'
     AND (SELECT rejection_reason FROM public.merchant_payout_requests WHERE id=v_id2) = '417 reject test',
    '417: rejection not recorded';
  -- m3's 80 was paid above, so exactly one debit exists for m3 and it is the 80's. The
  -- rejected 10 must add none: the count is the whole assertion, and it is stronger than
  -- the zero it replaces, because a rejected request that moved money now shows up as a
  -- second row rather than being indistinguishable from a merchant with no history.
  ASSERT (SELECT count(*) FROM public.merchant_ledger WHERE merchant_id=m3 AND entry_type='debit') = 1,
    '417: the rejected request posted a debit';
  ASSERT (SELECT amount FROM public.merchant_ledger WHERE merchant_id=m3 AND entry_type='debit') = 80,
    '417: the one debit on m3 is not the paid 80';
  PERFORM set_config('role','none',true);

  -- catalog: one overload, 3 args, 2 defaulted (old one-arg callers resolve)
  ASSERT (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public' AND p.proname='merchant_request_payout') = 1,
    '417: more than one merchant_request_payout overload';
  ASSERT (SELECT p.pronargs=3 AND p.pronargdefaults=2 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
           WHERE n.nspname='public' AND p.proname='merchant_request_payout'),
    '417: signature/default mismatch';
  ASSERT (SELECT count(*) FROM pg_indexes WHERE schemaname='public'
           AND tablename='merchant_payout_requests'
           AND indexname IN ('merchant_payout_requests_one_pending_per_merchant','merchant_payout_requests_idempotency_key_unique')) = 2,
    '417: guard indexes missing';
END $$;
SELECT '417 actual-role matrix passed' AS result;
ROLLBACK;
