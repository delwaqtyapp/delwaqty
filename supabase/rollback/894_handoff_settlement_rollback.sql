-- Rollback for 894. Restores confirm_handoff to the body 533 installed, byte for
-- byte, and removes the goods-obligation producer: the trigger
-- cash_handoff_after_goods_obligation and the function
-- _cash_handoff_from_goods_obligation.
--
-- Read this before running it. Rolling 894 back re-opens what 894 closed:
-- confirm_handoff goes back to taking the handoff row before the captain's
-- insurance pair, which is the order 904 and 913 exist to remove, and a cash
-- order's handoff row stops being produced from its goods obligation, so the
-- delivery path no longer writes it. Do not apply it to a database that is meant
-- to stay on 894.
--
-- The restored body is pinned. md5 of pg_get_functiondef after installing 533's
-- text into a database carrying 749 and 877 is
-- 9476a77f5cf4fbc9f8b9aa636b9fa2a2 (1657 bytes). The postcheck at the end asserts
-- that exact value, so "restored" is a measurement and not a claim.
--
-- It refuses rather than half-applying. The installed confirm_handoff must be
-- 894's own body, md5 7d7b3b5b7b000122901b0537069ffc91 (4006 bytes). If a later
-- file has patched that body - 904 splices into it - the guard raises and nothing
-- is dropped, because dropping the producer while a body still expects it leaves
-- the handoff path half-wired. Roll 904 back first.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction
-- (psql --single-transaction, ON_ERROR_STOP). Run it through the runner and not
-- statement by statement, or the trigger can be dropped before the postcheck.
--
-- Postcheck at the end: the restored body reads back at the pinned md5, the
-- producer trigger is gone from driver_obligations, and the producer function is
-- gone with its grants.

DO $r894_guard$
DECLARE
  v_def text;
  v_md5 text;
BEGIN
  IF to_regprocedure('public.confirm_handoff(uuid)') IS NULL THEN
    RAISE EXCEPTION '894 rollback refused: confirm_handoff does not exist. Nothing was dropped.';
  END IF;
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_md5 := md5(v_def);
  IF v_md5 <> '7d7b3b5b7b000122901b0537069ffc91' THEN
    RAISE EXCEPTION '894 rollback refused: the installed confirm_handoff is not 894''s (md5 %, % bytes). Nothing was dropped. If 904 has landed, roll that back first.', v_md5, length(v_def);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger t
                   JOIN pg_class c ON c.oid = t.tgrelid
                   JOIN pg_namespace n ON n.oid = c.relnamespace
                  WHERE n.nspname = 'public' AND c.relname = 'driver_obligations'
                    AND t.tgname = 'cash_handoff_after_goods_obligation') THEN
    RAISE EXCEPTION '894 rollback refused: the producer trigger is not on driver_obligations, so this database is not carrying 894. Nothing was dropped.';
  END IF;
  IF to_regprocedure('public._cash_handoff_from_goods_obligation()') IS NULL THEN
    RAISE EXCEPTION '894 rollback refused: the producer function is missing while its trigger exists. Nothing was dropped.';
  END IF;
END $r894_guard$;

-- 533's confirm_handoff, verbatim.
CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_is_m := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid);
  v_is_d := EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid);
  IF NOT v_is_m AND NOT v_is_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF h.state IN ('complaint', 'resolved') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  UPDATE public.direct_handoffs SET
    merchant_confirmed_at = CASE WHEN v_is_m THEN COALESCE(merchant_confirmed_at, now()) ELSE merchant_confirmed_at END,
    driver_confirmed_at = CASE WHEN v_is_d THEN COALESCE(driver_confirmed_at, now()) ELSE driver_confirmed_at END
   WHERE order_id = p_order_id
  RETURNING * INTO h;
  UPDATE public.direct_handoffs SET state = CASE
      WHEN h.merchant_confirmed_at IS NOT NULL AND h.driver_confirmed_at IS NOT NULL THEN 'both_confirmed'
      WHEN h.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'driver_confirmed' END
   WHERE order_id = p_order_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

-- The producer goes: the trigger first, then the function it calls.
DROP TRIGGER IF EXISTS cash_handoff_after_goods_obligation ON public.driver_obligations;
DROP FUNCTION IF EXISTS public._cash_handoff_from_goods_obligation();

DO $r894_post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF md5(v_def) <> '9476a77f5cf4fbc9f8b9aa636b9fa2a2' THEN
    RAISE EXCEPTION '894 rollback postcheck: confirm_handoff reads back at md5 % (% bytes), not the pinned pre-894 body', md5(v_def), length(v_def);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger t
               JOIN pg_class c ON c.oid = t.tgrelid
               JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relname = 'driver_obligations'
                AND t.tgname = 'cash_handoff_after_goods_obligation') THEN
    RAISE EXCEPTION '894 rollback postcheck: the producer trigger survived the drop';
  END IF;
  IF to_regprocedure('public._cash_handoff_from_goods_obligation()') IS NOT NULL THEN
    RAISE EXCEPTION '894 rollback postcheck: the producer function survived the drop';
  END IF;
  IF to_regclass('public.direct_handoffs') IS NULL OR to_regclass('public.driver_obligations') IS NULL THEN
    RAISE EXCEPTION '894 rollback postcheck: a table this file must leave alone is missing';
  END IF;
END $r894_post$;
