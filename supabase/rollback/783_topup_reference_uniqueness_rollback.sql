-- Rollback for 783: one bank transfer can fund a top-up twice again, and a short
-- wallet at checkout raises instead of returning a code.
--
-- WARNING - read before running. This reopens the defect 783 fixes: two pending
-- requests carrying one transfer_reference can both be approved, and the wallet
-- is credited twice for one deposit. It also puts create_order back to raising
-- SQLSTATE P0001 with INSUFFICIENT_WALLET_BALANCE, so an app built against the
-- returned code must go back to catching the error.
--
-- One part is kept on purpose: the wallet_transactions rows these paths write
-- still stamp user_id. That column already existed; 783 only started filling it.
-- Leaving it filled cannot refuse money and cannot change a caller's contract,
-- and clearing it again would take away data the admin views, analytics and
-- reconciliation read. If it must be removed, that is a separate deliberate
-- change, not a side effect of this rollback.
--
-- Reverses: the duplicate-reference checks in create_topup_request and
-- approve_topup_request, the pending-reference unique index, and the
-- create_order wrapper split.
--
-- It does NOT reopen the pending duplicates the migration rejected. Those rows
-- stay 'rejected' with the reason 783 wrote on them: putting a second pending
-- row for one transfer back would re-create the double credit this migration
-- exists to stop, and a rejected request has already been answered.
-- No top-level BEGIN/COMMIT.

-- ─── 1. the checks go ─────────────────────────────────────────────────────
DO $rb_submit$
DECLARE
  v_def text;
  v_r constant text := $q$  -- 783: one transfer reference is one deposit. Refused while any
  -- pending or approved request already carries it, so a retried submission
  -- cannot become a second approval. The partial unique index above is the
  -- race backstop; this check is what gives the caller a code instead of a
  -- raw 23505, and what catches an approved request too.
  IF p_transfer_reference IS NOT NULL AND btrim(p_transfer_reference) <> '' THEN
    -- Serialise submissions that share a reference, so two of them cannot both
    -- pass the lookup below and make the unique index raise a raw 23505 instead
    -- of the code the app knows. Same key as the approval path.
    PERFORM pg_advisory_xact_lock(hashtextextended(upper(btrim(p_transfer_reference)), 783));
    IF EXISTS (SELECT 1 FROM public.topup_requests tr
                WHERE tr.payment_method = p_payment_method
                  AND upper(btrim(tr.transfer_reference)) = upper(btrim(p_transfer_reference))
                  AND tr.status IN ('pending','approved')) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_TRANSFER_REFERENCE');
    END IF;
  END IF;

  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = v_uid LIMIT 1;$q$;
  v_a constant text := $q$  SELECT region_id INTO v_region FROM public.user_region_preferences
   WHERE user_id = v_uid LIMIT 1;$q$;
BEGIN
  v_def := pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure);
  IF position('DUPLICATE_TRANSFER_REFERENCE' in v_def) = 0 THEN
    RAISE NOTICE '783 rollback: create_topup_request does not carry the 783 check';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
      RAISE EXCEPTION '783 rollback aborted: the create_topup_request anchor is not present exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_r, v_a);
  END IF;
END
$rb_submit$;

DO $rb_approve$
DECLARE
  v_def text;
  v_r constant text := $q$  -- 783: the same transfer cannot fund a second request. r is locked
  -- FOR UPDATE above, so two approvals of two requests carrying one reference
  -- serialise here and the second one stops before any money moves.
  IF r.transfer_reference IS NOT NULL AND btrim(r.transfer_reference) <> '' THEN
    -- Two approvals of two DIFFERENT requests carrying one reference lock two
    -- different request rows, so locking r alone does not serialise them: both
    -- can pass the check below and credit the wallet twice. A transaction-scoped
    -- advisory lock on the normalised reference does serialise them, and the
    -- second one then sees the first one's committed 'approved' row.
    PERFORM pg_advisory_xact_lock(hashtextextended(upper(btrim(r.transfer_reference)), 783));
    IF EXISTS (SELECT 1 FROM public.topup_requests o
                WHERE o.id <> r.id
                  AND o.payment_method = r.payment_method
                  AND upper(btrim(o.transfer_reference)) = upper(btrim(r.transfer_reference))
                  AND o.status = 'approved') THEN
      RETURN jsonb_build_object('ok', false, 'code', 'DUPLICATE_TRANSFER_REFERENCE');
    END IF;
  END IF;

  -- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
  v_a constant text := $q$  -- Atomic credit: lock the wallet row, compute, write, ledger.$q$;
BEGIN
  v_def := pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure);
  IF position('DUPLICATE_TRANSFER_REFERENCE' in v_def) = 0 THEN
    RAISE NOTICE '783 rollback: approve_topup_request does not carry the 783 check';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
      RAISE EXCEPTION '783 rollback aborted: the approve_topup_request anchor is not present exactly once (body drifted)';
    END IF;
    EXECUTE replace(v_def, v_r, v_a);
  END IF;
END
$rb_approve$;

-- ─── 2. the race backstop ─────────────────────────────────────────────────
DROP INDEX IF EXISTS public.topup_requests_pending_reference_uidx;

-- ─── 3. create_order goes back to being one function ──────────────────────
DO $rb_order$
BEGIN
  IF to_regprocedure('public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NULL THEN
    RAISE NOTICE '783 rollback: create_order was never split';
    RETURN;
  END IF;
  DROP FUNCTION IF EXISTS public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid);
  ALTER FUNCTION public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)
    RENAME TO create_order;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)
    TO authenticated;
END
$rb_order$;

-- ─── 4. final state ───────────────────────────────────────────────────────
DO $rb_final$
BEGIN
  IF to_regclass('public.topup_requests_pending_reference_uidx') IS NOT NULL THEN
    RAISE EXCEPTION '783 rollback postcheck: the pending-reference unique index survived';
  END IF;
  IF position('DUPLICATE_TRANSFER_REFERENCE' in
              pg_get_functiondef('public.create_topup_request(numeric,text,text,text,text,text)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '783 rollback postcheck: create_topup_request still refuses a duplicate reference';
  END IF;
  IF position('DUPLICATE_TRANSFER_REFERENCE' in
              pg_get_functiondef('public.approve_topup_request(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '783 rollback postcheck: approve_topup_request still refuses a duplicate reference';
  END IF;
  IF to_regprocedure('public._create_order_impl(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '783 rollback postcheck: _create_order_impl still exists';
  END IF;
  IF NOT has_function_privilege('authenticated',
       'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION '783 rollback postcheck: the API cannot call create_order';
  END IF;
END
$rb_final$;
