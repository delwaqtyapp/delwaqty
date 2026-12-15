-- Test for 1394 (approve_topup_request customer gate). Run after the
-- migration, on the final schema. Everything is rolled back.
--
--   A  the static body: the requester-role refusal sits after
--      SELF_APPROVAL and ALREADY_CREDITED and before the wallet is
--      touched, the refusals and credit path that existed are still
--      there, and the posture (SECURITY DEFINER, pinned search_path,
--      EXECUTE for authenticated and not anon) is unchanged.
--      reject_topup_request carries no customer refusal - the cleanup
--      path - and create_topup_request still carries 1380's. The exact
--      body digests are the migration's own postcheck, proven there;
--      this file asserts what the bodies do, in B and C, by calling
--      them.
--   B  the behaviour, by calling the thing: the owner approving a
--      customer request is refused TOPUP_DISABLED with the request
--      still pending and zero credit rows; merchant and driver
--      requests approve and credit exactly once; a request whose
--      account has no profile row is refused the same way (fail
--      closed); the owner's own request still answers SELF_APPROVAL; a
--      non-pending customer request still answers ALREADY_PROCESSED; a
--      caller holding no financial code still answers
--      FORBIDDEN_OWNER_ONLY on a customer request and learns nothing
--      about the requester's role; a delegate holding
--      FINANCIAL_TOPUP_APPROVE is refused on the customer request and
--      approves the merchant one; rejecting a customer request still
--      works; re-approving an approved request still answers
--      ALREADY_PROCESSED. The payer arms are what let this file tell a
--      role refusal from a function that refuses everything.
--   C  the red world, rebuilt by hand: the two splices come back out,
--      the rebuilt body carries no TOPUP_DISABLED, and the same owner
--      approval of a customer request then succeeds and credits the
--      wallet - the hole, live. The splices go back in, the refusal
--      is present again ahead of the credit, and the next customer
--      approval is refused with no credit. A guard
--      whose anchors had quietly moved would refuse in this section
--      instead of healing, and this file would say so.
--   D  the table door 1380 shut, re-asserted statically: no permissive
--      write policy and no INSERT privilege for a client role on
--      topup_requests, RLS on, admin reads untouched - the approval
--      guard is certified beside the door it relies on.

BEGIN;

-- The no-profile fixture (B4) is written here, at the top level, before
-- anything else runs. A topup_requests row whose account_id has no
-- public.users row cannot be inserted under the FK, so the fixture is
-- written with replication triggers off for one statement - the state
-- the guard's NULL branch exists for (an FK absent or rebuilt),
-- modelled rather than assumed. SET LOCAL at the top level is the form
-- this harness accepts (1273 writes its fixtures the same way); the
-- set_config form inside a DO block is refused here with "permission
-- denied to set parameter session_replication_role" (measured on this
-- PR's first CI run, run 49473138735), so the fixture lives outside the
-- B block and B reads these fixed ids.
SET LOCAL session_replication_role = replica;
INSERT INTO public.topup_requests(id, account_id, region_id, amount, currency, status, payment_method, transfer_reference) VALUES
  ('13940000-0000-4000-8000-000000000002', '13940000-0000-4000-8000-000000000001', NULL, 47, 'EGP', 'pending', 'vodafone_cash', 't1394-n1');
SET LOCAL session_replication_role = origin;

CREATE FUNCTION pg_temp.as_user(u uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims',
    CASE WHEN u IS NULL THEN '' ELSE json_build_object('sub',u,'role','authenticated')::text END, true);
  PERFORM set_config('request.jwt.claim.sub', coalesce(u::text,''), true);
END $f$;

-- A: the static body ----------------------------------------------------------
DO $a1394$
DECLARE
  v_src text;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.approve_topup_request(uuid)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: approve_topup_request is missing';
  ASSERT (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'public' AND p.proname = 'approve_topup_request') = 1,
    'A: approve_topup_request has more than one overload';
  ASSERT position('SELECT u.role INTO v_req_role FROM public.users u WHERE u.id = r.account_id' in v_src) > 0,
    'A: the requester-role read is not in the body';
  ASSERT position('TOPUP_DISABLED' in v_src) > 0,
    'A: the customer refusal is not in the body';
  ASSERT position('SELF_APPROVAL' in v_src) > 0
     AND position('SELF_APPROVAL' in v_src) < position('TOPUP_DISABLED' in v_src),
    'A: the guard does not sit after SELF_APPROVAL';
  ASSERT position('ALREADY_CREDITED' in v_src) > 0
     AND position('ALREADY_CREDITED' in v_src) < position('TOPUP_DISABLED' in v_src),
    'A: the guard does not sit after ALREADY_CREDITED';
  ASSERT position('TOPUP_DISABLED' in v_src) < position('_ensure_wallet' in v_src),
    'A: the guard sits after the wallet is touched';
  ASSERT position('FORBIDDEN_OWNER_ONLY' in v_src) > 0
     AND position('ALREADY_PROCESSED' in v_src) > 0
     AND position('NOT_FOUND' in v_src) > 0
     AND position('regional_collections' in v_src) > 0
     AND position('wallet_transactions' in v_src) > 0,
    'A: a pre-existing refusal or the credit path is gone';
  ASSERT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.approve_topup_request(uuid)'::regprocedure),
    'A: approve_topup_request lost SECURITY DEFINER';
  ASSERT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                  WHERE p.oid = 'public.approve_topup_request(uuid)'::regprocedure
                    AND c LIKE 'search_path=%'),
    'A: approve_topup_request lost its pinned search_path';
  ASSERT has_function_privilege('authenticated', 'public.approve_topup_request(uuid)', 'EXECUTE'),
    'A: authenticated lost EXECUTE - the payer paths need it; the refusal is in the body';
  ASSERT NOT has_function_privilege('anon', 'public.approve_topup_request(uuid)', 'EXECUTE'),
    'A: approve_topup_request is executable by anon';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.reject_topup_request(uuid,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: reject_topup_request is missing - the cleanup path is gone';
  ASSERT position('TOPUP_DISABLED' in v_src) = 0,
    'A: the customer refusal leaked into reject - a customer request must stay rejectable';
  ASSERT position('FORBIDDEN_OWNER_ONLY' in v_src) > 0
     AND position('ALREADY_PROCESSED' in v_src) > 0,
    'A: reject_topup_request lost a refusal it had';

  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  ASSERT v_src IS NOT NULL, 'A: create_topup_request is missing';
  ASSERT position('TOPUP_DISABLED' in v_src) > 0,
    'A: create_topup_request lost 1380''s customer refusal';
  RAISE NOTICE 'A: guard placement and posture intact, reject and create doors untouched';
END
$a1394$;

-- B: the behaviour ------------------------------------------------------------
DO $b$
DECLARE
  u_owner     uuid := gen_random_uuid();
  u_customer  uuid := gen_random_uuid();
  u_merchant  uuid := gen_random_uuid();
  u_driver    uuid := gen_random_uuid();
  u_noholder  uuid := gen_random_uuid();
  u_delegate  uuid := gen_random_uuid();
  u_noprofile uuid := '13940000-0000-4000-8000-000000000001';
  v_root      uuid;
  req_cust    uuid := gen_random_uuid();
  req_cust2   uuid := gen_random_uuid();
  req_cust3   uuid := gen_random_uuid();
  req_cust4   uuid := gen_random_uuid();
  req_rej     uuid := gen_random_uuid();
  req_merch   uuid := gen_random_uuid();
  req_merch2  uuid := gen_random_uuid();
  req_drv     uuid := gen_random_uuid();
  req_self    uuid := gen_random_uuid();
  req_noprof  uuid := '13940000-0000-4000-8000-000000000002';
  j           jsonb;
  n           int;
  v_bal       numeric;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (u_owner,    u_owner::text    || '@example.invalid'),
    (u_customer, u_customer::text || '@example.invalid'),
    (u_merchant, u_merchant::text || '@example.invalid'),
    (u_driver,   u_driver::text   || '@example.invalid'),
    (u_noholder, u_noholder::text || '@example.invalid'),
    (u_delegate, u_delegate::text || '@example.invalid');
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (u_owner,    u_owner::text    || '@example.invalid', 'owner',    'active'),
    (u_customer, u_customer::text || '@example.invalid', 'customer', 'active'),
    (u_merchant, u_merchant::text || '@example.invalid', 'merchant', 'active'),
    (u_driver,   u_driver::text   || '@example.invalid', 'driver',   'active'),
    (u_noholder, u_noholder::text || '@example.invalid', 'admin',    'active'),
    (u_delegate, u_delegate::text || '@example.invalid', 'admin',    'active')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, account_status = EXCLUDED.account_status;
  -- u_noprofile deliberately gets no auth row and no profile row; its
  -- request was written at the top of this file under replica mode
  -- (see there). Prove both halves here, so B4 cannot pass vacuously:
  -- no profile row, and the fixture request present and pending.
  SELECT count(*) INTO n FROM public.users WHERE id = u_noprofile;
  ASSERT n = 0, 'B: the no-profile fixture has a profile row';
  ASSERT EXISTS (SELECT 1 FROM public.topup_requests
                  WHERE id = req_noprof AND account_id = u_noprofile AND status = 'pending'),
    'B: the no-profile fixture request is missing - B4 would prove nothing';

  -- Delegate plumbing, the 687 shape: a region-less request scopes to
  -- the earliest root, so the grant and the assignment sit there.
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  ASSERT v_root IS NOT NULL, 'B: no root region for the delegate fixture';
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (u_noholder, u_owner, true),
    (u_delegate, u_owner, true);
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (u_delegate, v_root, 'descendants', u_owner);
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
    (u_delegate, 'FINANCIAL_TOPUP_APPROVE', v_root, u_owner);
  -- u_noholder holds no codes.

  INSERT INTO public.topup_requests(id, account_id, region_id, amount, currency, status, payment_method, transfer_reference) VALUES
    (req_cust,   u_customer, NULL, 40, 'EGP', 'pending',  'vodafone_cash', 't1394-c1'),
    (req_cust2,  u_customer, NULL, 41, 'EGP', 'pending',  'vodafone_cash', 't1394-c2'),
    (req_cust3,  u_customer, NULL, 42, 'EGP', 'pending',  'vodafone_cash', 't1394-c3'),
    (req_cust4,  u_customer, NULL, 43, 'EGP', 'pending',  'vodafone_cash', 't1394-c4'),
    (req_rej,    u_customer, NULL, 44, 'EGP', 'rejected', 'vodafone_cash', 't1394-c5'),
    (req_merch,  u_merchant, NULL, 55, 'EGP', 'pending',  'vodafone_cash', 't1394-m1'),
    (req_merch2, u_merchant, NULL, 75, 'EGP', 'pending',  'vodafone_cash', 't1394-m2'),
    (req_drv,    u_driver,   NULL, 65, 'EGP', 'pending',  'vodafone_cash', 't1394-d1'),
    (req_self,   u_owner,    NULL, 10, 'EGP', 'pending',  'vodafone_cash', 't1394-s1');

  -- B1: the owner approving a customer request is refused, and nothing moves.
  PERFORM pg_temp.as_user(u_owner);
  j := public.approve_topup_request(req_cust);
  ASSERT j->>'ok' = 'false' AND j->>'code' = 'TOPUP_DISABLED',
    format('B1: customer approval returned %s instead of TOPUP_DISABLED', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_cust) = 'pending',
    'B1: the refused customer request changed state';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_cust;
  ASSERT n = 0, format('B1: the refused approval wrote %s wallet credit(s)', n);
  SELECT count(*) INTO n FROM public.regional_collections WHERE topup_request_id = req_cust;
  ASSERT n = 0, 'B1: the refused approval wrote a collection row';
  SELECT coalesce((SELECT balance FROM public.wallets WHERE user_id = u_customer), 0) INTO v_bal;
  ASSERT v_bal = 0, format('B1: the customer wallet holds %s after a refused approval', v_bal);
  RAISE NOTICE 'B1: customer approval refused with TOPUP_DISABLED, request pending, no credit';

  -- B2: the merchant request approves and credits exactly once.
  j := public.approve_topup_request(req_merch);
  ASSERT j->>'ok' = 'true' AND j->>'code' = 'OK',
    format('B2: merchant approval failed: %s', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_merch) = 'approved',
    'B2: merchant request not approved';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_merch AND type = 'credit';
  ASSERT n = 1, format('B2: merchant approval wrote %s credit(s), expected exactly 1', n);
  SELECT count(*) INTO n FROM public.regional_collections WHERE topup_request_id = req_merch;
  ASSERT n = 1, 'B2: merchant approval wrote no collection row';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = u_merchant;
  ASSERT v_bal = 55, format('B2: merchant wallet should be 55, got %s', v_bal);

  -- B3: the driver request approves and credits exactly once.
  j := public.approve_topup_request(req_drv);
  ASSERT j->>'ok' = 'true' AND j->>'code' = 'OK',
    format('B3: driver approval failed: %s', j::text);
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_drv AND type = 'credit';
  ASSERT n = 1, format('B3: driver approval wrote %s credit(s), expected exactly 1', n);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = u_driver;
  ASSERT v_bal = 65, format('B3: driver wallet should be 65, got %s', v_bal);
  RAISE NOTICE 'B2-B3: merchant and driver approvals credit exactly once';

  -- B4: no profile row - refused the same way (fail closed).
  j := public.approve_topup_request(req_noprof);
  ASSERT j->>'ok' = 'false' AND j->>'code' = 'TOPUP_DISABLED',
    format('B4: no-profile approval returned %s instead of TOPUP_DISABLED', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_noprof) = 'pending',
    'B4: the refused no-profile request changed state';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_noprof;
  ASSERT n = 0, 'B4: the refused no-profile approval wrote a credit';

  -- B5: self-approval is still blocked, ahead of the guard.
  j := public.approve_topup_request(req_self);
  ASSERT j->>'code' = 'SELF_APPROVAL',
    format('B5: owner self-approval returned %s instead of SELF_APPROVAL', j::text);

  -- B6: a non-pending customer request still answers ALREADY_PROCESSED.
  j := public.approve_topup_request(req_rej);
  ASSERT j->>'code' = 'ALREADY_PROCESSED',
    format('B6: rejected customer request returned %s instead of ALREADY_PROCESSED', j::text);

  -- B7: a caller with no financial code learns nothing about the role.
  PERFORM pg_temp.as_user(u_noholder);
  j := public.approve_topup_request(req_cust2);
  ASSERT j->>'code' = 'FORBIDDEN_OWNER_ONLY',
    format('B7: non-holder on a customer request returned %s instead of FORBIDDEN_OWNER_ONLY', j::text);

  -- B8: the delegate is refused on the customer request, approves the merchant one.
  PERFORM pg_temp.as_user(u_delegate);
  j := public.approve_topup_request(req_cust3);
  ASSERT j->>'ok' = 'false' AND j->>'code' = 'TOPUP_DISABLED',
    format('B8: delegate customer approval returned %s instead of TOPUP_DISABLED', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_cust3) = 'pending',
    'B8: the delegate-refused customer request changed state';
  j := public.approve_topup_request(req_merch2);
  ASSERT j->>'ok' = 'true' AND j->>'code' = 'OK',
    format('B8: delegate merchant approval failed: %s', j::text);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = u_merchant;
  ASSERT v_bal = 130, format('B8: merchant wallet should be 130 after the delegate credit, got %s', v_bal);
  RAISE NOTICE 'B4-B8: no-profile refused, priorities and delegation intact';

  -- B9: rejecting a customer request still works - the cleanup path.
  PERFORM pg_temp.as_user(u_owner);
  j := public.reject_topup_request(req_cust4, 't1394 test');
  ASSERT j->>'ok' = 'true' AND j->>'code' = 'OK',
    format('B9: customer reject failed: %s', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_cust4) = 'rejected',
    'B9: customer request not rejected';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_cust4;
  ASSERT n = 0, 'B9: the reject wrote a credit';

  -- B10: re-approving an approved request still answers ALREADY_PROCESSED.
  j := public.approve_topup_request(req_merch);
  ASSERT j->>'code' = 'ALREADY_PROCESSED',
    format('B10: re-approval returned %s instead of ALREADY_PROCESSED', j::text);
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_merch AND type = 'credit';
  ASSERT n = 1, format('B10: re-approval wrote a second credit (%s total)', n);
  RAISE NOTICE 'B9-B10: reject cleanup works, approval idempotency kept';
END
$b$;

-- C: the red world, rebuilt by hand -------------------------------------------
DO $c$
DECLARE
  u_owner    uuid := gen_random_uuid();
  u_customer uuid := gen_random_uuid();
  req_red    uuid := gen_random_uuid();
  req_green  uuid := gen_random_uuid();
  v_oid oid := to_regprocedure('public.approve_topup_request(uuid)');
  v_src text;
  v_def text;
  j jsonb;
  n int;
  v_decl_old text := $a$  v_coll_id  uuid;
$a$;
  v_decl_new text := $a$  v_coll_id  uuid;
  v_req_role text;
$a$;
  v_anchor_old text := $a$  END IF;

  -- Atomic credit: lock the wallet row, compute, write, ledger.
$a$;
  v_anchor_new text := $a$  END IF;

  -- 1394: customer top-up is closed (1380) while no screen can spend a
  -- balance, and the closure reads from this door too: a customer request
  -- that reached pending by any path must not be approved into a wallet
  -- nothing can spend. The requester's role is read from public.users.role
  -- (users.id = r.account_id, the same read 1380 makes on the caller):
  -- 'customer', or no profile row at all, refuses with TOPUP_DISABLED -
  -- fail closed - before any wallet is touched and without changing the
  -- request's state, so the admin cleanup path (reject_topup_request)
  -- stays open. Placed after the caller, region-scope, status,
  -- self-approval and already-credited refusals, so every refusal that
  -- exists today answers exactly as today, the role answer reaches only
  -- a caller already entitled to act on this request, and the guard
  -- intercepts only the paths that would otherwise move money. Merchant,
  -- driver, provider, delivery and owner requests pass untouched. Lift
  -- with 1380's guard in the same flip change.
  SELECT u.role INTO v_req_role FROM public.users u WHERE u.id = r.account_id;
  IF v_req_role IS NULL OR v_req_role = 'customer' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'TOPUP_DISABLED');
  END IF;

  -- Atomic credit: lock the wallet row, compute, write, ledger.
$a$;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (u_owner,    u_owner::text    || '@example.invalid'),
    (u_customer, u_customer::text || '@example.invalid');
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (u_owner,    u_owner::text    || '@example.invalid', 'owner',    'active'),
    (u_customer, u_customer::text || '@example.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, account_status = EXCLUDED.account_status;
  INSERT INTO public.topup_requests(id, account_id, region_id, amount, currency, status, payment_method, transfer_reference) VALUES
    (req_red,   u_customer, NULL, 45, 'EGP', 'pending', 'vodafone_cash', 't1394-r1'),
    (req_green, u_customer, NULL, 46, 'EGP', 'pending', 'vodafone_cash', 't1394-g1');

  -- Take the splices back out: the pre-1394 world.
  v_def := pg_get_functiondef(v_oid);
  ASSERT (length(v_def) - length(replace(v_def, v_decl_new, ''))) / length(v_decl_new) = 1,
    'C: the guard DECLARE anchor is not present exactly once - the red world cannot be rebuilt';
  ASSERT (length(v_def) - length(replace(v_def, v_anchor_new, ''))) / length(v_anchor_new) = 1,
    'C: the guard anchor is not present exactly once - the red world cannot be rebuilt';
  EXECUTE replace(replace(v_def, v_decl_new, v_decl_old), v_anchor_new, v_anchor_old);
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT position('TOPUP_DISABLED' in v_src) = 0,
    'C: the rebuilt pre-image still carries the refusal - the red world is not red';
  ASSERT position('SELF_APPROVAL' in v_src) > 0
     AND position('_ensure_wallet' in v_src) > 0,
    'C: the rebuilt pre-image lost the approval path - the red world would prove nothing';

  -- RED: in the pre-image world the customer approval succeeds and credits.
  PERFORM pg_temp.as_user(u_owner);
  j := public.approve_topup_request(req_red);
  ASSERT j->>'ok' = 'true' AND j->>'code' = 'OK',
    format('C: pre-guard customer approval returned %s - the red world did not reproduce the hole', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_red) = 'approved',
    'C: pre-guard customer approval did not approve the request';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_red AND type = 'credit';
  ASSERT n = 1, format('C: pre-guard customer approval wrote %s credit(s), expected the hole to credit once', n);
  RAISE NOTICE 'C: RED - without the guard the customer approval credits the wallet';

  -- Put the splices back in: the guarded world, re-proven by pin.
  v_def := pg_get_functiondef(v_oid);
  EXECUTE replace(replace(v_def, v_decl_old, v_decl_new), v_anchor_old, v_anchor_new);
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  ASSERT position('TOPUP_DISABLED' in v_src) > 0
     AND position('TOPUP_DISABLED' in v_src) < position('_ensure_wallet' in v_src),
    'C: the restored body does not carry the refusal ahead of the credit';

  -- GREEN: the same approval is now refused and nothing moves.
  j := public.approve_topup_request(req_green);
  ASSERT j->>'ok' = 'false' AND j->>'code' = 'TOPUP_DISABLED',
    format('C: guarded customer approval returned %s instead of TOPUP_DISABLED', j::text);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req_green) = 'pending',
    'C: the guarded refusal changed the request state';
  SELECT count(*) INTO n FROM public.wallet_transactions
   WHERE reference_type = 'topup' AND reference_id = req_green;
  ASSERT n = 0, 'C: the guarded refusal wrote a credit';
  RAISE NOTICE 'C: GREEN - with the guard restored the customer approval is refused, no credit';
END
$c$;

-- D: the table door 1380 shut, re-asserted ------------------------------------
DO $d$
DECLARE
  v_bad text;
BEGIN
  SELECT string_agg(policyname || ' (' || cmd || ' to ' || array_to_string(roles, ',') || ')', '; ')
    INTO v_bad
    FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('INSERT', 'UPDATE', 'ALL')
     AND roles && ARRAY['authenticated', 'anon', 'public']::name[];
  ASSERT v_bad IS NULL,
    format('D: a direct write policy is open on topup_requests: %s', v_bad);
  ASSERT NOT has_table_privilege('authenticated', 'public.topup_requests', 'INSERT'),
    'D: authenticated holds INSERT on topup_requests';
  ASSERT NOT has_table_privilege('anon', 'public.topup_requests', 'INSERT'),
    'D: anon holds INSERT on topup_requests';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
                      WHERE c.oid = 'public.topup_requests'::regclass
                        AND a.grantee = 0 AND a.privilege_type = 'INSERT'),
    'D: PUBLIC holds INSERT on topup_requests';
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.topup_requests'::regclass),
    'D: row-level security is off on topup_requests';
  ASSERT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'topup_requests'
                    AND policyname = 'topup_admin_region_select' AND cmd = 'SELECT'),
    'D: the admin SELECT policy topup_admin_region_select is gone';
  RAISE NOTICE 'D: no direct-write policy or INSERT privilege remains; RLS on; admin reads untouched';
END
$d$;

ROLLBACK;
