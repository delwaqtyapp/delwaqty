-- 734: a double-confirm no longer passes silently (R4-M10).
--
-- The gap (verified live 2026-12-04): update_order_status answered
-- ok:true when asked to set the status the order already has, and the
-- merchant app confirmed/prepared/readied/delivered orders with a DIRECT
-- table update — the orders guard trigger only validates when the status
-- CHANGES, so a repeat confirm was a silent 204. The merchant tapped
-- confirm twice and saw success twice.
--
-- Fix (two halves, same PR):
--   a. The RPC's same-status branch now answers ok:false with
--      ALREADY_IN_STATUS instead of ok:true. Surgical replace, 607/617
--      pattern (pg_get_functiondef + count-asserted replace + EXECUTE);
--      the anchor was verified byte-for-byte against the live 503 text.
--   b. The app routes confirm/preparing/ready/delivering through the
--      RPC (it validates the transition chain, DRIVER_REQUIRED and
--      USE_ASSIGNED_DELIVERY_FLOW — the same rules the trigger enforces)
--      and the orders page tells the merchant the order is already in
--      that status instead of showing success.
-- 'delivered' and 'cancelled' keep their existing RPC branches
-- (merchant_complete_order / merchant_reject_order); update_order_status
-- itself refuses 'delivered' with USE_COMPLETION_FLOW. The trigger is
-- deliberately NOT hardened: it cannot distinguish "set to the same
-- status" from "untouched".
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Rollback: supabase/rollback/734_double_confirm_rollback.sql.

DO $do734$
DECLARE
  v_def text; v_new text; v_cnt int;
  v_pat text := $$  IF p_status=v_order.status THEN
    RETURN jsonb_build_object('ok',true,'code','OK','status',p_status);
  END IF;$$;
  v_rep text := $$  IF p_status=v_order.status THEN
    -- 734: a repeat confirm used to pass silently (ok:true); the merchant
    -- app now routes confirm/preparing/ready/delivering through this RPC,
    -- so the same-status call must say so instead of looking successful.
    RETURN jsonb_build_object('ok',false,'code','ALREADY_IN_STATUS','status',p_status);
  END IF;$$;
BEGIN
  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'update_order_status';
  IF v_def IS NULL THEN RAISE EXCEPTION '734: update_order_status not found'; END IF;
  v_cnt := (length(v_def) - length(replace(v_def, v_pat, ''))) / length(v_pat);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '734: update_order_status same-status branch changed, expected 1 got %', v_cnt;
  END IF;
  v_new := replace(v_def, v_pat, v_rep);
  EXECUTE v_new;
END $do734$;

NOTIFY pgrst, 'reload schema';
