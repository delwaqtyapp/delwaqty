-- Rollback for 1344: the five comparisons go back to the bare `<>` they had.
--
-- This is the reversal of a body rewrite, so it puts back exactly the text 1344 replaced. It is a
-- rollback for a reinstall, not for a defect: after it runs, an order with no captain assigned
-- passes the ownership guard again, because `NULL <> v_d` is NULL and the IF does not fire. Check
-- open orders and batches with a NULL driver_id before running it.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_sigs  text[] := ARRAY[
    'public.driver_reserve_for_order(uuid)',
    'public.driver_accept_batch(uuid)',
    'public.captain_confirm_trip_start(text,uuid[])',
    'public.captain_confirm_delivery_code(uuid,text)',
    'public.captain_confirm_delivery_code(uuid,text)'];
  v_news  text[] := ARRAY[
    E'  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id IS DISTINCT FROM v_d THEN',
    E'  IF NOT FOUND OR o.driver_id IS DISTINCT FROM v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF o.delivery_code IS DISTINCT FROM v_code THEN'];
  v_olds  text[] := ARRAY[
    E'  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.driver_id <> v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF NOT FOUND OR b.merchant_id <> tok.merchant_id OR b.driver_id <> v_d THEN',
    E'  IF NOT FOUND OR o.driver_id <> v_d THEN RETURN jsonb_build_object(''ok'', false, ''code'', ''NOT_FOUND''); END IF;',
    E'  IF o.delivery_code <> v_code THEN'];
  i int;
  v_def text;
  v_new text;
  v_hits int;
BEGIN
  FOR i IN 1 .. array_length(v_sigs, 1) LOOP
    v_def := pg_get_functiondef(to_regprocedure(v_sigs[i]));
    IF position(v_olds[i] in v_def) > 0 AND position(v_news[i] in v_def) = 0 THEN
      RAISE NOTICE '1344 rollback: % already carries the bare comparison, left alone', v_sigs[i];
      CONTINUE;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_news[i], ''))) / length(v_news[i]);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '1344 rollback: the corrected comparison in % appears % times (expected 1) - body drifted, read it before reversing', v_sigs[i], v_hits;
    END IF;
    v_new := replace(v_def, v_news[i], v_olds[i]);
    IF v_new = v_def THEN
      RAISE EXCEPTION '1344 rollback: % body was not changed', v_sigs[i];
    END IF;
    EXECUTE v_new;
    IF position(v_olds[i] in pg_get_functiondef(to_regprocedure(v_sigs[i]))) = 0 THEN
      RAISE EXCEPTION '1344 rollback: % did not take the bare comparison back', v_sigs[i];
    END IF;
  END LOOP;
END
$rollback$;

NOTIFY pgrst, 'reload schema';
