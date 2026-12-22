-- Rollback for 1394: the customer-approval guard comes back out, and the
-- pinned pre-image body returns verbatim.
--
-- 1394 spliced one refusal into approve_topup_request (the requester's
-- role read, refusing 'customer' or no profile row with TOPUP_DISABLED
-- before any wallet moves). This rollback reverses the two splices by
-- the same anchors in the other direction, pinned on both ends: it runs
-- only on the guarded body 1394 installed (stripped 5017 /
-- d2c1942a6f10b3c1b4ba333c48b68626) and refuses - with the measured
-- digest - on anything else, including the pre-image itself, because a
-- rollback that "restores" a body already restored is a second splice
-- wearing the wrong name. After the reversal it proves the restored
-- body is the pinned pre-image (stripped 3725 /
-- a61300a54af0ba73b8d5e50f67e92144 - 410's body as delegated by 687)
-- exactly, not a retyped approximation of it.
--
-- WHAT THIS GIVES BACK, stated rather than buried. After this rollback a
-- customer top-up request that reaches pending can again be approved,
-- and the approval credits a customer wallet no screen can spend at
-- checkout - the hole 1394 closed, reopened by definition. 1380's
-- creation closure is not this file's to undo and stays in place, so no
-- new customer request can be created through the RPC or the table;
-- what returns is approvability of any customer row that reaches
-- pending by another path. No narrower undo exists: the guard is one
-- refusal, and removing it is the rollback. Requests, wallets and
-- ledger rows are untouched in both directions - neither file approves,
-- rejects or deletes customer data to undo a guard.
--
-- Idempotent only in refusal: a second run finds the pre-image digest
-- and refuses by name. No top-level BEGIN/COMMIT. Run as the migration
-- owner (postgres).

SET LOCAL lock_timeout = '10s';

DO $rollback1394$
DECLARE
  v_oid oid := to_regprocedure('public.approve_topup_request(uuid)');
  v_src text;
  v_def text;
  v_new text;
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
    RAISE EXCEPTION '1394 rollback: approve_topup_request(uuid) is missing - nothing has been changed';
  END IF;
  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1394 rollback pre-image: stripped length %, md5 %', v_len, v_md5;

  IF v_len = 3725 AND v_md5 = 'a61300a54af0ba73b8d5e50f67e92144' THEN
    RAISE EXCEPTION '1394 rollback: the body is already the pre-image (3725 / a61300a5) - the guard is not installed, so there is nothing to roll back';
  END IF;
  IF v_len <> 5017 OR v_md5 <> 'd2c1942a6f10b3c1b4ba333c48b68626' THEN
    RAISE EXCEPTION '1394 rollback: approve_topup_request is not the guarded body this rollback reverses (live stripped length %, md5 %; the guarded body is 5017 / d2c1942a6f10b3c1b4ba333c48b68626) - re-pin after reading the difference. Nothing has been changed', v_len, v_md5;
  END IF;

  v_def := pg_get_functiondef(v_oid);
  v_hits := (length(v_def) - length(replace(v_def, v_decl_new, ''))) / length(v_decl_new);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1394 rollback: the guard DECLARE anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_anchor_new, ''))) / length(v_anchor_new);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1394 rollback: the guard anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_decl_new, v_decl_old);
  v_new := replace(v_new, v_anchor_new, v_anchor_old);
  IF v_new = v_def THEN
    RAISE EXCEPTION '1394 rollback: the reversal changed nothing';
  END IF;
  EXECUTE v_new;

  SELECT p.prosrc INTO v_src FROM pg_proc p WHERE p.oid = v_oid;
  v_len := length(rtrim(v_src, E'\n'));
  v_md5 := md5(rtrim(v_src, E'\n'));
  RAISE NOTICE '1394 rollback post-image: stripped length %, md5 %', v_len, v_md5;
  IF v_len <> 3725 OR v_md5 <> 'a61300a54af0ba73b8d5e50f67e92144' THEN
    RAISE EXCEPTION '1394 rollback: the restored body is stripped length %, md5 %, not the pinned pre-image 3725 / a61300a54af0ba73b8d5e50f67e92144', v_len, v_md5;
  END IF;
  IF position('TOPUP_DISABLED' in v_src) > 0 THEN
    RAISE EXCEPTION '1394 rollback: the restored body still carries the customer refusal';
  END IF;
  IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = v_oid) THEN
    RAISE EXCEPTION '1394 rollback: approve_topup_request lost SECURITY DEFINER';
  END IF;
  IF NOT has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1394 rollback: authenticated lost EXECUTE - this file changes no grant';
  END IF;
  RAISE NOTICE '1394 rollback: the pinned pre-image body is restored verbatim; customer approval is open again (1380''s creation closure still stands)';
END
$rollback1394$;

NOTIFY pgrst, 'reload schema';
