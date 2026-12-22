-- 1394: approve_topup_request refuses a customer request - the approval
-- door of the closure 1380 put on the creation door. Number issued by the
-- acting DB keeper 2026-12-15 (#1933 comment 7724654283), above the 1393
-- high-water.
--
-- THE HOLE. 1380 closes customer top-up at creation: create_topup_request
-- refuses the customer role with TOPUP_DISABLED, and the direct-INSERT
-- door on topup_requests is shut. It does not touch requests already
-- pending, and approve_topup_request (410's body as delegated by 687)
-- checks the caller (owner, or FINANCIAL_TOPUP_APPROVE), the request's
-- region scope, the pending status and self-approval - never the
-- requester's role. A customer request that reaches pending by any path
-- (filed before 1380, restored, written by a future path that forgets
-- the creation guard) can therefore still be approved today, and the
-- approval credits real money into a customer wallet no screen can spend
-- at checkout (payment is cash) - the exact harm #1803 and 1380 exist to
-- stop, arriving through the second door. Measured 2026-12-15
-- (resume-0644): production holds zero pending requests of any role, so
-- this closes a category, not a queue - no pending cleanup is owed, and
-- the guard is built anyway because the door is structurally open.
--
-- THE FIX. One refusal, spliced into approve_topup_request after every
-- refusal that exists today - caller, region scope, status,
-- self-approval, already-credited - and before the wallet is touched:
-- the requester's role is read from public.users.role (users.id =
-- r.account_id, the same read 1380 makes on the caller), and 'customer'
-- or no profile row refuses with TOPUP_DISABLED, writing no wallet
-- credit, no collection row and no status change, so the admin cleanup
-- path (reject_topup_request, untouched by this file) stays open. The
-- placement is the argument: every refusal priority that exists today
-- answers byte-identically (a non-holder still gets FORBIDDEN_OWNER_ONLY
-- and learns nothing about the requester's role; an already-processed
-- request still answers ALREADY_PROCESSED), the role answer reaches only
-- a caller already entitled to act on this request, and the guard
-- intercepts only the paths that would otherwise move money. The code is
-- 1380's own TOPUP_DISABLED, not a new one: it is the same closure read
-- from the other door, and both guards lift in the one flip change that
-- enables wallet payment at checkout. Merchant, driver, provider,
-- delivery and owner requests pass untouched - their commission and
-- insurance funding is the wallet's purpose. The no-profile branch is
-- fail-closed symmetry with 1380: topup_requests.account_id references
-- users(id) ON DELETE CASCADE today, so a profile-less pending row
-- cannot currently exist; the branch covers a world where that FK is
-- absent or rebuilt, at no cost to any reachable path.
--
-- PIN, DUAL-SOURCED. The pre-image is pinned the way 1380 pins: stripped
-- length and md5 of prosrc with trailing newlines stripped. Production
-- measured 2026-12-15: approve_topup_request(uuid) stripped 3725 /
-- a61300a54af0ba73b8d5e50f67e92144, SECURITY DEFINER, search_path public,
-- pg_temp, EXECUTE for authenticated and not for anon. The master chain
-- reproduces that body byte-identically (410's body with 687's two
-- anchor patches applied), so the pin names one body in both worlds.
-- The installed body is pinned the same way: stripped 5017 /
-- d2c1942a6f10b3c1b4ba333c48b68626, and the migration proves inside
-- itself that removing the two splices from the installed body returns
-- the pre-image digest exactly - the rest of the body is the pinned
-- body, not a retyped copy of it. reject_topup_request (stripped 1890 /
-- e12f7cfb9f4cce701beccac2e8edb9e3; chain: 000 baseline + 687) and
-- create_topup_request (stripped 5433 /
-- 264320b83d43883e076994aa66985be1, 1380's composed body) are pinned in
-- the postcheck as untouched, with the table door 1380 shut re-asserted
-- beside them, because an approval guard certified while a direct write
-- door stands open would be a guard on one of two doors.
--
-- THE STATES. The pinned pre-image: the two splices land and the
-- post-image is verified. The post-image already present (a re-run):
-- certified, nothing written. Anything else - a drifted body, a missing
-- function, a changed EXECUTE posture, an anchor that moved: refused
-- loudly with the measured length and md5. A drifted money body is read
-- by a person, never spliced by a carrier that cannot name what drifted.
--
-- WHAT IT DOES NOT DO: it changes no signature, grant, SECURITY DEFINER
-- flag, search_path, policy or table privilege; it does not touch
-- reject_topup_request, create_topup_request, wallets or the ledger
-- tables; it approves, rejects and deletes nothing. The refusal returns
-- the same jsonb shape as every other guard in the function
-- ({ok:false, code:...}), so no client release is needed for the code
-- to mean something.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint). Rollback:
-- supabase/rollback/1394_approve_topup_request_customer_gate_rollback.sql
-- restores the pinned pre-image body and states that it reopens customer
-- approval. Depends on 410 (the body this file splices), 687 (the
-- delegation composition inside the pinned body) and 1380 (the closure
-- this file extends; its composed create body and shut table door are
-- re-asserted in the postcheck).

SET LOCAL lock_timeout = '10s';

-- ─── 1. the splice: pin the pre-image, install the guard, prove the rest ──
DO $guard1394$
DECLARE
  v_oid oid := to_regprocedure('public.approve_topup_request(uuid)');
  v_src text;
  v_def text;
  v_new text;
  v_back text;
  v_len int;
  v_md5 text;
  v_hits int;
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
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1394: approve_topup_request(uuid) is missing - nothing has been changed';
  END IF;
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
       WHERE n.nspname = 'public' AND p.proname = 'approve_topup_request') <> 1 THEN
    RAISE EXCEPTION '1394: approve_topup_request has more than one overload - re-pin before splicing any of them';
  END IF;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1394 approve pre-image: stripped length %, md5 %', v_len, v_md5;

  IF v_len = 5017 AND v_md5 = 'd2c1942a6f10b3c1b4ba333c48b68626' THEN
    RAISE NOTICE '1394: the customer-approval guard is already installed (5017 / d2c1942a). Certified; nothing written.';
    RETURN;
  END IF;
  IF v_len <> 3725 OR v_md5 <> 'a61300a54af0ba73b8d5e50f67e92144' THEN
    RAISE EXCEPTION '1394: approve_topup_request is not the body this carrier splices (live stripped length %, md5 %; the pinned pre-image is 3725 / a61300a54af0ba73b8d5e50f67e92144 - 410''s body as delegated by 687) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;

  -- The posture the splice preserves, refused on drift rather than
  -- silently carried into the new body.
  IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = v_oid) THEN
    RAISE EXCEPTION '1394: approve_topup_request is not SECURITY DEFINER - not the pinned posture; re-pin';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                  WHERE p.oid = v_oid AND c LIKE 'search_path=%') THEN
    RAISE EXCEPTION '1394: approve_topup_request lost its pinned search_path - re-pin';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1394: authenticated lost EXECUTE on approve_topup_request - not the pinned posture; re-pin';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1394: approve_topup_request is executable by anon - not the pinned posture; re-pin';
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_decl_old, ''))) / length(v_decl_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1394: the DECLARE anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_anchor_old, ''))) / length(v_anchor_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1394: the credit anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_decl_old, v_decl_new);
  v_new := replace(v_new, v_anchor_old, v_anchor_new);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1394: the splice changed nothing';
  END IF;
  EXECUTE v_new;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1394 approve post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 5017 OR v_md5 <> 'd2c1942a6f10b3c1b4ba333c48b68626' THEN
    RAISE EXCEPTION '1394: the installed body is stripped length %, md5 %, not 5017 / d2c1942a6f10b3c1b4ba333c48b68626 - the splice did not land as measured', v_len, v_md5;
  END IF;

  -- The removal proof: taking the two splices back out of the installed
  -- body must return the pinned pre-image digest exactly. Anything else
  -- means the rest of the body moved with the splice.
  v_back := replace(v_src, v_decl_new, v_decl_old);
  v_back := replace(v_back, v_anchor_new, v_anchor_old);
  IF length(rtrim(v_back, E'\n')) <> 3725
     OR md5(rtrim(v_back, E'\n')) <> 'a61300a54af0ba73b8d5e50f67e92144' THEN
    RAISE EXCEPTION '1394: removing the splices does not restore the pre-image (stripped length %, md5 %) - the splice moved more than the guard',
      length(rtrim(v_back, E'\n')), md5(rtrim(v_back, E'\n'));
  END IF;
  RAISE NOTICE '1394: guard installed; removing the splices restores the pinned pre-image exactly';
END
$guard1394$;

-- ─── 2. postcheck: the installed end state, read in both directions ───────
-- One direction is the guard: a customer request is refused before money
-- moves. The other is everything the guard must not have moved: the
-- refusals that existed, the credit path behind them, the reject and
-- create doors, and the table door 1380 shut. A postcheck reading only
-- the first direction would pass a body that refuses every approval.
DO $post1394$
DECLARE
  v_src text;
  v_n int;
BEGIN
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.approve_topup_request(uuid)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1394 postcheck: approve_topup_request is gone after the splice';
  END IF;
  IF length(rtrim(v_src, E'\n')) <> 5017
     OR md5(rtrim(v_src, E'\n')) <> 'd2c1942a6f10b3c1b4ba333c48b68626' THEN
    RAISE EXCEPTION '1394 postcheck: approve is stripped length %, md5 %, not the guarded body 5017 / d2c1942a6f10b3c1b4ba333c48b68626',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
  END IF;
  -- The guard reads the requester's role and refuses the customer branch.
  IF position('SELECT u.role INTO v_req_role FROM public.users u WHERE u.id = r.account_id' in v_src) = 0 THEN
    RAISE EXCEPTION '1394 postcheck: the requester-role read is not in the body';
  END IF;
  IF position('TOPUP_DISABLED' in v_src) = 0 THEN
    RAISE EXCEPTION '1394 postcheck: the customer refusal is not in the body';
  END IF;
  -- Placement: after the refusals that existed, before the credit.
  IF position('SELF_APPROVAL' in v_src) = 0
     OR position('SELF_APPROVAL' in v_src) > position('TOPUP_DISABLED' in v_src) THEN
    RAISE EXCEPTION '1394 postcheck: the guard does not sit after SELF_APPROVAL - refusal priorities moved';
  END IF;
  IF position('ALREADY_CREDITED' in v_src) = 0
     OR position('ALREADY_CREDITED' in v_src) > position('TOPUP_DISABLED' in v_src) THEN
    RAISE EXCEPTION '1394 postcheck: the guard does not sit after ALREADY_CREDITED - refusal priorities moved';
  END IF;
  IF position('TOPUP_DISABLED' in v_src) > position('_ensure_wallet' in v_src) THEN
    RAISE EXCEPTION '1394 postcheck: the guard sits after the wallet is touched - money could move first';
  END IF;
  -- The refusals and the credit path the guard stands in front of.
  IF position('FORBIDDEN_OWNER_ONLY' in v_src) = 0
     OR position('FINANCIAL_TOPUP_APPROVE' in v_src) = 0
     OR position('_ops_scope_region' in v_src) = 0
     OR position('ALREADY_PROCESSED' in v_src) = 0
     OR position('NOT_FOUND' in v_src) = 0 THEN
    RAISE EXCEPTION '1394 postcheck: a pre-existing refusal is gone from the body';
  END IF;
  IF position('regional_collections' in v_src) = 0
     OR position('wallet_transactions' in v_src) = 0
     OR position('TOPUP_APPROVED' in v_src) = 0 THEN
    RAISE EXCEPTION '1394 postcheck: the credit path is gone from the body - the guard must refuse customers, not approvals';
  END IF;
  -- Posture preserved.
  IF NOT (SELECT p.prosecdef FROM pg_proc p
           WHERE p.oid = 'public.approve_topup_request(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '1394 postcheck: approve_topup_request lost SECURITY DEFINER';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_proc p, unnest(p.proconfig) c
                  WHERE p.oid = 'public.approve_topup_request(uuid)'::regprocedure
                    AND c LIKE 'search_path=%') THEN
    RAISE EXCEPTION '1394 postcheck: approve_topup_request lost its pinned search_path';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.approve_topup_request(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1394 postcheck: authenticated lost EXECUTE - this file changes no grant';
  END IF;
  IF has_function_privilege('anon', 'public.approve_topup_request(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '1394 postcheck: approve_topup_request is executable by anon';
  END IF;

  -- The reject door, untouched: the admin cleanup path for a refused
  -- customer request is this function, so its digest is pinned here.
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.reject_topup_request(uuid,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1394 postcheck: reject_topup_request is missing - the cleanup path is gone';
  END IF;
  IF length(rtrim(v_src, E'\n')) <> 1890
     OR md5(rtrim(v_src, E'\n')) <> 'e12f7cfb9f4cce701beccac2e8edb9e3' THEN
    RAISE EXCEPTION '1394 postcheck: reject is stripped length %, md5 %, not the untouched body 1890 / e12f7cfb9f4cce701beccac2e8edb9e3',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
  END IF;
  IF position('TOPUP_DISABLED' in v_src) > 0 THEN
    RAISE EXCEPTION '1394 postcheck: the customer refusal leaked into reject - a customer request must stay rejectable';
  END IF;

  -- The create door, untouched: 1380's composed body still refuses the
  -- customer at creation, so this guard is the second door of one closure.
  SELECT p.prosrc INTO v_src FROM pg_proc p
   WHERE p.oid = 'public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure;
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1394 postcheck: create_topup_request is missing';
  END IF;
  IF length(rtrim(v_src, E'\n')) <> 5433
     OR md5(rtrim(v_src, E'\n')) <> '264320b83d43883e076994aa66985be1' THEN
    RAISE EXCEPTION '1394 postcheck: create is stripped length %, md5 %, not 1380''s composed body 5433 / 264320b83d43883e076994aa66985be1',
      length(rtrim(v_src, E'\n')), md5(rtrim(v_src, E'\n'));
  END IF;

  -- The table door 1380 shut, re-asserted: no permissive write policy for
  -- a client role (the operative door - RLS default-denies a write with
  -- no policy even where a table privilege survives), no INSERT
  -- privilege for authenticated, anon or PUBLIC, RLS on, admin reads
  -- untouched.
  SELECT count(*) INTO v_n FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'topup_requests'
     AND permissive = 'PERMISSIVE'
     AND cmd IN ('INSERT', 'UPDATE', 'ALL')
     AND roles && ARRAY['authenticated', 'anon', 'public']::name[];
  IF v_n <> 0 THEN
    RAISE EXCEPTION '1394 postcheck: % permissive write policy(ies) for authenticated/anon/public on topup_requests - a direct door survives beside the guard', v_n;
  END IF;
  IF has_table_privilege('authenticated', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '1394 postcheck: authenticated holds INSERT on topup_requests - 1380''s door reopened';
  END IF;
  IF has_table_privilege('anon', 'public.topup_requests', 'INSERT') THEN
    RAISE EXCEPTION '1394 postcheck: anon holds INSERT on topup_requests';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class c, aclexplode(c.relacl) a
              WHERE c.oid = 'public.topup_requests'::regclass
                AND a.grantee = 0 AND a.privilege_type = 'INSERT') THEN
    RAISE EXCEPTION '1394 postcheck: PUBLIC holds INSERT on topup_requests';
  END IF;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.topup_requests'::regclass) THEN
    RAISE EXCEPTION '1394 postcheck: row-level security is off on topup_requests';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'topup_requests'
                    AND policyname = 'topup_admin_region_select' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '1394 postcheck: the admin SELECT policy topup_admin_region_select is gone - this file changes no read';
  END IF;
  RAISE NOTICE '1394: a customer top-up request is refused at approval with TOPUP_DISABLED before any wallet moves; payer approvals, the reject cleanup path and 1380''s creation closure stand untouched';
END
$post1394$;

NOTIFY pgrst, 'reload schema';
