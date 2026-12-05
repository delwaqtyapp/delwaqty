-- 678 (R4-CAP-05): the captain's debt finally has a screen.
--
-- Live hole, proven on prod 2026-12-04 (Round 4, captain team): no screen
-- in the captain app reads driver_obligations at all — no dashboard, no
-- earnings, no financial center. A captain learns of a debt only from one
-- notification sent after collection ("cash settlement due — you collected
-- 50.00 EGP ... due within 12 hours"). If he misses the notification, the
-- debt is invisible anywhere. (The test captain holds 6 open rows, 153.15
-- EGP, first due 15:33 EET on 2026-12-04 — test data; nothing here pays,
-- chases or clears them.)
--
-- New RPC get_my_driver_obligations: the caller's own open obligations
-- (soonest due first) with amount, kind, owed_to, due date and the linked
-- order/ride, plus an optional status filter for history. It is
-- SECURITY DEFINER but caller-scoped: it resolves the driver row from
-- auth.uid() and returns nothing for anyone who is not a driver. No other
-- function is redefined and no table or policy changes.
--
-- No top-level BEGIN/COMMIT: the applier owns the transaction.
-- Apply order: after 677. Rollback:
-- supabase/rollback/678_captain_debts_view_rollback.sql.

CREATE OR REPLACE FUNCTION public.get_my_driver_obligations(
  p_status text DEFAULT 'open',
  p_limit integer DEFAULT 50
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_driver_id uuid;
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;

  SELECT id INTO v_driver_id FROM public.drivers WHERE user_id = auth.uid();
  IF v_driver_id IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'obligations', '[]'::jsonb, 'total_open', 0);
  END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'id', o.id,
    'kind', o.kind,
    'amount', o.amount,
    'currency', o.currency,
    'owed_to', o.owed_to,
    'status', o.status,
    'due_at', o.due_at,
    'created_at', o.created_at,
    'order_id', o.order_id,
    'ride_id', o.ride_id,
    'settlement_code', o.settlement_code,
    'settled_at', o.settled_at
  ) ORDER BY o.due_at ASC) INTO v_result
  FROM public.driver_obligations o
  WHERE o.driver_id = v_driver_id
    AND (p_status IS NULL OR o.status = p_status)
  LIMIT LEAST(COALESCE(p_limit, 50), 200);

  RETURN jsonb_build_object(
    'ok', true,
    'obligations', COALESCE(v_result, '[]'::jsonb),
    'total_open', COALESCE((
      SELECT sum(amount) FROM public.driver_obligations
      WHERE driver_id = v_driver_id AND status = 'open'
    ), 0)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_driver_obligations(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_driver_obligations(text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_driver_obligations(text, integer) TO postgres;
GRANT EXECUTE ON FUNCTION public.get_my_driver_obligations(text, integer) TO service_role;
