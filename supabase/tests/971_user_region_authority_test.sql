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
--      pay, and 1013's ledger contract holds: mark-paid writes the debit once,
--      when the money moves, at the request's own amount and currency; a second
--      call writes nothing; a debit short of its request is refused by name; a
--      debit it cannot recognise as this payout's is refused rather than guessed
--      at; and the reversal returns exactly what was taken, netting the payout
--      to zero.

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
    'admin_lookup_wallet_holder','assign_complaint',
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
    -- The source check reads executable text only. 1013's bodies name the discovery
    -- helper in comments that explain why they do not call it, and position() over the
    -- raw definition cannot tell a comment from a call: it fires on the explanation.
    -- The behavioural cases below are the pin; this is the second signal beside them.
    v_def := regexp_replace(pg_get_functiondef(v_fn), '--[^\n]*', '', 'g');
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
    v_def := regexp_replace(pg_get_functiondef(v_fn), '--[^\n]*', '', 'g');
    IF position('v_region := v_req.region_authority_id;' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not read the recorded approval region', v_fn;
    END IF;
    -- 1013 moved the debit from approval to payment, so neither body returns
    -- LEDGER_NOT_RECONCILED any more; a check for that code would pin a string 1013
    -- is deleting. Name the statement instead: the money is written and returned by
    -- these two functions rather than assumed. The behavioural cases below are what
    -- makes that a claim about a run rather than about source.
    IF position('INSERT INTO public.merchant_ledger' in v_def) = 0 THEN
      RAISE EXCEPTION '971: % does not write the payout ledger row', v_fn;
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
--    (d) mark-paid refuses when the approve-time debit is missing.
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
  v_res := public.admin_mark_payout_paid(v_req, '971 paid', 'TRX-971-A');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971: mark-paid failed after the member moved their choice: %', v_res;
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req) IS DISTINCT FROM 'paid' THEN
    RAISE EXCEPTION '971: the row is not paid';
  END IF;

  -- (b1) 1013: the debit lands when the money moves, and it lands once, at the
  -- request's own amount and currency. The approval above wrote no debit, so this row
  -- arrived at mark-paid with nothing debited and left it with exactly one.
  IF (SELECT count(*) FROM public.merchant_ledger
       WHERE payout_request_id = v_req AND entry_type = 'debit') <> 1 THEN
    RAISE EXCEPTION '971: mark-paid left % debit row(s) for the payout, not exactly one',
      (SELECT count(*) FROM public.merchant_ledger WHERE payout_request_id = v_req AND entry_type = 'debit');
  END IF;
  IF (SELECT l.amount FROM public.merchant_ledger l
       WHERE l.payout_request_id = v_req AND l.entry_type = 'debit')
     IS DISTINCT FROM (SELECT r.amount FROM public.merchant_payout_requests r WHERE r.id = v_req) THEN
    RAISE EXCEPTION '971: the payout debit is % and the request is %, not the same money',
      (SELECT l.amount FROM public.merchant_ledger l WHERE l.payout_request_id = v_req AND l.entry_type = 'debit'),
      (SELECT r.amount FROM public.merchant_payout_requests r WHERE r.id = v_req);
  END IF;
  IF (SELECT l.currency FROM public.merchant_ledger l
       WHERE l.payout_request_id = v_req AND l.entry_type = 'debit')
     IS DISTINCT FROM (SELECT r.currency FROM public.merchant_payout_requests r WHERE r.id = v_req) THEN
    RAISE EXCEPTION '971: the payout debit is in a different currency from its request';
  END IF;

  -- (b2) a second mark-paid on the same payout writes no second row and leaves the
  -- state alone: one payout, one debit, at the moment the money moved.
  -- 1022: the caller is the platform owner. As a delegated admin this call would stop
  -- at FORBIDDEN and never reach the state this case is about, which is the second
  -- attempt on an already paid row.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req, '971 paid twice', 'TRX-971-A2');
  PERFORM set_config('role','none',true);
  IF v_res->>'code' IS DISTINCT FROM 'INVALID_STATE' THEN
    RAISE EXCEPTION '971: a second mark-paid on a paid payout was not refused: %', v_res;
  END IF;
  IF (SELECT count(*) FROM public.merchant_ledger
       WHERE payout_request_id = v_req AND entry_type = 'debit') <> 1 THEN
    RAISE EXCEPTION '971: the second mark-paid wrote another debit: % row(s) now',
      (SELECT count(*) FROM public.merchant_ledger WHERE payout_request_id = v_req AND entry_type = 'debit');
  END IF;
  IF (SELECT count(*) FROM public.merchant_payout_requests WHERE merchant_id = v_m) <> 1 THEN
    RAISE EXCEPTION '971: the payout is no longer one row for this merchant';
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req) IS DISTINCT FROM 'paid' THEN
    RAISE EXCEPTION '971: the refused second mark-paid changed the row';
  END IF;

  -- (b3) the reversal returns exactly what the debit took and the payout nets zero.
  -- One compensating row, not one per debit and not a fresh credit of the request.
  -- 1022: owner only, same reason as (b2). The delegated admin's refusal is asserted
  -- in (c) and (c2), where the gate is the subject rather than an obstacle.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_reverse_payout(v_req, '971 reversal');
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE OR v_res->>'status' IS DISTINCT FROM 'reversed' THEN
    RAISE EXCEPTION '971: the reversal of a paid payout failed: %', v_res;
  END IF;
  IF (SELECT count(*) FROM public.merchant_ledger
       WHERE payout_request_id = v_req AND entry_type = 'credit') <> 1 THEN
    RAISE EXCEPTION '971: the reversal wrote % compensating row(s) for the payout, not exactly one',
      (SELECT count(*) FROM public.merchant_ledger WHERE payout_request_id = v_req AND entry_type = 'credit');
  END IF;
  IF (SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
        FROM public.merchant_ledger WHERE payout_request_id = v_req) <> 0 THEN
    RAISE EXCEPTION '971: the payout nets % after its reversal, not zero',
      (SELECT COALESCE(sum(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
         FROM public.merchant_ledger WHERE payout_request_id = v_req);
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
  v_res := public.admin_mark_payout_paid(v_req4, '971 platform', 'TRX-971-B');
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
  v_res := public.admin_mark_payout_paid(v_req4, '971 platform', 'TRX-971-B');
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
  -- (d) a debit that does not cover its request. 1013 makes mark-paid write the debit,
  -- so "the debit is missing" is no longer a state this function can see; what it can
  -- see is the row a pre-1013 approval debited for less than the request. Filling the
  -- gap from compensations would spend a second ledger nobody decided to spend, so the
  -- refusal is by name, with both figures, and the row stays approved.
  --
  -- THIS IS THE ONE PLACE THE MERGE CHANGES WHAT A CASE ASSERTS, and the reason is not
  -- the merge. Master's version of this block deleted the debit and expected
  -- LEDGER_NOT_RECONCILED. 1013 removes that path: the code does not exist in
  -- 1055_payout_debit_on_paid.sql, and with no debit mark-paid takes its normal route -
  -- it works out the split, writes the debit and pays. That state is asserted positively
  -- in 1055_payout_debit_on_paid_test.sql, so the input is still covered; what is gone is
  -- the refusal master pinned, and 1013 removes it deliberately. Asserting
  -- LEDGER_NOT_RECONCILED here would be asserting an error no code can return.
  --
  -- The caller is master's, not this branch's: the platform owner. A delegate is refused
  -- one layer earlier with FORBIDDEN and would never reach the ledger guard, which is
  -- what this case is about.
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description)
  SELECT v_m4, 'debit', 20, r.currency, 'Payout request ' || v_req5::text
    FROM public.merchant_payout_requests r WHERE r.id = v_req5;

  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req5, '971 short debit', 'TRX-971-C');
  PERFORM set_config('role','none',true);
  IF v_res->>'code' IS DISTINCT FROM 'LEDGER_DEBIT_SHORT' THEN
    RAISE EXCEPTION '971: mark-paid did not refuse a debit short of its request: %', v_res;
  END IF;
  IF (v_res->>'debited')::numeric IS DISTINCT FROM 20 OR (v_res->>'amount')::numeric IS DISTINCT FROM 50 THEN
    RAISE EXCEPTION '971: the short-debit refusal does not carry both figures: %', v_res;
  END IF;
  IF (SELECT count(*) FROM public.merchant_ledger
       WHERE merchant_id = v_m4 AND entry_type = 'debit') <> 1 THEN
    RAISE EXCEPTION '971: the refused mark-paid wrote a debit row of its own: % row(s) now',
      (SELECT count(*) FROM public.merchant_ledger WHERE merchant_id = v_m4 AND entry_type = 'debit');
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req5) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION '971: the refused mark-paid changed the row';
  END IF;

  -- (e) the row a person can write by hand: a debit of this request's amount and
  -- currency, with no payout_request_id and prose mark-paid does not recognise. Both
  -- keys it finds a debit by miss that row, and guessing in either direction is the
  -- double debit 1013 exists to prevent, so it refuses by name and names the row it
  -- stopped on. This is reachable only from a psql prompt, which is why it is here and
  -- not anywhere else in the suite. The short debit above comes out first: it is this
  -- fixture's own row, staged to be found by prose, and it would answer for this one.
  DELETE FROM public.merchant_ledger
   WHERE merchant_id = v_m4 AND entry_type = 'debit' AND amount = 20
     AND description = 'Payout request ' || v_req5::text;
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, currency, description)
  SELECT v_m4, 'debit', r.amount, r.currency, 'hand written at a psql prompt'
    FROM public.merchant_payout_requests r WHERE r.id = v_req5;
  -- 1022: owner only. As a delegated admin this would answer FORBIDDEN and the
  -- ambiguous-debit branch would never be reached.
  PERFORM set_config('request.jwt.claim.sub', v_sup::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_mark_payout_paid(v_req5, '971 ambiguous debit', 'TRX-971-D');
  PERFORM set_config('role','none',true);
  IF v_res->>'code' IS DISTINCT FROM 'PAYOUT_DEBIT_AMBIGUOUS' THEN
    RAISE EXCEPTION '971: mark-paid did not refuse a debit it cannot recognise as this payout''s: %', v_res;
  END IF;
  IF v_res->>'debit_id' IS NULL OR v_res->>'description' IS DISTINCT FROM 'hand written at a psql prompt' THEN
    RAISE EXCEPTION '971: the ambiguous-debit refusal does not name the row it stopped on: %', v_res;
  END IF;
  IF (SELECT count(*) FROM public.merchant_ledger
       WHERE merchant_id = v_m4 AND entry_type = 'debit') <> 1 THEN
    RAISE EXCEPTION '971: the ambiguous-debit refusal wrote a debit row of its own: % row(s) now',
      (SELECT count(*) FROM public.merchant_ledger WHERE merchant_id = v_m4 AND entry_type = 'debit');
  END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = v_req5) IS DISTINCT FROM 'approved' THEN
    RAISE EXCEPTION '971: the ambiguous-debit refusal changed the row';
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


-- ── The payout list reads the AUTHORITY region, not the member's choice ──────
-- admin_list_payout_requests is the queue the review RPC is driven from, and nothing in this
-- file read it. Its region filter decides which requests an admin is shown, so it has to read
-- the same region the review decides with - the authority helper - and not the region the
-- member can write themselves. The case that tells the two helpers apart: a merchant owner
-- verified in region B (a second root, outside this admin's scope) whose own choice is the
-- admin's region A. Discovery answers A, so a discovery filter lists the row; authority answers
-- B, so an authority filter hides it. Both helpers are asserted on that same owner here, so the
-- last assertion cannot pass for the wrong reason.
DO $t10$
DECLARE
  v_country constant uuid := '00000000-0000-0000-0000-000000000001';
  v_a uuid := gen_random_uuid();       -- a second root: outside the admin's scope
  v_admin uuid := gen_random_uuid();
  v_sup uuid := gen_random_uuid();
  v_o_in uuid := gen_random_uuid();
  v_o_out uuid := gen_random_uuid();
  v_o_disc uuid := gen_random_uuid();
  v_m_in uuid := gen_random_uuid();
  v_m_out uuid := gen_random_uuid();
  v_m_disc uuid := gen_random_uuid();
  v_req_in uuid;
  v_req_out uuid;
  v_req_disc uuid;
  v_res jsonb;
  v_ids uuid[];
  v_res_text text;
BEGIN
  INSERT INTO public.regions(id, code, type, name_ar, name_en)
  VALUES (v_a, v_a::text, 'area', '971 list A', '971 list A');
  INSERT INTO auth.users(id, email) VALUES
    (v_admin, v_admin::text || '@971.invalid'),
    (v_sup,   v_sup::text   || '@971.invalid'),
    (v_o_in,  v_o_in::text  || '@971.invalid'),
    (v_o_out, v_o_out::text || '@971.invalid'),
    (v_o_disc, v_o_disc::text || '@971.invalid') ON CONFLICT DO NOTHING;
  INSERT INTO public.users(id, email, role) VALUES
    (v_admin, v_admin::text || '@971.invalid', 'admin'),
    (v_sup,   v_sup::text   || '@971.invalid', 'owner'),
    (v_o_in,  v_o_in::text  || '@971.invalid', 'merchant'),
    (v_o_out, v_o_out::text || '@971.invalid', 'merchant'),
    (v_o_disc, v_o_disc::text || '@971.invalid', 'merchant')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES (v_admin, v_sup, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope)
  VALUES (v_admin, v_country, 'descendants');
  INSERT INTO public.admin_permission_grants(admin_id, permission)
  VALUES (v_admin, 'FINANCIAL_SETTLEMENT_APPROVE');
  -- The verified region is the authority. The third owner is verified in the second root and has
  -- chosen the admin's region for themselves: the one shape where the two helpers disagree.
  INSERT INTO public.user_region_preferences(user_id, region_id, source, member_choice_region_id) VALUES
    (v_o_in,   v_country, 'verified', v_country),
    (v_o_out,  v_a,       'verified', v_a),
    (v_o_disc, v_a,       'verified', v_country);
  INSERT INTO public.merchants(id, owner_user_id, name, type) VALUES
    (v_m_in,   v_o_in,   '971 list in',   'grocery'),
    (v_m_out,  v_o_out,  '971 list out',  'grocery'),
    (v_m_disc, v_o_disc, '971 list disc', 'grocery');
  INSERT INTO public.merchant_ledger(merchant_id, entry_type, amount, description) VALUES
    (v_m_in,   'credit', 500, '971 list fixture'),
    (v_m_out,  'credit', 500, '971 list fixture'),
    (v_m_disc, 'credit', 500, '971 list fixture');

  -- one pending request each, opened by its own owner
  PERFORM set_config('request.jwt.claim.sub', v_o_in::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(10, v_m_in);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971 list: the in-scope payout request failed: %', v_res;
  END IF;
  v_req_in := (v_res->>'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', v_o_out::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(10, v_m_out);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971 list: the out-of-scope payout request failed: %', v_res;
  END IF;
  v_req_out := (v_res->>'id')::uuid;

  PERFORM set_config('request.jwt.claim.sub', v_o_disc::text, true);
  PERFORM set_config('role','authenticated',true);
  v_res := public.merchant_request_payout(10, v_m_disc);
  PERFORM set_config('role','none',true);
  IF (v_res->>'ok')::boolean IS NOT TRUE THEN
    RAISE EXCEPTION '971 list: the discriminating payout request failed: %', v_res;
  END IF;
  v_req_disc := (v_res->>'id')::uuid;

  -- the premise: for the third owner the two helpers answer differently
  PERFORM set_config('request.jwt.claim.sub', v_admin::text, true);
  IF public._member_verified_region_id(v_o_disc) IS DISTINCT FROM v_a THEN
    RAISE EXCEPTION '971 list: the authority helper answers % for the third owner, not the verified region %',
      public._member_verified_region_id(v_o_disc), v_a;
  END IF;
  IF public._member_region_id(v_o_disc) IS DISTINCT FROM v_country THEN
    RAISE EXCEPTION '971 list: the discovery helper answers % for the third owner, not their own choice %',
      public._member_region_id(v_o_disc), v_country;
  END IF;

  -- the list itself. 1022 gated admin_list_payout_requests to the platform owner,
  -- so the country admin is refused at that gate. This caller is deliberately kept
  -- fully qualified - it holds the region assignment and the permission above - so
  -- FORBIDDEN can only be the owner gate and not a missing grant.
  PERFORM set_config('role','authenticated',true);
  v_res := public.admin_list_payout_requests('pending', 50);
  PERFORM set_config('role','none',true);
  IF v_res->>'code' IS DISTINCT FROM 'FORBIDDEN' THEN
    RAISE EXCEPTION '971 list: a country admin was not refused the payout queue: %', v_res;
  END IF;
  -- A refusal that still carried rows would pass a code-only check, which is the
  -- shape of a gate that returns the answer and the error together.
  IF v_res ? 'requests' THEN
    RAISE EXCEPTION '971 list: the refused queue call still returned a requests key: %', v_res;
  END IF;

  -- WHAT THIS CASE NO LONGER ASSERTS, AND WHERE IT WENT.
  --
  -- The behavioural half is gone, and it is gone because the code bypasses the thing
  -- it was testing. 1022 gates this function to the owner, and the body then bypasses
  -- its own region filter for that caller:
  --     WHERE (public._is_owner_uid(auth.uid()) OR ( ...region checks... ))
  -- So the only caller who can reach the function is the caller who never evaluates
  -- the filter, and no fixture can observe it through the RPC. Three assertions were
  -- removed rather than left failing or made to pass by a weaker reading:
  --   1. the in-scope pending payout is listed;
  --   2. the out-of-scope pending payout is not listed;
  --   3. the owner verified in A who chose the country is not listed by discovery.
  -- The three fixtures below (v_req_in, v_req_out, v_req_disc) are kept, unused by any
  -- assertion, precisely so they are staged for the restoration: they are the rows
  -- those three assertions need. todo-01M9826465QPN6WN0V3NQQ9SGT owns the bypass,
  -- asks whether the owner path should be region-scoped rather than filter-bypassing,
  -- and whoever fixes it restores those three assertions here. Until then the filter
  -- is pinned in source only, which is the honest thing it can be.

  -- the source of the filter, now its only witness: a behavioural check on a country
  -- admin cannot fail for a discovery filter alone on a database where the two agree,
  -- so the body is checked with its comments stripped - the form the code calls the
  -- helper, not a LIKE over a name a comment would satisfy
  SELECT pg_get_functiondef('public.admin_list_payout_requests(text,integer)'::regprocedure) INTO v_res_text;
  v_res_text := regexp_replace(v_res_text, '--[^\n]*', '', 'g');
  IF position('_member_verified_region_id(' in v_res_text) = 0 THEN
    RAISE EXCEPTION '971 list: the queue does not read the authority helper, so its region filter is not the region the review decides with';
  END IF;
  IF position('_member_region_id(' in v_res_text) > 0 THEN
    RAISE EXCEPTION '971 list: the queue still reads the discovery helper, which the member writes';
  END IF;

  DELETE FROM public.merchant_payout_requests WHERE merchant_id IN (v_m_in, v_m_out, v_m_disc);
  DELETE FROM public.merchant_ledger WHERE merchant_id IN (v_m_in, v_m_out, v_m_disc);
  DELETE FROM public.merchants WHERE id IN (v_m_in, v_m_out, v_m_disc);
  DELETE FROM public.user_region_preferences WHERE user_id IN (v_o_in, v_o_out, v_o_disc);
  DELETE FROM public.regions WHERE id = v_a;
END
$t10$;

select 'PASS 971: member write path closed, authority and discovery are separate columns, the authority helper answers only its owner, an admin or a backend, the removal path downgrades the authority it wrote, the payout records its approval region, mark-paid writes the debit once when the money moves, refuses one short of its request and refuses one it cannot recognise as this payout''s rather than guessing, the reversal nets the payout to zero, the payout queue is owner-only under 1022 with its region filter pinned in source until the owner bypass is scoped, and the discovery-helper consumer set is pinned' as result;
