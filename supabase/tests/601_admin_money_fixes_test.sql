-- Run after migration 601. Everything is rolled back.
-- Covers H1 (withdrawal review + reject reversal + paid state), H2
-- (receiving accounts locked down, RPC masked for plain users), H3
-- (funding approval self-check + the broken-column fix), H4 (wallet_refund
-- dropped, _wallet_credit internal-only + dedupe), H7 (cross-overload
-- topup/pay idempotency with canonical ledger types), M1 (payout
-- self-review + reject needs a reason) and M3 (payout paid + reversal).
BEGIN;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

DO $$
DECLARE
  o   uuid := gen_random_uuid();   -- owner
  cg  uuid := gen_random_uuid();   -- country admin WITH FINANCIAL_SETTLEMENT_APPROVE
  ca  uuid := gen_random_uuid();   -- country admin WITHOUT the grant
  ra  uuid := gen_random_uuid();   -- regional admin WITH the grant
  c1  uuid := gen_random_uuid();   -- customer (also a funding-request owner)
  fa  uuid := gen_random_uuid();   -- financial-permission holder (approve_wallet_funding)
  mo  uuid := gen_random_uuid();   -- merchant owner of m1
  mu2 uuid := gen_random_uuid();   -- merchant owner of m2 AND a country admin (M1 self-review)
  du  uuid := gen_random_uuid();   -- driver user of d1
  du2 uuid := gen_random_uuid();   -- driver user of d2 AND a country admin (H1 self-review)
  root uuid := gen_random_uuid();
  child uuid := gen_random_uuid();
  m1  uuid := gen_random_uuid();
  m2  uuid := gen_random_uuid();
  d1  uuid := gen_random_uuid();
  d2  uuid := gen_random_uuid();
  fr1 uuid := gen_random_uuid();   -- funding request (self-approval probe)
  fr2 uuid := gen_random_uuid();   -- funding request (happy path)
  w1  uuid; w2 uuid; w3 uuid; w4 uuid; w5 uuid; w6 uuid;
  j   jsonb; j2 jsonb;
  n   int; bal numeric; ref uuid; tx uuid;
  masked boolean;
BEGIN
  -- ---------- fixtures ----------
  INSERT INTO auth.users(id,email) SELECT g, g::text||'@example.invalid'
    FROM unnest(ARRAY[o,cg,ca,ra,c1,fa,mo,mu2,du,du2]) g;
  INSERT INTO public.users(id,email,role)
    SELECT id, email, 'customer' FROM auth.users
    WHERE id IN (o,cg,ca,ra,c1,fa,mo,mu2,du,du2)
    ON CONFLICT (id) DO NOTHING;
  UPDATE public.users SET role = 'owner' WHERE id = o;
  UPDATE public.users SET role = 'admin' WHERE id IN (cg,ca,ra,mu2,du2);
  UPDATE public.users SET role = 'merchant' WHERE id = mo;
  UPDATE public.users SET role = 'driver' WHERE id = du; -- du2 stays 'admin': the H1 self-review probe needs du2 to pass the country-admin gate (which requires users.role = 'admin'); the driver row d2 still links to du2
  INSERT INTO public.admin_management(admin_id,supervisor_id,is_active,created_by) VALUES
    (cg,o,true,o),(ca,o,true,o),(ra,o,true,o),(mu2,o,true,o),(du2,o,true,o);
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (root,'T601-R','country','اختبار ٦٠١',NULL),
    (child,'T601-C','city','اختبار ٦٠١ ج',root);
  -- 805: admin_review_withdrawal resolves the captain's region from users.region_id,
  -- and _ops_scope_region falls back to the OLDEST root region, which is not this
  -- test's root. Give both fixture captains the root region explicitly so the gate
  -- resolves to the region cg is actually assigned to: d1's user du for the approve
  -- path, and d2's user du2 for the self-review probe, which otherwise answers
  -- FORBIDDEN at the scope gate before the self-review check can run. Same class as
  -- the 610 M2 note below: once a function is region-scoped, every fixture that
  -- calls it has to set up the region it now needs.
  UPDATE public.users SET region_id = root WHERE id IN (du, du2);
  INSERT INTO public.admin_region_assignments(admin_id,region_id,scope,created_by) VALUES
    (cg,root,'descendants',o),(ca,root,'descendants',o),
    (ra,child,'descendants',o),(mu2,root,'descendants',o),(du2,root,'descendants',o);
  -- 610 M2: payout review is region-scoped and a merchant whose region cannot
  -- be resolved fails closed, so the fixture merchants' owners get a region.
  -- 971: the payout exits read the AUTHORITY helper, which counts only a
  -- 'verified' row; a 'manual' row is the owner's own choice and no longer
  -- decides which admin may approve their money. The product path that writes
  -- 'verified' is admin_assign_region_by_id (baseline:3837); the fixture writes
  -- it directly because there is no admin session here.
  INSERT INTO public.user_region_preferences(user_id,region_id,source) VALUES
    (mu2,root,'verified'),(mo,root,'verified');
  INSERT INTO public.admin_permission_grants(admin_id,permission,granted_by) VALUES
    (cg,'FINANCIAL_SETTLEMENT_APPROVE',o),
    (ra,'FINANCIAL_SETTLEMENT_APPROVE',o),
    (mu2,'FINANCIAL_SETTLEMENT_APPROVE',o),
    (du2,'FINANCIAL_SETTLEMENT_APPROVE',o);
  INSERT INTO public.financial_permissions(user_id,permission,granted_by) VALUES
    (fa,'approve_wallet_funding',o),
    (c1,'approve_wallet_funding',o),
    (fa,'manage_receiving_accounts',o);
  INSERT INTO public.merchants(id,owner_user_id,name,type) VALUES
    (m1,mo,'601-a','grocery'),(m2,mu2,'601-b','grocery');
  INSERT INTO public.merchant_ledger(merchant_id,entry_type,amount,description) VALUES
    (m1,'credit',500,'601 fixture'),(m2,'credit',100,'601 fixture');
  INSERT INTO public.drivers(id,user_id,full_name,status,is_verified,is_active,accepts_deliveries,service_types,max_delivery_distance_km,max_weight_kg)
    VALUES
    (d1,du,'601 d1','approved',true,true,true,ARRAY['parcel']::text[],15,20),
    (d2,du2,'601 d2','approved',true,true,true,ARRAY['parcel']::text[],15,20);
  INSERT INTO public.driver_earnings(driver_id,type,amount,description) VALUES
    (d1,'trip',500,'601 fixture'),(d2,'trip',100,'601 fixture');
  DELETE FROM public.financial_receiving_accounts WHERE method = 'other';
  INSERT INTO public.financial_receiving_accounts(method, display_name, account_identifier, is_active)
    VALUES ('other','zz601 active','ACC-601-SECRET',true);
  INSERT INTO public.wallet_funding_requests(id,user_id,amount,method,reference,status)
    VALUES (fr1,c1,75,'instapay','601-H3-self','pending'),
           (fr2,c1,75,'instapay','601-H3-ok','pending');

  PERFORM set_config('role','authenticated',true);

  -- ============ H1: withdrawal review ============
  -- d1 requests 100 (hold deducted: balance 500 -> 400)
  PERFORM pg_temp.as_user(du);
  j := public.request_withdrawal(d1, 100, 'bank', 'k601w1');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: withdrawal request failed: %', j; END IF;
  w1 := (j->>'withdrawal_id')::uuid;
  SELECT earnings_balance INTO bal FROM public.drivers WHERE id = d1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the drivers row and the assertion below would have compared nothing'; END IF;
  IF bal <> 400 THEN RAISE EXCEPTION '601 H1: hold not deducted, balance %', bal; END IF;

  -- no-grant admin and customer are refused at the gate
  PERFORM pg_temp.as_user(ca);
  j := public.admin_review_withdrawal(w1, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '601 H1: ungranted admin must be refused, got %', j; END IF;
  PERFORM pg_temp.as_user(c1);
  j := public.admin_review_withdrawal(w1, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '601 H1: customer must be refused, got %', j; END IF;

  -- 805: a grant scoped to another region must not approve this captain's money.
  -- ra holds FINANCIAL_SETTLEMENT_APPROVE but is assigned to the child region,
  -- which is not an ancestor of the captain's root region. This assertion did not
  -- exist before 805, because the old one-argument gate treated a NULL region as
  -- "any grant row counts" and let exactly this caller through.
  PERFORM pg_temp.as_user(ra);
  j := public.admin_review_withdrawal(w1, true, NULL);
  IF j->>'code' <> 'FORBIDDEN' THEN RAISE EXCEPTION '601 H1: region-mismatched admin must be refused, got %', j; END IF;

  -- approve: status flips, the hold stands (money still owed, not yet sent)
  PERFORM pg_temp.as_user(cg);
  j := public.admin_review_withdrawal(w1, true, '601 approve');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: approve failed: %', j; END IF;
  -- Withdrawal rows are owner-visible only (withdrawals_owner_select): read
  -- them back as the driver, or RLS hides the row and the check below is
  -- vacuous (NULL <> 'approved' is NULL, never true).
  PERFORM pg_temp.as_user(du);
  IF (SELECT status FROM public.withdrawal_requests WHERE id = w1) <> 'approved' THEN
    RAISE EXCEPTION '601 H1: not approved'; END IF;
  SELECT earnings_balance INTO bal FROM public.drivers WHERE id = d1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the drivers row and the assertion below would have compared nothing'; END IF;
  IF bal <> 400 THEN RAISE EXCEPTION '601 H1: approve must not move money, balance %', bal; END IF;
  -- double review is refused
  PERFORM pg_temp.as_user(cg);
  j := public.admin_review_withdrawal(w1, true, NULL);
  IF j->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION '601 H1: double review allowed, got %', j; END IF;
  -- mark paid: only from approved, no ledger change
  j := public.admin_mark_withdrawal_paid(w1, '601 bank sent');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: mark paid failed: %', j; END IF;
  -- Same RLS read-back as above: as the reviewing admin the row is hidden,
  -- so both SELECTs return NULL and NULL IS DISTINCT FROM cg is true.
  PERFORM pg_temp.as_user(du);
  IF (SELECT status FROM public.withdrawal_requests WHERE id = w1) <> 'paid'
     OR (SELECT paid_by FROM public.withdrawal_requests WHERE id = w1) IS DISTINCT FROM cg THEN
    RAISE EXCEPTION '601 H1: not paid / paid_by not recorded'; END IF;
  SELECT earnings_balance INTO bal FROM public.drivers WHERE id = d1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the drivers row and the assertion below would have compared nothing'; END IF;
  IF bal <> 400 THEN RAISE EXCEPTION '601 H1: mark paid must not move money, balance %', bal; END IF;

  -- second request 50, then reject: reason required, then the hold is returned
  PERFORM pg_temp.as_user(du);
  j := public.request_withdrawal(d1, 50, 'bank', 'k601w2');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: second request failed: %', j; END IF;
  w2 := (j->>'withdrawal_id')::uuid;
  PERFORM pg_temp.as_user(cg);
  j := public.admin_review_withdrawal(w2, false, NULL);
  IF j->>'code' <> 'NOTE_REQUIRED' THEN RAISE EXCEPTION '601 H1: reject without reason must need a note, got %', j; END IF;
  j := public.admin_review_withdrawal(w2, false, 'bank details wrong');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: reject failed: %', j; END IF;
  -- Withdrawal rows and driver_earnings rows are owner-visible only
  -- (withdrawals_owner_select, "earnings owner read"): read them back as
  -- the driver, or the rejection check is vacuous and the earnings count
  -- comes back 0 instead of 1.
  PERFORM pg_temp.as_user(du);
  IF (SELECT status FROM public.withdrawal_requests WHERE id = w2) <> 'rejected'
     OR (SELECT rejection_reason FROM public.withdrawal_requests WHERE id = w2) <> 'bank details wrong' THEN
    RAISE EXCEPTION '601 H1: rejection not recorded'; END IF;
  SELECT earnings_balance INTO bal FROM public.drivers WHERE id = d1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the drivers row and the assertion below would have compared nothing'; END IF;
  IF bal <> 400 THEN RAISE EXCEPTION '601 H1: reject must return the hold, balance %', bal; END IF;
  SELECT count(*) INTO n FROM public.driver_earnings
    WHERE driver_id = d1 AND type = 'withdrawal' AND amount = 50;
  IF n <> 1 THEN RAISE EXCEPTION '601 H1: compensating +50 row missing, got %', n; END IF;
  -- a rejected request cannot be marked paid
  PERFORM pg_temp.as_user(cg);
  j := public.admin_mark_withdrawal_paid(w2, NULL);
  IF j->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION '601 H1: rejected request marked paid, got %', j; END IF;

  -- self-review: the driver is also a country admin with the grant, but may
  -- not review their own withdrawal
  PERFORM pg_temp.as_user(du2);
  j := public.request_withdrawal(d2, 30, 'bank', 'k601w3');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: self-review fixture request failed: %', j; END IF;
  w3 := (j->>'withdrawal_id')::uuid;
  j := public.admin_review_withdrawal(w3, true, NULL);
  IF j->>'code' <> 'SELF_REVIEW_NOT_ALLOWED' THEN RAISE EXCEPTION '601 H1: self-review must be blocked, got %', j; END IF;
  PERFORM pg_temp.as_user(cg);
  j := public.admin_review_withdrawal(w3, true, '601 ok');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: another admin must be able to approve, got %', j; END IF;

  -- ============ H2: receiving accounts ============
  -- plain authenticated user: nothing via the table any more (601 drops the
  -- broad policy); the permission holder still reads via the admin policy
  PERFORM pg_temp.as_user(c1);
  SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM public.financial_receiving_accounts;
  IF n <> 0 THEN RAISE EXCEPTION '601 H2: plain user still reads receiving accounts, saw %', n; END IF;
  PERFORM pg_temp.as_user(fa);
  SELECT count(*) INTO n FROM public.financial_receiving_accounts WHERE method = 'other';
  IF n <> 1 THEN RAISE EXCEPTION '601 H2: permission holder lost table access, saw %', n; END IF;
  RESET ROLE;
  PERFORM set_config('role','authenticated',true);

  -- RPC as a plain user: masked rows (no account_identifier anywhere)
  PERFORM pg_temp.as_user(c1);
  j := public.get_active_receiving_accounts();
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H2: masked RPC failed: %', j; END IF;
  IF (j::text LIKE '%ACC-601-SECRET%') THEN RAISE EXCEPTION '601 H2: masked RPC leaked the identifier'; END IF;
  SELECT bool_and(NOT (elem ? 'account_identifier')) INTO masked
    FROM jsonb_array_elements(j->'accounts') elem;
  IF masked IS NOT TRUE THEN RAISE EXCEPTION '601 H2: masked row carries account_identifier'; END IF;
  -- RPC as a permission holder and as a merchant owner: full rows
  PERFORM pg_temp.as_user(fa);
  j := public.get_active_receiving_accounts();
  IF NOT (j::text LIKE '%ACC-601-SECRET%') THEN RAISE EXCEPTION '601 H2: permission holder must see identifiers'; END IF;
  PERFORM pg_temp.as_user(mo);
  j := public.get_active_receiving_accounts();
  IF NOT (j::text LIKE '%ACC-601-SECRET%') THEN RAISE EXCEPTION '601 H2: merchant owner must see identifiers'; END IF;
  -- RPC as anonymous: refused
  PERFORM pg_temp.as_user(NULL);
  j := public.get_active_receiving_accounts();
  IF j->>'code' <> 'UNAUTHENTICATED' THEN RAISE EXCEPTION '601 H2: anonymous must be refused, got %', j; END IF;

  -- ============ H3: funding approval ============
  -- the requester holds approve_wallet_funding but may not approve their own
  PERFORM pg_temp.as_user(c1);
  j := public.approve_wallet_funding_request(fr1);
  IF j->>'code' <> 'SELF_APPROVAL' THEN RAISE EXCEPTION '601 H3: self-approval must be blocked, got %', j; END IF;
  -- another holder approves: end-to-end credit (this never worked before
  -- 601: the old INSERT/UPDATE named columns that do not exist)
  PERFORM pg_temp.as_user(fa);
  j := public.approve_wallet_funding_request(fr2);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H3: approval failed: %', j; END IF;
  IF (j->>'new_balance')::numeric <> 75 THEN RAISE EXCEPTION '601 H3: new_balance wrong, got %', j; END IF;
  tx := (j->>'transaction_id')::uuid;
  -- The wallet, its ledger and the funding request are owner-visible only
  -- ("Users can view own wallet", wallet_transactions_select_own,
  -- "Users can view own funding requests"): read them back as the request
  -- owner c1, or as the approver fa the rows are hidden — the ledger EXISTS
  -- fails and processed_at IS NULL trips the check below.
  PERFORM pg_temp.as_user(c1);
  SELECT balance INTO bal FROM public.wallets WHERE user_id = c1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 75 THEN RAISE EXCEPTION '601 H3: wallet not credited, balance %', bal; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.wallet_transactions
                  WHERE id = tx AND user_id = c1 AND type = 'credit'
                    AND reference_type = 'funding_approval' AND reference_id = fr2
                    AND balance_after = 75) THEN
    RAISE EXCEPTION '601 H3: ledger row wrong or missing'; END IF;
  IF (SELECT status FROM public.wallet_funding_requests WHERE id = fr2) <> 'approved'
     OR (SELECT processed_by FROM public.wallet_funding_requests WHERE id = fr2) IS DISTINCT FROM fa
     OR (SELECT processed_at FROM public.wallet_funding_requests WHERE id = fr2) IS NULL THEN
    RAISE EXCEPTION '601 H3: request not marked processed'; END IF;
  -- a second approval is refused
  PERFORM pg_temp.as_user(fa);
  j := public.approve_wallet_funding_request(fr2);
  IF j->>'code' <> 'INVALID_STATUS' THEN RAISE EXCEPTION '601 H3: double approval allowed, got %', j; END IF;

  -- ============ H4: wallet_refund dropped, _wallet_credit internal-only ============
  IF to_regprocedure('public.wallet_refund(uuid, numeric, text, text, uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '601 H4: wallet_refund must be dropped'; END IF;
  IF has_function_privilege('anon', 'public._wallet_credit(uuid,numeric,text,text,uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._wallet_credit(uuid,numeric,text,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '601 H4: _wallet_credit still executable by API roles'; END IF;

  -- a direct call with no trusted caller is refused, even as the owner role
  PERFORM set_config('role','none',true);
  j := public._wallet_credit(c1, 25, '601 direct', 'qa', gen_random_uuid());
  IF j->>'code' <> 'FORBIDDEN_INTERNAL_ONLY' THEN
    RAISE EXCEPTION '601 H4: direct _wallet_credit must be internal-only, got %', j; END IF;
  -- the way a trusted caller (cancel / refund review) calls it: set the
  -- transaction-local flag, then the credit works, dedupes on
  -- (wallet, reference), conflicts on a different amount, and still allows
  -- a different reference_type for the same reference id (a cancel refund
  -- and a delay apology for one order are different money)
  PERFORM set_config('delwaqty.wallet_credit_internal', 'on', true);
  ref := gen_random_uuid();
  j := public._wallet_credit(c1, 25, '601 credit', 'qa', ref);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H4: flagged credit failed: %', j; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = c1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 100 THEN RAISE EXCEPTION '601 H4: balance after credit should be 100 (75 funding + 25), got %', bal; END IF;
  j2 := public._wallet_credit(c1, 25, '601 credit', 'qa', ref);
  IF (j2->>'duplicate')::boolean IS NOT TRUE OR j2->>'transaction_id' <> j->>'transaction_id' THEN
    RAISE EXCEPTION '601 H4: retry must return the first credit, got %', j2; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = c1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 100 THEN RAISE EXCEPTION '601 H4: retry credited again, balance %', bal; END IF;
  j2 := public._wallet_credit(c1, 26, '601 credit', 'qa', ref);
  IF j2->>'code' <> 'IDEMPOTENCY_CONFLICT' THEN RAISE EXCEPTION '601 H4: same reference, other amount must conflict, got %', j2; END IF;
  -- Migration 610 makes _wallet_credit write user_id, so the 558 unique index
  -- (user_id, type, reference_id) now covers its rows. The earlier promise
  -- that one reference id may be credited under two reference_types was
  -- dropped on purpose: each credit type uses its own reference id (cancel
  -- refund = order id, refund review = request id). A different credit uses
  -- a fresh reference id; a retry of the same (type, id) stays a duplicate.
  j2 := public._wallet_credit(c1, 10, '601 refund', 'refund', gen_random_uuid());
  IF (j2->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H4: a credit with a fresh reference id must credit, got %', j2; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = c1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 110 THEN RAISE EXCEPTION '601 H4: balance after refund-type credit should be 110, got %', bal; END IF;
  PERFORM set_config('delwaqty.wallet_credit_internal', 'off', true);

  -- ============ H7: cross-overload topup/pay idempotency ============
  -- 218 revoked authenticated's EXECUTE on wallet_topup (money-RPC
  -- lockdown; top-up goes through the payment-callback path), so the
  -- topup calls run as service_role, the role that legitimately holds
  -- EXECUTE. auth.uid() still comes from the as_user(c1) JWT claim, so
  -- the calls still act for c1. wallet_pay keeps its authenticated
  -- grant and runs under the same role for the cross-overload pairs.
  PERFORM set_config('role','service_role',true);
  PERFORM pg_temp.as_user(c1);
  -- 4-arg topup now writes the canonical 'credit' type ...
  j := public.wallet_topup(100, 'manual', NULL, 'k601a');
  IF (j->>'balance')::numeric <> 210 THEN RAISE EXCEPTION '601 H7: 4-arg topup balance wrong, got %', j; END IF;
  tx := (j->>'transaction_id')::uuid;
  SELECT reference_id INTO ref FROM public.wallet_transactions WHERE id = tx;
  IF NOT EXISTS (SELECT 1 FROM public.wallet_transactions
                  WHERE id = tx AND type = 'credit' AND reference_type = 'topup') THEN
    RAISE EXCEPTION '601 H7: 4-arg topup must write type credit'; END IF;
  -- ... so the 5-arg overload with the same reference hits the same row
  j2 := public.wallet_topup(c1, 100, 'd', 'topup', ref);
  IF (j2->>'duplicate')::boolean IS NOT TRUE OR j2->>'transaction_id' <> j->>'transaction_id' THEN
    RAISE EXCEPTION '601 H7: 5-arg topup with the 4-arg reference must duplicate, got %', j2; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = c1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 210 THEN RAISE EXCEPTION '601 H7: cross-overload topup credited twice, balance %', bal; END IF;
  -- 4-arg pay now writes the canonical 'debit' type ...
  j := public.wallet_pay(30, 'order', 'order', gen_random_uuid()::text);
  IF (j->>'balance')::numeric <> 180 THEN RAISE EXCEPTION '601 H7: 4-arg pay balance wrong, got %', j; END IF;
  tx := (j->>'transaction_id')::uuid;
  SELECT reference_id INTO ref FROM public.wallet_transactions WHERE id = tx;
  IF NOT EXISTS (SELECT 1 FROM public.wallet_transactions
                  WHERE id = tx AND type = 'debit') THEN
    RAISE EXCEPTION '601 H7: 4-arg pay must write type debit'; END IF;
  -- ... so the 5-arg overload with the same reference hits the same row
  j2 := public.wallet_pay(c1, 30, 'd', 'payment', ref);
  IF (j2->>'duplicate')::boolean IS NOT TRUE OR j2->>'transaction_id' <> j->>'transaction_id' THEN
    RAISE EXCEPTION '601 H7: 5-arg pay with the 4-arg reference must duplicate, got %', j2; END IF;
  SELECT balance INTO bal FROM public.wallets WHERE user_id = c1;
  IF bal IS NULL THEN RAISE EXCEPTION '601_admin_money_fixes: bal came back NULL, so this session could not see the wallets row and the assertion below would have compared nothing'; END IF;
  IF bal <> 180 THEN RAISE EXCEPTION '601 H7: cross-overload pay debited twice, balance %', bal; END IF;
  -- back to authenticated: the payout sections below run as the client role
  PERFORM set_config('role','authenticated',true);

  -- ============ M1: payout fixtures, approved and rejected by the owner ============
  -- 1022 (2026-12-07): payouts are the owner's alone. Two guarantees died here
  -- and were replaced, not lost: that a country admin's region scope decided
  -- which payouts it could review, and that an admin could not review its own.
  -- Both are asserted in supabase/tests/1022_admin_payout_owner_only_test.sql,
  -- which has the owner review his own payout and get SELF_REVIEW_NOT_ALLOWED.
  -- What survives here is the fixture M3 runs on, and the reject-needs-a-reason
  -- rule, which no other suite asserts.
  PERFORM pg_temp.as_user(mu2);
  j := public.merchant_request_payout(20);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M1: fixture payout request failed: %', j; END IF;
  w4 := (j->>'id')::uuid;
  PERFORM pg_temp.as_user(mo);
  j := public.merchant_request_payout(50);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M1: fixture payout 2 failed: %', j; END IF;
  w5 := (j->>'id')::uuid;
  PERFORM pg_temp.as_user(o);
  j := public.admin_review_payout(w4, true, '601 ok');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M1: the owner must approve, got %', j; END IF;
  j := public.admin_review_payout(w5, false, NULL);
  IF j->>'code' <> 'NOTE_REQUIRED' THEN RAISE EXCEPTION '601 M1: reject without reason must need a note, got %', j; END IF;
  j := public.admin_review_payout(w5, false, '601 no funds proof');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M1: reject with reason failed, got %', j; END IF;
  -- the list RPC accepts the new statuses (the owner lists everything).
  j := public.admin_list_payout_requests('paid', 5);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M1: list paid failed, got %', j; END IF;
  j := public.admin_list_payout_requests('reversed', 5);
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M1: list reversed failed, got %', j; END IF;

  -- ============ M3: payout paid + reversal ============
  -- w4 was approved by the owner above: the approve-time debit (20) is posted
  PERFORM pg_temp.as_user(o);
  IF NOT EXISTS (SELECT 1 FROM public.merchant_ledger
                  WHERE merchant_id = m2 AND entry_type = 'debit' AND amount = 20) THEN
    RAISE EXCEPTION '601 M3: approve-time debit missing'; END IF;
  -- mark paid: status flips, no new ledger row
  j := public.admin_mark_payout_paid(w4, '601 bank sent');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M3: mark paid failed: %', j; END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = w4) <> 'paid'
     OR (SELECT paid_by FROM public.merchant_payout_requests WHERE id = w4) IS DISTINCT FROM o
     OR (SELECT paid_at FROM public.merchant_payout_requests WHERE id = w4) IS NULL THEN
    RAISE EXCEPTION '601 M3: not paid / paid_by/paid_at not recorded'; END IF;
  SELECT count(*) INTO n FROM public.merchant_ledger WHERE merchant_id = m2 AND entry_type = 'debit';
  IF n <> 1 THEN RAISE EXCEPTION '601 M3: mark paid must not write ledger, debits %', n; END IF;
  -- reverse the paid payout: reason required, compensating CREDIT row
  -- (not 'reversal': every balance consumer treats non-credit as a debit)
  j := public.admin_reverse_payout(w4, NULL);
  IF j->>'code' <> 'NOTE_REQUIRED' THEN RAISE EXCEPTION '601 M3: reversal without reason must need a note, got %', j; END IF;
  j := public.admin_reverse_payout(w4, 'bank rejected the transfer');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 M3: reversal failed: %', j; END IF;
  IF (SELECT status FROM public.merchant_payout_requests WHERE id = w4) <> 'reversed' THEN
    RAISE EXCEPTION '601 M3: not reversed'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.merchant_ledger
                  WHERE merchant_id = m2 AND entry_type = 'credit' AND amount = 20
                    AND description LIKE 'Payout reversal%') THEN
    RAISE EXCEPTION '601 M3: compensating credit row missing'; END IF;
  IF EXISTS (SELECT 1 FROM public.merchant_ledger
              WHERE merchant_id = m2 AND entry_type = 'reversal') THEN
    RAISE EXCEPTION '601 M3: a reversal-typed row would debit again'; END IF;
  SELECT COALESCE(SUM(CASE WHEN entry_type = 'credit' THEN amount ELSE -amount END), 0)
    INTO bal FROM public.merchant_ledger WHERE merchant_id = m2;
  IF bal <> 100 THEN RAISE EXCEPTION '601 M3: balance after reversal should be 100, got %', bal; END IF;
  -- a reversed payout cannot be reversed or marked paid again
  j := public.admin_reverse_payout(w4, 'again');
  IF j->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION '601 M3: double reversal allowed, got %', j; END IF;
  j := public.admin_mark_payout_paid(w4, NULL);
  IF j->>'code' <> 'INVALID_STATE' THEN RAISE EXCEPTION '601 M3: reversed payout marked paid, got %', j; END IF;

  -- ============ catalog assertions ============
  IF to_regprocedure('public.admin_review_withdrawal(uuid,boolean,text)') IS NULL THEN
    RAISE EXCEPTION '601: admin_review_withdrawal missing'; END IF;
  IF to_regprocedure('public.admin_mark_withdrawal_paid(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '601: admin_mark_withdrawal_paid missing'; END IF;
  IF to_regprocedure('public.admin_mark_payout_paid(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '601: admin_mark_payout_paid missing'; END IF;
  IF to_regprocedure('public.admin_reverse_payout(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '601: admin_reverse_payout missing'; END IF;
  IF EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
              AND tablename = 'financial_receiving_accounts'
              AND policyname = 'receiving_accounts_select_active') THEN
    RAISE EXCEPTION '601: broad receiving-accounts policy still exists'; END IF;
  IF (SELECT count(*) FROM pg_policies WHERE schemaname = 'public'
       AND tablename = 'financial_receiving_accounts') <> 4 THEN
    RAISE EXCEPTION '601: expected exactly 4 policies on financial_receiving_accounts'; END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'public'
                  AND indexname = 'wallet_transactions_credit_ref_uniq') THEN
    RAISE EXCEPTION '601: credit-ref backstop index missing'; END IF;

  -- 805: the owner approves across regions. The owner holds every permission and is
  -- assigned to no region; a gate that stops the owner is a gate that gets worked
  -- around. Placed at the end so the extra hold does not disturb the balance
  -- assertions above.
  PERFORM pg_temp.as_user(du);
  j := public.request_withdrawal(d1, 25, 'bank', 'k601w6');
  IF (j->>'success')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: owner-probe request failed: %', j; END IF;
  w6 := (j->>'withdrawal_id')::uuid;
  PERFORM pg_temp.as_user(o);
  j := public.admin_review_withdrawal(w6, true, '601 owner approve');
  IF (j->>'ok')::boolean IS NOT TRUE THEN RAISE EXCEPTION '601 H1: the owner must approve across regions, got %', j; END IF;

  PERFORM set_config('role','none',true);
END
$$;

ROLLBACK;
