-- 971: the region that decides authority over money cannot be written by the
-- member it decides about, and the money exits read the authority helper.
--
-- Six things are proved here, in this order:
--   1. authenticated holds no direct write on user_region_preferences;
--   2. set_my_region refuses 'verified' and refuses an inactive region, and is
--      the only member-facing write;
--   3. the money exits read authority, not discovery: review resolves the
--      authority helper at approval, mark-paid and reversal read what review
--      recorded, and none of the six reads the discovery helper;
--   4. the set of functions that read the discovery helper is PINNED. A new
--      function that starts reading it fails this test, which forces the
--      question "is this a money decision?" at the moment the function is
--      added rather than the first time it is abused. A grep would pass for a
--      function that does not exist yet; a pin does not.
--   5. two writers, one member: an admin's verification of A and the member's
--      own write for B end with authority A and discovery B, and the member's
--      write cannot move the authority columns or claim source = 'verified'.
--   6. a payout carries the region that decided it, an approval with no
--      authority is refused rather than recorded as an approved row nobody can
--      pay, and a paid payout whose debit is not there cannot be reversed.

DO $t$
DECLARE
  v_targets regprocedure[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)'::regprocedure,
    'public.admin_mark_payout_paid(uuid,text,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure,
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ];
  -- The set this test pins is the set in the database CI builds from this tree,
  -- not the set in production. They differ, and the difference is why this list
  -- is shorter: production still runs pre-803 bodies for ten of these functions,
  -- and the tree's latest definitions of them (803, 791) do not read the
  -- discovery helper at all. Pinning production's set made this test fail on a
  -- tree where the ten do not read it; the honest list is the tree's.
  --
  -- That drift is a finding in its own right rather than something this test
  -- should absorb silently: for those ten functions what production executes is
  -- not what the tree says it executes. None of the ten decides money, so
  -- nothing is exposed by it - but it is the same class as "merged is not
  -- applied". Order does not matter.
  v_pinned text[] := ARRAY[
    '_admin_member_scope','_storage_doc_admin_scope','admin_delete_service_review',
    'admin_list_payout_requests','admin_lookup_wallet_holder','assign_complaint',
    'delete_member_account','escalate_complaint','get_active_campaigns',
    'get_driver_documents','get_escalation_events','get_live_share_session',
    'get_member_profile','get_member_status','get_member_timeline',
    'get_unread_notification_count','issue_sanction','notify_campaign_events',
    'notify_complaint_notifications','request_member_deletion','revoke_sanction',
    'run_member_engines','set_commission_rate','submit_appeal','wallet_adjust'
  ];
  v_actual text[];
  v_added text[];
  v_removed text[];
  v_fn regprocedure;
  v_def text;
  v_res jsonb;
BEGIN
  -- 1. The write path.
  IF has_table_privilege('authenticated','public.user_region_preferences','INSERT')
     OR has_table_privilege('authenticated','public.user_region_preferences','UPDATE')
     OR has_table_privilege('authenticated','public.user_region_preferences','DELETE') THEN
    RAISE EXCEPTION '971: authenticated still holds a direct write on user_region_preferences';
  END IF;
  IF NOT has_table_privilege('authenticated','public.user_region_preferences','SELECT') THEN
    RAISE EXCEPTION '971: authenticated lost SELECT on user_region_preferences';
  END IF;
  IF has_function_privilege('anon','public.set_my_region(uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION '971: anon can execute set_my_region';
  END IF;

  -- 2. The RPC refuses the source that carries authority.
  PERFORM set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.set_my_region(gen_random_uuid(), 'verified');
  IF v_res->>'code' IS DISTINCT FROM 'SOURCE_NOT_ALLOWED' THEN
    RAISE EXCEPTION '971: set_my_region accepted source=verified: %', v_res;
  END IF;
  v_res := public.set_my_region(gen_random_uuid(), 'manual');
  IF v_res->>'code' IS DISTINCT FROM 'REGION_INVALID' THEN
    RAISE EXCEPTION '971: set_my_region accepted a region that does not exist: %', v_res;
  END IF;
  PERFORM set_config('role','none',true);

  -- 3. Authority, not discovery. Review resolves the authority helper at
  -- approval; mark-paid and reversal read the region review recorded, so a
  -- write between approval and payment cannot move who may finish the payment.
  FOREACH v_fn IN ARRAY v_targets LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('_member_region_id(' in v_def) > 0 THEN
      RAISE EXCEPTION '971: % still calls the discovery helper', v_fn;
    END IF;
  END LOOP;
  IF position('_member_verified_region_id(' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '971: admin_review_payout does not resolve the authority helper at approval';
  END IF;
  IF position('region_authority_id' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '971: admin_review_payout does not record the approval region';
  END IF;
  FOREACH v_fn IN ARRAY ARRAY[
    'public.admin_mark_payout_paid(uuid,text,text)'::regprocedure,
    'public.admin_reverse_payout(uuid,text)'::regprocedure
  ] LOOP
    v_def := pg_get_functiondef(v_fn);
    IF position('v_region := v_req.region_authority_id;' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not read the recorded approval region', v_fn;
    END IF;
    -- NNNN: the reconciliation moved with the debit. Mark-paid writes the debit and
    -- names the request on it; the reversal finds it by that column before it credits
    -- anything. The assertion is the same question 971 asked (is the debit tied to
    -- this request, or is this door guessing) against the mechanism that answers it
    -- now, rather than against a code string that no longer exists.
    IF position('payout_request_id' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not tie the ledger row to the payout request', v_fn;
    END IF;
  END LOOP;
  FOREACH v_fn IN ARRAY ARRAY[
    'public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure,
    'public.admin_create_settlement_code(uuid)'::regprocedure,
    'public.admin_set_grace(uuid,integer,text)'::regprocedure
  ] LOOP
    IF position('_member_verified_region_id(' in pg_get_functiondef(v_fn)) = 0 THEN
      RAISE EXCEPTION '971: % does not call the authority helper', v_fn;
    END IF;
  END LOOP;

  -- 4. The discovery-helper consumer set is pinned.
  SELECT array_agg(p.proname ORDER BY p.proname) INTO v_actual
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname <> '_member_region_id'
     AND p.prosrc LIKE '%_member_region_id(%';

  SELECT array_agg(x ORDER BY x) INTO v_added
    FROM unnest(COALESCE(v_actual,'{}')) x WHERE x <> ALL (v_pinned);
  SELECT array_agg(x ORDER BY x) INTO v_removed
    FROM unnest(v_pinned) x WHERE x <> ALL (COALESCE(v_actual,'{}'));

  IF v_added IS NOT NULL THEN
    RAISE EXCEPTION '971: new consumer(s) of the DISCOVERY helper: %. Ask whether it is a money decision; if it is not, add it to the pinned list in this test, if it is, use _member_verified_region_id.', v_added;
  END IF;
  IF v_removed IS NOT NULL THEN
    RAISE EXCEPTION '971: consumer(s) no longer read the discovery helper: %. Remove them from the pinned list in this test.', v_removed;
  END IF;
END
$t$;

-- The authority helper must answer from verified rows only. Asserted on the
-- body because the fixture cannot create members here; the behavioural proof
-- is in the integration path, the definition is pinned so a later edit that
-- drops the filter fails here.
DO $t2$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._member_verified_region_id(uuid)'::regprocedure);
  IF position('source = ''verified''' in v_def) = 0 THEN
    RAISE EXCEPTION '971: the authority helper no longer filters on source = verified';
  END IF;
  -- The body text, not pg_get_functiondef: the definition carries the CREATE
  -- header and every comment, and the discovery body names the authority
  -- helper in a comment on purpose. A call is the name followed by "(".
  SELECT prosrc INTO v_def FROM pg_proc
   WHERE oid = 'public._member_region_id(uuid)'::regprocedure;
  IF position('_member_verified_region_id(' in v_def) > 0 THEN
    RAISE EXCEPTION '971: the discovery helper now calls the authority helper; the two questions must stay separate';
  END IF;
  IF position('member_choice_region_id' in v_def) = 0 THEN
    RAISE EXCEPTION '971: the discovery helper does not read the member choice column';
  END IF;
END
$t2$;

-- 5. Two writers, one member. The admin verifies A; the member writes B. This
-- is the case the review asked for: the write that lands while the other is in
-- flight must not become the authority. The interleaving is deterministic here
-- (the verified row exists, then the member writes) because the property under
-- test is not the order of the writes - it is that neither write can reach the
-- other's column. A true race needs two sessions; what makes the race harmless
-- is that the two writes touch different columns, which is what this asserts.
DO $t5$
DECLARE
  v_member uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_auth uuid;
  v_disc uuid;
  v_res jsonb;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (v_a, v_a::text, 'area', '971 A', '971 A'),
         (v_b, v_b::text, 'area', '971 B', '971 B');
  INSERT INTO auth.users(id, email) VALUES (v_member, v_member::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email) VALUES (v_member, v_member::text || '@971.invalid') ON CONFLICT DO NOTHING;

  -- The admin's verification of A. The product path that writes it is
  -- admin_assign_region_by_id (baseline:3837), which needs an owner session this
  -- test does not have, so the row is written directly here.
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
  VALUES (v_member, v_a, 'verified');

  -- The member's own write for B, with that authority already in place.
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.set_my_region(v_b, 'manual');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the member write for B was refused: %', v_res;
  END IF;

  v_auth := public._member_verified_region_id(v_member);
  v_disc := public._member_region_id(v_member);
  IF v_auth IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION '971: authority is % and must stay the admin-verified A (%)', v_auth, v_a;
  END IF;
  IF v_disc IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION '971: discovery is % and must be the member choice B (%)', v_disc, v_b;
  END IF;
  IF (SELECT region_id FROM public.user_region_preferences WHERE user_id = v_member) IS DISTINCT FROM v_a
     OR (SELECT source FROM public.user_region_preferences WHERE user_id = v_member) IS DISTINCT FROM 'verified'
     OR (SELECT member_choice_region_id FROM public.user_region_preferences WHERE user_id = v_member) IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION '971: the member write moved the authority columns or did not land in the choice column';
  END IF;

  -- The negative: a member write that claims authority is still refused.
  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.set_my_region(v_b, 'verified');
  PERFORM set_config('role','none',true);
  IF v_res->>'code' IS DISTINCT FROM 'SOURCE_NOT_ALLOWED' THEN
    RAISE EXCEPTION '971: a member write with source=verified was not refused: %', v_res;
  END IF;
  IF (SELECT source FROM public.user_region_preferences WHERE user_id = v_member) IS DISTINCT FROM 'verified'
     OR (SELECT region_id FROM public.user_region_preferences WHERE user_id = v_member) IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION '971: the refused write still changed the row';
  END IF;

  DELETE FROM public.user_region_preferences WHERE user_id = v_member;
  DELETE FROM public.regions WHERE id IN (v_a, v_b);
END
$t5$;

-- 6. The payout carries the region that decided it.
--    (a) approval records the authority region and the row satisfies the
--        approved-region invariant;
--    (b) a member write after approval does not move who may pay it;
--    (c) a delegated country admin cannot approve at all (1022), and a refusal
--        leaves the row pending with no debit behind it;
--    (c2) the platform owner's approval of a merchant with no verified region
--        records platform authority rather than a region that would say
--        something false about who decided, and a regional admin still cannot
--        finish that row;
--    (d) a paid payout whose debit is missing cannot be reversed.
DO $t6$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_sup uuid := gen_random_uuid();
  v_m uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_m3 uuid := gen_random_uuid();
  v_m4 uuid := gen_random_uuid();
  v_noregion uuid := gen_random_uuid();
  v_noregion2 uuid := gen_random_uuid();
  v_req4 uuid;
  v_req5 uuid;
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
  v_req uuid;
  v_req2 uuid;
  v_res jsonb;
  v_caught text;
  -- _is_country_admin_uid needs an assignment with scope 'descendants' on a
  -- region with no parent, so the admin in this block holds the country root.
  v_country constant uuid := '00000000-0000-0000-0000-000000000001';
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (v_a, v_a::text, 'area', '971 A', '971 A'),
         (v_b, v_b::text, 'area', '971 B', '971 B');
  INSERT INTO auth.users(id, email)
  VALUES (v_owner, v_owner::text || '@971.invalid'),
         (v_admin, v_admin::text || '@971.invalid'),
         (v_sup,   v_sup::text   || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
  VALUES (v_owner, v_owner::text || '@971.invalid', 'merchant'),
         (v_admin, v_admin::text || '@971.invalid', 'admin'),
         (v_sup,   v_sup::text   || '@971.invalid', 'owner') ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (v_admin, v_sup, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (v_admin, v_country, 'descendants');
  INSERT INTO public.admin_permission_grants(admin_id, permission) VALUES (v_admin, 'FINANCIAL_SETTLEMENT_APPROVE');
  -- The merchant owner's authority region, written directly for the same
  -- reason as above: no owner session to call admin_assign_region_by_id with.
  INSERT INTO public.user_region_preferences(user_id, region_id, source) VALUES (v_owner, v_country, 'verified');
  INSERT INTO public.merchants(id, owner_user_id, name, type) VALUES (v_m, v_owner, '971-a', 'grocery');
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, description) VALUES (v_m, 'credit', 500, '971 fixture');

  -- (a) approve: the recorded authority is A.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(100, v_m);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the payout request failed: %', v_res;
  END IF;
  v_req := (v_res->>'id')::uuid;

  -- 1022: payouts are the owner's alone, so the approver here is v_sup, the
  -- platform owner. The assertions below still bite: v_sup holds no region, so
  -- the authority recorded at approval is the merchant's verified region, which
  -- is exactly what the region_authority_id assertion then reads.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_review_payout(v_req, true);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the approval failed: %', v_res;
  END IF;
  IF (SELECT region_authority_id FROM public.merchant_payout_requests WHERE id = v_req) IS DISTINCT FROM v_country THEN
    RAISE EXCEPTION '971: the approved payout did not record the authority region';
  END IF;

  -- (b) the member moves their choice to B after approval. The recorded
  -- authority does not move, and the admin can still pay the row.
  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.set_my_region(v_b, 'manual');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the member write after approval was refused: %', v_res;
  END IF;
  IF (SELECT region_authority_id FROM public.merchant_payout_requests WHERE id = v_req) IS DISTINCT FROM v_country THEN
    RAISE EXCEPTION '971: the member write moved the recorded approval region';
  END IF;
  IF public._member_region_id(v_owner) IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION '971: discovery did not follow the member choice to B';
  END IF;

  -- 1022: the platform owner marks it paid. Mark-paid still has to find the
  -- approve-time debit to pass 971's reconciliation check, so that assertion
  -- keeps its teeth under the owner.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req, '971 paid', '971-TRF-A');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: mark-paid failed after the member moved their choice: %', v_res;
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req) IS DISTINCT FROM 'paid' THEN
    RAISE EXCEPTION '971: the row is not paid';
  END IF;

  -- (c) a merchant owner with no verified region: the approval is refused for
  -- the country admin and the row stays pending. The platform owner is a
  -- different case - see (c2) - because they have no region to be inside.
  INSERT INTO public.merchants(id, owner_user_id, name, type) VALUES (v_m2, v_sup, '971-b', 'grocery');
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, description) VALUES (v_m2, 'credit', 500, '971 fixture');
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(100, v_m2);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the second payout request failed: %', v_res;
  END IF;
  v_req2 := (v_res->>'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_review_payout(v_req2, true);
  PERFORM set_config('role','none',true);
  -- 1022 moved this rule a layer earlier: a country admin is refused before
  -- the authority region is ever resolved, so the code is FORBIDDEN rather
  -- than REGION_UNKNOWN. The REGION_UNKNOWN path itself is still asserted in
  -- (c2) below, which acts as the platform owner. What this case protects is
  -- that a delegated admin cannot approve and that nothing was written, so it
  -- asserts both - a refusal that still left a debit behind would pass a
  -- code-only test.
  IF v_res->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '971: a country admin approval was not refused: %', v_res;
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req2) IS DISTINCT FROM 'pending' THEN
    RAISE EXCEPTION '971: the refused approval changed the row';
  END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_ledger l
              WHERE l.merchant_id = v_m2 AND l.entry_type = 'debit'
                AND l.description = 'Payout request ' || v_req2::text) THEN
    RAISE EXCEPTION '971: the refused approval posted a debit';
  END IF;

  -- (c2) A merchant whose owner holds no region, approved by the platform
  -- owner. Their authority is not geographic: they hold no region and never
  -- did, so the row records platform authority rather than a region that would
  -- say something false about who decided. This is the case that would
  -- otherwise stop every merchant payout on a platform whose merchants mostly
  -- have no region row. The approver must not be the requester - a merchant
  -- cannot approve its own payout - so this merchant has its own owner.
  INSERT INTO auth.users(id, email)
  VALUES (v_noregion, v_noregion::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
  VALUES (v_noregion, v_noregion::text || '@971.invalid', 'merchant') ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, type) VALUES (v_m3, v_noregion, '971-c', 'grocery');
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, description) VALUES (v_m3, 'credit', 500, '971 fixture');
  PERFORM set_config('request.jwt.claim.sub', v_noregion::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(100, v_m3);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the region-less merchant could not request a payout: %', v_res;
  END IF;
  v_req4 := (v_res->>'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_review_payout(v_req4, true);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the platform owner could not approve a payout with no region: %', v_res;
  END IF;
  IF (SELECT authority_level FROM public.merchant_payout_requests WHERE id = v_req4) IS DISTINCT FROM 'platform' THEN
    RAISE EXCEPTION '971: the platform approval did not record platform authority';
  END IF;
  IF (SELECT region_authority_id FROM public.merchant_payout_requests WHERE id = v_req4) IS NOT NULL THEN
    RAISE EXCEPTION '971: the platform approval recorded a region';
  END IF;
  -- A regional admin still cannot finish it: there is no region to be inside.
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req4, '971 platform', '971-TRF-B');
  PERFORM set_config('role','none',true);
  -- 1022: refused at the gate now, so the code is FORBIDDEN rather than
  -- REGION_UNKNOWN. The protection this case exists for - a delegated admin
  -- cannot finish a platform-authority payout - is asserted as the refusal plus
  -- the untouched row.
  IF v_res->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '971: a regional admin paid a platform-authority row: %', v_res;
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req4) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION '971: the refused mark-paid changed the platform-authority row';
  END IF;
  -- The platform owner can.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req4, '971 platform', '971-TRF-C');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the platform owner could not pay a platform-authority row: %', v_res;
  END IF;

  -- (d) mark-paid refuses when the approve-time debit is not there. This needs
  -- its own merchant: one merchant may hold only one pending payout at a time,
  -- and the request in (c) is still pending because its approval was refused.
  INSERT INTO auth.users(id, email)
  VALUES (v_noregion2, v_noregion2::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
  VALUES (v_noregion2, v_noregion2::text || '@971.invalid', 'merchant') ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.merchants(id, owner_user_id, name, type) VALUES (v_m4, v_noregion2, '971-d', 'grocery');
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, description) VALUES (v_m4, 'credit', 500, '971 fixture');
  PERFORM set_config('request.jwt.claim.sub', v_noregion2::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(50, v_m4);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the third payout request failed: %', v_res;
  END IF;
  v_req5 := (v_res->>'id')::uuid;
  -- Its owner has no authority region either, so give them one directly: this
  -- block is about the ledger guard, not about where authority comes from.
  INSERT INTO public.user_region_preferences(user_id, region_id, source) VALUES (v_noregion2, v_country, 'verified');
  -- 1022: the owner approves and marks paid here too; the case is about the
  -- ledger guard, which fires for every caller.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_review_payout(v_req5, true);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the third approval failed: %', v_res;
  END IF;
  -- NNNN: the approval writes no ledger row any more, so the state this case is about
  -- (a paid payout with nothing debited behind it) is only reachable after the paid
  -- step. The guard moved with the debit: the reversal refuses to credit against a
  -- debit that is not there, instead of minting money.
  IF EXISTS (SELECT 1 FROM public.merchant_ledger
              WHERE merchant_id = v_m4 AND entry_type = 'debit') THEN
    RAISE EXCEPTION '971: the approval wrote a ledger debit - the debit belongs at mark-paid';
  END IF;
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req5, '971 paid', '971-TRF-D');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: the paid step failed: %', v_res;
  END IF;
  DELETE FROM public.merchant_ledger
   WHERE merchant_id = v_m4 AND entry_type = 'debit'
     AND payout_request_id = v_req5;
  v_caught := NULL;
  BEGIN
    PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
    PERFORM set_config('role','authenticated',true);
    v_res := public.admin_reverse_payout(v_req5, '971 no debit');
    PERFORM set_config('role','none',true);
  EXCEPTION WHEN OTHERS THEN
    v_caught := SQLERRM;
    PERFORM set_config('role','none',true);
  END;
  IF v_caught IS NULL THEN
    RAISE EXCEPTION '971: the reversal credited a paid payout whose debit is missing: %', v_res;
  END IF;
  IF position('is paid but no' in v_caught) = 0 THEN
    RAISE EXCEPTION '971: the refusal was not the ledger reconciliation: %', v_caught;
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req5) IS DISTINCT FROM 'paid' THEN
    RAISE EXCEPTION '971: the refused reversal changed the row';
  END IF;

  -- fixtures out
  DELETE FROM public.merchant_payout_requests WHERE merchant_id IN (v_m, v_m2);
  DELETE FROM public.merchant_ledger WHERE merchant_id IN (v_m, v_m2);
  DELETE FROM public.merchants WHERE id IN (v_m, v_m2);
  DELETE FROM public.user_region_preferences WHERE user_id IN (v_owner, v_sup);
  -- The users stay. Every approval and removal above wrote an audit_log row
  -- naming them as the actor, and audit_log is deliberately not deletable, so
  -- removing the users would fail on audit_log_actor_fkey. These fixtures are
  -- uuid-keyed and nothing later reads them, so leaving them costs nothing.
  DELETE FROM public.admin_permission_grants WHERE admin_id = v_admin;
  DELETE FROM public.admin_region_assignments WHERE admin_id = v_admin;
  DELETE FROM public.admin_management WHERE admin_id = v_admin;
  DELETE FROM public.regions WHERE id IN (v_a, v_b);
END
$t6$;


-- 7. The authority helper answers only the member, an active admin, or a
-- backend. The case that matters is the middle one: a member asking about
-- another member who DOES have a verified region. If that returns a value the
-- function is an oracle about other people, so the assertion is made against a
-- member with a row, not against one without.
DO $t7$
DECLARE
  v_m1 uuid := gen_random_uuid();
  v_m2 uuid := gen_random_uuid();
  v_admin uuid := gen_random_uuid();
  v_owner uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
  v_b uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (v_a, v_a::text, 'area', '971 A', '971 A'),
         (v_b, v_b::text, 'area', '971 B', '971 B');
  INSERT INTO auth.users(id, email)
  VALUES (v_m1, v_m1::text || '@971.invalid'), (v_m2, v_m2::text || '@971.invalid'),
         (v_admin, v_admin::text || '@971.invalid'), (v_owner, v_owner::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
  VALUES (v_m1, v_m1::text || '@971.invalid', 'customer'),
         (v_m2, v_m2::text || '@971.invalid', 'customer'),
         (v_admin, v_admin::text || '@971.invalid', 'admin'),
         (v_owner, v_owner::text || '@971.invalid', 'owner') ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (v_admin, v_owner, true);
  -- Both members carry a verified row, so a NULL answer for the other member
  -- cannot be explained by the row being absent.
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
  VALUES (v_m1, v_a, 'verified'), (v_m2, v_b, 'verified');

  PERFORM set_config('request.jwt.claim.sub', v_m1::text, true);
  PERFORM set_config('role','authenticated',true);
  IF public._member_verified_region_id(v_m1) IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION '971: a member cannot read their own verified region';
  END IF;
  IF public._member_verified_region_id(v_m2) IS NOT NULL THEN
    RAISE EXCEPTION '971: a member can read another member''s verified region - the helper is an oracle';
  END IF;
  PERFORM set_config('role','none',true);

  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  PERFORM set_config('role','authenticated',true);
  IF public._member_verified_region_id(v_m2) IS DISTINCT FROM v_b THEN
    RAISE EXCEPTION '971: an active admin cannot read a member''s verified region';
  END IF;
  PERFORM set_config('role','none',true);

  DELETE FROM public.user_region_preferences WHERE user_id IN (v_m1, v_m2);
  DELETE FROM public.admin_management WHERE admin_id = v_admin;
  DELETE FROM public.regions WHERE id IN (v_a, v_b);
END
$t7$;

-- 8. The removal path takes the authority it wrote away with it. This is the
-- defect that produced the stale production row: the assignment wrote
-- source='verified' and removing the assignment left it behind, for good.
-- Both directions are asserted, because a downgrade that fires when it should
-- not is the same class of bug wearing the other coat.
DO $t8$
DECLARE
  v_owner uuid := gen_random_uuid();
  v_a1 uuid := gen_random_uuid();
  v_a2 uuid := gen_random_uuid();
  v_g1 uuid := gen_random_uuid();
  v_g2 uuid := gen_random_uuid();
  v_country constant uuid := '00000000-0000-0000-0000-000000000001';
  v_src text;
  v_n int;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
  VALUES (v_g1, v_g1::text, 'governorate', '971 G1', '971 G1', v_country),
         (v_g2, v_g2::text, 'governorate', '971 G2', '971 G2', v_country);
  INSERT INTO auth.users(id, email)
  VALUES (v_owner, v_owner::text || '@971.invalid'),
         (v_a1, v_a1::text || '@971.invalid'), (v_a2, v_a2::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role)
  VALUES (v_owner, v_owner::text || '@971.invalid', 'owner'),
         (v_a1, v_a1::text || '@971.invalid', 'admin'),
         (v_a2, v_a2::text || '@971.invalid', 'admin') ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active)
  VALUES (v_a1, v_owner, true), (v_a2, v_owner, true);

  -- admin 1 holds only the governorate, and the assignment wrote a verified row.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope) VALUES (v_a1, v_g1, 'self');
  INSERT INTO public.user_region_preferences(user_id, region_id, source) VALUES (v_a1, v_g1, 'verified');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.admin_remove_region_assignment(v_a1, v_g1);
  PERFORM set_config('role','none',true);

  SELECT source INTO v_src FROM public.user_region_preferences WHERE user_id = v_a1;
  IF v_src IS DISTINCT FROM 'detected' THEN
    RAISE EXCEPTION '971: removing the assignment left source = %, not detected', v_src;
  END IF;
  IF public._member_verified_region_id(v_a1) IS NOT NULL THEN
    RAISE EXCEPTION '971: the revoked admin still has an authority region';
  END IF;
  IF public._member_region_id(v_a1) IS DISTINCT FROM v_g1 THEN
    RAISE EXCEPTION '971: the downgrade lost the area for discovery';
  END IF;
  SELECT count(*) INTO v_n FROM public.audit_log
   WHERE action = 'ADMIN_REGION_REMOVED' AND resource_id = v_a1::text
     AND "after"->>'preference_downgraded' = '1';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '971: the audit row does not record the downgrade (% rows)', v_n;
  END IF;

  -- admin 2 holds the country with descendants and a governorate of its own.
  -- Removing the governorate leaves the region covered, so the verified row
  -- must survive: the downgrade is not a blanket.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  VALUES (v_a2, v_country, 'descendants'), (v_a2, v_g2, 'self');
  INSERT INTO public.user_region_preferences(user_id, region_id, source) VALUES (v_a2, v_g2, 'verified');

  PERFORM set_config('request.jwt.claim.sub', v_owner::text, true);
  PERFORM set_config('role','authenticated',true);
  PERFORM public.admin_remove_region_assignment(v_a2, v_g2);
  PERFORM set_config('role','none',true);

  SELECT source INTO v_src FROM public.user_region_preferences WHERE user_id = v_a2;
  IF v_src IS DISTINCT FROM 'verified' THEN
    RAISE EXCEPTION '971: a still-covered region was downgraded to %', v_src;
  END IF;

  DELETE FROM public.user_region_preferences WHERE user_id IN (v_a1, v_a2);
  DELETE FROM public.admin_region_assignments WHERE admin_id IN (v_a1, v_a2);
  DELETE FROM public.admin_management WHERE admin_id IN (v_a1, v_a2);
  DELETE FROM public.regions WHERE id IN (v_g1, v_g2);
END
$t8$;

-- 9. The attack itself, not a proxy for it: a member writing their own row and
--    labelling it verified. Revoking the grants is what closes the door; this
--    re-enacts the attempt and shows it refused, and then shows the row
--    unchanged. A permission assertion alone would pass even if the table had
--    become writable by another route.
DO $t9$
DECLARE
  v_member uuid := gen_random_uuid();
  v_a uuid := gen_random_uuid();
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (v_a, v_a::text, 'area', '971 W', '971 W');
  INSERT INTO auth.users(id, email)
  VALUES (v_member, v_member::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email)
  VALUES (v_member, v_member::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.user_region_preferences(user_id, region_id, source)
  VALUES (v_member, v_a, 'detected');

  PERFORM set_config('request.jwt.claim.sub', v_member::text, true);
  PERFORM set_config('role','authenticated',true);
  -- (a) relabel the existing row verified.
  BEGIN
    UPDATE public.user_region_preferences SET source = 'verified' WHERE user_id = v_member;
    RAISE EXCEPTION '971: a member relabelled their own row verified directly on the table';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- (b) insert a verified row outright.
  BEGIN
    INSERT INTO public.user_region_preferences(user_id, region_id, source)
    VALUES (v_member, v_a, 'verified');
    RAISE EXCEPTION '971: a member inserted a verified row directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  -- (c) delete the row so the next read finds nothing to argue about.
  BEGIN
    DELETE FROM public.user_region_preferences WHERE user_id = v_member;
    RAISE EXCEPTION '971: a member deleted their own row directly';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  PERFORM set_config('role','none',true);
  IF (SELECT source FROM public.user_region_preferences WHERE user_id = v_member) IS DISTINCT FROM 'detected' THEN
    RAISE EXCEPTION '971: a refused direct write still changed the row';
  END IF;
  DELETE FROM public.user_region_preferences WHERE user_id = v_member;
  DELETE FROM public.regions WHERE id = v_a;
END
$t9$;

select 'PASS 971: member write path closed, authority and discovery are separate columns, the authority helper answers only its owner, an admin or a backend, the removal path downgrades the authority it wrote, the payout records its approval region, and the discovery-helper consumer set is pinned' as result;
