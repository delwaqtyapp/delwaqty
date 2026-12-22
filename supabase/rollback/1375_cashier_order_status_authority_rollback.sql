-- Rollback for 1375 (cashier order-status authority).
-- Removes the 1375 objects and the start_trip cashier-QR guard. Order
-- status events recorded while 1375 was live are dropped with the table;
-- orders themselves are untouched (statuses already moved stay moved).
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $unpatch$
DECLARE
  v_def text;
  v_guard text := 'IF r.order_id IS NOT NULL AND NOT public._749_trip_token_ok(p_ride_id, p_otp) AND EXISTS ('
    || 'SELECT 1 FROM public.orders o JOIN public.cashier_devices cd '
    || 'ON cd.merchant_id = o.merchant_id AND cd.status = ''active'' '
    || 'WHERE o.id = r.order_id) THEN '
    || 'RETURN jsonb_build_object(''success'', false, ''reason'', ''USE_CASHIER_QR_SCAN''); '
    || 'END IF; ';
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.start_trip(uuid,uuid,text)'::regprocedure);
  v_n := (length(v_def) - length(replace(v_def, v_guard, ''))) / length(v_guard);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1375 rollback: start_trip guard appears % times, refusing to guess', v_n;
  END IF;
  EXECUTE replace(v_def, v_guard, '');
END
$unpatch$;

DROP TRIGGER IF EXISTS orders_status_event_trg ON public.orders;
DROP FUNCTION IF EXISTS public._order_status_event();
DROP FUNCTION IF EXISTS public.cashier_start_preparing(uuid, uuid, uuid, text);
DROP FUNCTION IF EXISTS public.cashier_start_delivery(uuid, uuid, text, uuid, text);
DROP FUNCTION IF EXISTS public.cashier_orders_list(uuid, uuid, text);
DROP FUNCTION IF EXISTS public.captain_create_pickup_token(uuid);
DROP TABLE IF EXISTS public.captain_pickup_tokens;
DROP TABLE IF EXISTS public.order_status_events;

NOTIFY pgrst, 'reload schema';
