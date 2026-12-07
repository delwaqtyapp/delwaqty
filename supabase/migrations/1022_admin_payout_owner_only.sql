-- 1022: merchant cash withdrawal approval is the owner's alone.
--
-- The owner's decision (2026-12-07): approving or rejecting a merchant payout
-- is OWNER ONLY. Not an admin, not staff, not a second role, not "someone with
-- the right permission". This file changes exactly one thing in each of the
-- four payout RPCs: the predicate that decides who may call it.
--
-- WHY THIS IS A PREDICATE PATCH AND NOT A REDEFINITION
-- The first draft re-emitted the four functions whole, using a retained
-- comment as proof that it was looking at the right pre-image. Review found
-- the cost: a whole-body re-emit from a stale copy silently drops every later
-- migration's work. Concretely it dropped 971's region_authority_id and
-- authority_level recording, and 971's LEDGER_NOT_RECONCILED checks in
-- admin_mark_payout_paid and admin_reverse_payout. That would have let an owner
-- mark a payout paid and notify the merchant while posting no approval debit at
-- all, or credit a reversal against a debit that was never written.
--
-- So each function is patched in place, on the one line that decides who may
-- act, and the patch refuses to run unless the pre-image is exactly what 610
-- installed and the 971 additions are present. Nothing else in the body is
-- rewritten, so nothing else can be lost.
--
-- The rule, for the reader who arrives later:
--   * Owner only. `_is_owner_uid` is the gate, not `_is_country_admin_uid` and
--     not a permission code. Delegation cannot reach these four RPCs.
--   * SELF_REVIEW_NOT_ALLOWED stays in admin_review_payout. It is unreachable
--     while approval is owner-only (the owner cannot be the merchant's owner
--     user), and it stays because the moment approval widens again the check
--     must already be there rather than be remembered.
--   * The FINANCIAL_SETTLEMENT_APPROVE check stays in all four. The owner
--     passes has_permission, so it never blocks the owner; it stays because it
--     is the server's own statement of what the action requires, and the panel
--     gates the same code on its routes.
--   * Requests already pending when delegated review went away stay pending:
--     nobody but the owner can approve, reject or clean them up. The owner
--     clears the queue, and PENDING_EXISTS keeps blocking a new request for a
--     merchant until then. That is the intended consequence of owner-only, not
--     an oversight.
--
-- DEPLOYING AND REVERTING
-- The database rule and the panel are two halves of one decision, so they move
-- together, and a revert is not finished until both have moved.
--   * Deploy: apply this migration, then ship the panel build that marks the
--     payout routes ownerOnly and the withdrawal route
--     FINANCIAL_SETTLEMENT_APPROVE. A database that is owner-only under a panel
--     that still offers the buttons is a screen full of refusals.
--   * Revert: run supabase/rollback/1022_admin_payout_owner_only_rollback.sql
--     FIRST, then ship the prior panel build. Reverting only the SQL leaves the
--     panel hiding the queue from the admins who can use it again; reverting
--     only the panel leaves the database refusing them. 971's rollback refuses
--     to run while this gate is installed, so the order is enforced rather than
--     remembered.
--   * A transfer already sent to the bank but not yet recorded when this lands:
--     nothing is lost. The row is 'approved', and 971 requires its approve-time
--     debit to exist, so the merchant's balance already reflects the money
--     leaving and the row does not claim to be paid. The transfer's own record
--     is the bank statement. What changes is who may record it - the owner, not
--     the admin who sent it - and the owner can record it before or after a
--     revert.
--
-- Apply order: none. This file reads the live bodies of 610 + 971 and fails
-- loudly if either is missing.
-- Rollback: supabase/rollback/1022_admin_payout_owner_only_rollback.sql
-- pgTAP: supabase/tests/1022_admin_payout_owner_only_test.sql

DO $m1022_owner_only$
DECLARE
  v_fns text[] := ARRAY[
    'public.admin_review_payout(uuid,boolean,text)',
    'public.admin_list_payout_requests(text,integer)',
    'public.admin_mark_payout_paid(uuid,text)',
    'public.admin_reverse_payout(uuid,text)'
  ];
  v_fn text;
  v_oid oid;
  v_def text;
  v_cnt integer;
  v_old text := E'  IF auth.uid() IS NULL OR NOT public._is_country_admin_uid(auth.uid()) THEN';
  v_new text := E'  -- 1022: owner only. Delegation cannot reach a payout.\n  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN';
BEGIN
  FOREACH v_fn IN ARRAY v_fns LOOP
    v_oid := to_regprocedure(v_fn);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION '1022: % is missing; 610 must be applied first', v_fn;
    END IF;
    v_def := pg_get_functiondef(v_oid);

    IF position('-- 1022: owner only' in v_def) > 0 THEN
      RAISE NOTICE '1022: % already patched', v_fn;
      CONTINUE;
    END IF;

    -- The pre-image must be 610's predicate, exactly once. Anything else means
    -- a later migration moved the decision and this file no longer knows where
    -- it is, so it stops instead of guessing.
    v_cnt := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_cnt <> 1 THEN
      RAISE EXCEPTION '1022: the admin gate in % matched % times, expected exactly 1 (md5(prosrc)=%)',
        v_fn, v_cnt, md5(v_def);
    END IF;

    EXECUTE replace(v_def, v_old, v_new);

    -- Verify the write landed and that the gate really is the owner's now.
    v_def := pg_get_functiondef(v_oid);
    IF position('-- 1022: owner only' in v_def) = 0
       OR position('NOT public._is_owner_uid(auth.uid()) THEN' in v_def) = 0 THEN
      RAISE EXCEPTION '1022: patch did not land on %', v_fn;
    END IF;
    IF position('_is_country_admin_uid(auth.uid()) THEN' in v_def) > 0 THEN
      RAISE EXCEPTION '1022: % still gates on _is_country_admin_uid', v_fn;
    END IF;
    RAISE NOTICE '1022: % is owner-only', v_fn;
  END LOOP;

  -- The 971 additions this file must not have disturbed. These are the reason
  -- the patch is one line instead of a redefinition.
  IF position('region_authority_id' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1022: admin_review_payout lost 971''s approval-region recording';
  END IF;
  IF position('region_authority_id' in pg_get_functiondef('public.admin_mark_payout_paid(uuid,text)'::regprocedure)) = 0
     OR position('LEDGER_NOT_RECONCILED' in pg_get_functiondef('public.admin_mark_payout_paid(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1022: admin_mark_payout_paid lost 971''s approval-region read or its ledger reconciliation';
  END IF;
  IF position('region_authority_id' in pg_get_functiondef('public.admin_reverse_payout(uuid,text)'::regprocedure)) = 0
     OR position('LEDGER_NOT_RECONCILED' in pg_get_functiondef('public.admin_reverse_payout(uuid,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1022: admin_reverse_payout lost 971''s approval-region read or its ledger reconciliation';
  END IF;
  IF position('SELF_REVIEW_NOT_ALLOWED' in pg_get_functiondef('public.admin_review_payout(uuid,boolean,text)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1022: admin_review_payout lost SELF_REVIEW_NOT_ALLOWED';
  END IF;
  IF position('FINANCIAL_SETTLEMENT_APPROVE' in pg_get_functiondef('public.admin_list_payout_requests(text,integer)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1022: admin_list_payout_requests lost its permission check';
  END IF;
END $m1022_owner_only$;
