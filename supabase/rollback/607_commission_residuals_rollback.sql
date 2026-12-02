-- Rollback 607: commissions residuals (N5 backfill RPC, N6 real user id,
-- owner-only gate). No BEGIN/COMMIT (the runner wraps the file).
--
-- What this restores:
--   * N5: drops admin_backfill_missing_commissions(uuid[]).
--   * N6: get_member_ops_profile / get_my_financial_summary go back to the
--     2-arg get_commission_rate calls (per-account overrides ignored again,
--     as in the 361 / baseline bodies).
--   * Owner conflation: merchant_complete_order goes back to gating on
--     is_merchant_owner — BUT ONLY when 607 itself made that swap. When 600
--     landed first, its N1 fail-loud body already gates on
--     _is_merchant_owner_only (600 owns that call); the rollback detects
--     the 600 body (COMMISSION_RATE_MISSING) and leaves it alone, so a 607
--     rollback can never silently undo 600's N1.
-- What this deliberately does NOT restore (caveats):
--   * Backfilled rows are KEPT: platform_commissions rows written by
--     admin_backfill_missing_commissions() are legitimate commission
--     records computed from live rates; deleting them would corrupt
--     settlement accounting. The COMMISSION_BACKFILLED audit_log rows are
--     kept too (audit trail is immutable). To review what was backfilled,
--     list audit_log rows with action = 'COMMISSION_BACKFILLED'; any
--     reversal is a manual, reviewed finance decision, not part of this
--     rollback.
--   * Currency defaults/rows are LEFT at EGP: 607's currency section only
--     repeats 600 (five tables) and 606 (wallets + topup_requests). The
--     SAR defaults for the other four tables belong to the 600 rollback,
--     and wallets/topup_requests to the 606 rollback — restoring SAR here
--     would also break 606's CHECK (currency = 'EGP'). After this
--     rollback the six money-table defaults remain EGP.
--   * The 596 COMMISSION_MISSING flags are untouched: the backfill RPC
--     only ever read them, never cleared them.
-- Re-runnable: every step skips when already rolled back, and aborts when
-- the live body is neither the 607 body nor the known pre-607 body
-- (589 surgical pattern, same as 607 itself).

-- ── N5: drop the backfill RPC (its grants go away with it) ──────────────
DROP FUNCTION IF EXISTS public.admin_backfill_missing_commissions(uuid[]);

-- ── Owner conflation + N6: reverse the surgical rewrites ───────────────
DO $rb607$
DECLARE
  v_oid regprocedure;
  v_def text;
  v_new text;
  v_cnt int;
BEGIN
  -- merchant_complete_order: _is_merchant_owner_only -> is_merchant_owner
  -- (1 call). Skipped when the body is 600's N1 fail-loud body: that call
  -- belongs to 600, not 607.
  FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace
                  AND p.proname = 'merchant_complete_order' LOOP
    v_def := pg_get_functiondef(v_oid);
    IF position('COMMISSION_RATE_MISSING' IN v_def) > 0 THEN
      CONTINUE; -- 600's N1 body: the owner-only call belongs to 600
    END IF;
    v_cnt := (length(v_def) - length(replace(v_def, 'public._is_merchant_owner_only(', ''))) / length('public._is_merchant_owner_only(');
    IF v_cnt = 0 AND position('public.is_merchant_owner(' in v_def) > 0 THEN
      CONTINUE; -- already rolled back
    ELSIF v_cnt <> 1 THEN
      RAISE EXCEPTION '607 rollback: % has % _is_merchant_owner_only calls, expected 1', v_oid, v_cnt;
    END IF;
    v_new := replace(v_def, 'public._is_merchant_owner_only(', 'public.is_merchant_owner(');
    EXECUTE v_new;
  END LOOP;

  -- get_member_ops_profile: 3-arg rate calls -> 2-arg (2 calls)
  FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace
                  AND p.proname = 'get_member_ops_profile' LOOP
    v_def := pg_get_functiondef(v_oid);
    v_cnt := (length(v_def) - length(replace(v_def, 'public.get_commission_rate(u.user_type::text, NULL::text, p_member_id)', ''))) / length('public.get_commission_rate(u.user_type::text, NULL::text, p_member_id)');
    IF v_cnt = 0 AND position('public.get_commission_rate(u.user_type::text, NULL::text)' in v_def) > 0 THEN
      CONTINUE; -- already rolled back
    ELSIF v_cnt <> 2 THEN
      RAISE EXCEPTION '607 rollback: % has % patched rate calls, expected 2', v_oid, v_cnt;
    END IF;
    v_new := replace(v_def,
      'public.get_commission_rate(u.user_type::text, NULL::text, p_member_id)',
      'public.get_commission_rate(u.user_type::text, NULL::text)');
    EXECUTE v_new;
  END LOOP;

  -- get_my_financial_summary: 3-arg rate call -> 2-arg (1 call)
  FOR v_oid IN SELECT p.oid::regprocedure FROM pg_proc p
                WHERE p.pronamespace = 'public'::regnamespace
                  AND p.proname = 'get_my_financial_summary' LOOP
    v_def := pg_get_functiondef(v_oid);
    v_cnt := (length(v_def) - length(replace(v_def, 'public.get_commission_rate(v_ut::text, NULL::text, v_uid)', ''))) / length('public.get_commission_rate(v_ut::text, NULL::text, v_uid)');
    IF v_cnt = 0 AND position('public.get_commission_rate(v_ut::text, NULL::text)' in v_def) > 0 THEN
      CONTINUE; -- already rolled back
    ELSIF v_cnt <> 1 THEN
      RAISE EXCEPTION '607 rollback: % has % patched rate calls, expected 1', v_oid, v_cnt;
    END IF;
    v_new := replace(v_def,
      'public.get_commission_rate(v_ut::text, NULL::text, v_uid)',
      'public.get_commission_rate(v_ut::text, NULL::text)');
    EXECUTE v_new;
  END LOOP;
END $rb607$;
