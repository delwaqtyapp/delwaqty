-- Rollback for 896. Removes the delivery-code attempt counter and lock window,
-- restores captain_confirm_delivery_code to the body 749 installed, and drops the
-- Arabic lock message helper. It does not touch confirm_handoff: 896 splices the
-- insurance-account lock into that body only when the body does not already take
-- it first, and 894 rewrites the body to take it first, so on any chain built in
-- the approved order (894 before 896) the splice never ran and there is nothing
-- there to undo. The guard below checks that, and refuses if the installed body
-- is neither 894's own nor carrying 896's splice. It accepts the pre-894 body too,
-- so this file and 894's rollback can run in either order.
--
-- Read this before running it. Dropping the two columns discards the attempt
-- counters and any open lock window on every order. Nothing else in the tree
-- reads them once the code path is rolled back, and the token table and its
-- spent/used marks are untouched, but the counters do not come back.
--
-- The restored body is pinned. md5 of pg_get_functiondef after installing 749's
-- text is 920c4f29a4d8fc1f3e4854e66f1b8740 (1999 bytes). The postcheck asserts
-- that exact value, so "restored" is a measurement and not a claim.
--
-- It refuses rather than half-applying. The installed captain_confirm_delivery_code
-- must be 896's body, md5 50c26a3e6d04df5dfecf60c48abfe959 (5189 bytes), and both
-- added columns must be present. If a later file has patched either body - 904
-- splices into confirm_handoff - the guard raises and nothing is dropped.
--
-- No BEGIN/COMMIT here: scripts/run_rollback.sh opens the transaction
-- (psql --single-transaction, ON_ERROR_STOP). Run it through the runner.
--
-- Postcheck at the end: the restored body reads back at the pinned md5, the helper
-- is gone, both columns are gone, confirm_handoff still reads back at 894's md5,
-- and the execute privileges on the QR function are the ones 749 left.

DO $r896_guard$
DECLARE
  v_def text;
  v_md5 text;
  v_h   text;
BEGIN
  IF to_regprocedure('public.captain_confirm_delivery_code(uuid,text)') IS NULL THEN
    RAISE EXCEPTION '896 rollback refused: captain_confirm_delivery_code does not exist. Nothing was dropped.';
  END IF;
  IF to_regprocedure('public._896_lock_message_ar(integer)') IS NULL THEN
    RAISE EXCEPTION '896 rollback refused: the lock message helper is missing, so this database is not carrying 896. Nothing was dropped.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'delivery_code_attempts')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                     WHERE table_schema = 'public' AND table_name = 'orders'
                       AND column_name = 'delivery_code_locked_until') THEN
    RAISE EXCEPTION '896 rollback refused: the delivery-code columns are not both on orders, so this database is not carrying 896. Nothing was dropped.';
  END IF;
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  v_md5 := md5(v_def);
  IF v_md5 <> '50c26a3e6d04df5dfecf60c48abfe959' THEN
    RAISE EXCEPTION '896 rollback refused: the installed captain_confirm_delivery_code is not 896''s (md5 %, % bytes). Nothing was dropped.', v_md5, length(v_def);
  END IF;
  IF to_regprocedure('public.confirm_handoff(uuid)') IS NULL THEN
    RAISE EXCEPTION '896 rollback refused: confirm_handoff does not exist. Nothing was dropped.';
  END IF;
  v_h := md5(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure));
  IF v_h NOT IN ('7d7b3b5b7b000122901b0537069ffc91', '9476a77f5cf4fbc9f8b9aa636b9fa2a2') THEN
    RAISE EXCEPTION '896 rollback refused: confirm_handoff reads back at md5 %, which is neither 894''s body nor the pre-894 body 894''s own rollback restores. Nothing was dropped. If 904 has landed, roll that back first.', v_h;
  END IF;
END $r896_guard$;

-- 749's captain_confirm_delivery_code, verbatim.
CREATE OR REPLACE FUNCTION public.captain_confirm_delivery_code(p_order_id uuid, p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE o public.orders%ROWTYPE; v_d uuid; v_scanned boolean; v_m_user uuid; v_d_user uuid;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  SELECT id, user_id INTO v_d, v_d_user FROM public.drivers WHERE user_id = auth.uid();
  IF v_d IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_A_DRIVER'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF o.delivery_code IS NULL OR o.delivery_code <> btrim(COALESCE(p_code, '')) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_CODE');
  END IF;
  IF o.delivery_code_used_at IS NOT NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'CODE_ALREADY_USED');
  END IF;
  UPDATE public.orders SET delivery_code_used_at = now() WHERE id = p_order_id;
  -- Penalty: no trip-start scan for this batch.
  v_scanned := false;
  IF o.batch_id IS NOT NULL THEN
    v_scanned := EXISTS (SELECT 1 FROM public.merchant_trip_tokens
                          WHERE batch_id = o.batch_id AND used_at IS NOT NULL);
  END IF;
  -- The charge itself lives in _749_no_scan_penalty, shared with the two ride
  -- completion routes: confirming the code is not the only way a delivery
  -- closes, and the photo route never reaches this function. penalty_applied
  -- keeps its meaning — a penalty is due for this order — whether or not this
  -- call was the one that charged it.
  IF o.batch_id IS NOT NULL AND NOT v_scanned THEN
    PERFORM public._749_no_scan_penalty(p_order_id);
  END IF;
  RETURN jsonb_build_object('ok', true, 'penalty_applied', (o.batch_id IS NOT NULL AND NOT v_scanned));
END;
$function$;

-- The helper goes, then the columns it was added for.
DROP FUNCTION IF EXISTS public._896_lock_message_ar(integer);
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_locked_until;
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_code_attempts;

DO $r896_post$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.captain_confirm_delivery_code(uuid,text)'::regprocedure);
  IF md5(v_def) <> '920c4f29a4d8fc1f3e4854e66f1b8740' THEN
    RAISE EXCEPTION '896 rollback postcheck: captain_confirm_delivery_code reads back at md5 % (% bytes), not the pinned 749 body', md5(v_def), length(v_def);
  END IF;
  IF to_regprocedure('public._896_lock_message_ar(integer)') IS NOT NULL THEN
    RAISE EXCEPTION '896 rollback postcheck: the lock message helper survived the drop';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name IN ('delivery_code_attempts','delivery_code_locked_until')) THEN
    RAISE EXCEPTION '896 rollback postcheck: a delivery-code column survived the drop';
  END IF;
  IF md5(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure))
     NOT IN ('7d7b3b5b7b000122901b0537069ffc91', '9476a77f5cf4fbc9f8b9aa636b9fa2a2') THEN
    RAISE EXCEPTION '896 rollback postcheck: confirm_handoff moved, and this file must not touch it';
  END IF;
  IF has_function_privilege('anon','public.captain_confirm_delivery_code(uuid,text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.captain_confirm_delivery_code(uuid,text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.captain_confirm_delivery_code(uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION '896 rollback postcheck: the execute privileges on captain_confirm_delivery_code are not the ones 749 left';
  END IF;
END $r896_post$;
