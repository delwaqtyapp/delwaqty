-- Rollback for 708: commission and settlement go back to recording at delivery.
--
-- WARNING: after this rollback, a cash order's debt (driver_obligations,
-- platform_commissions, driver_earnings) is written again the moment the
-- order turns 'delivered' / the ride completes — before the captain has
-- collected the cash. That is exactly the V1-005 behaviour 708 fixed.
-- The two cash_collected_at replay triggers are dropped and the two gate
-- insertions are stripped out of _record_order_settlement and
-- _record_delivery_earnings. The signatures, SECURITY DEFINER flags,
-- search_paths and grants of both functions are unchanged by 708, so no
-- restore of those bodies is needed beyond removing the inserted text.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DROP TRIGGER IF EXISTS orders_settlement_after_cash_collected ON public.orders;
DROP FUNCTION IF EXISTS public._trg_order_settlement_cash_collected();
DROP TRIGGER IF EXISTS rides_settlement_after_cash_collected ON public.rides;
DROP FUNCTION IF EXISTS public._trg_ride_settlement_cash_collected();

DO $rollback$
DECLARE
  v_def text;
  v_ord_gate constant text := $q$  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';
  -- 708: cash settles only after the captain collects the cash (owner
  -- decision 2026-12-04 00:33 EET; V1-005). Before the collection stamp
  -- this returns without writing anything; the cash_collected_at trigger
  -- replays it once the stamp lands. Non-cash is unchanged.
  IF v_is_cash AND o.cash_collected_at IS NULL THEN RETURN; END IF;$q$;
  v_ord_anchor constant text := $q$  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';$q$;
  v_ride_gate constant text := $q$  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';
  -- 708: cash settles only after the captain collects the cash (owner
  -- decision 2026-12-04 00:33 EET; V1-005). Before the collection stamp
  -- this returns without writing anything; the cash_collected_at trigger
  -- replays it once the stamp lands. Non-cash is unchanged.
  IF v_is_cash AND r.cash_collected_at IS NULL THEN RETURN; END IF;
  -- 708: a linked cash commerce order must also have its own collection
  -- stamp; otherwise this ride path would post the order's commission and
  -- goods obligation before the captain collected the order's cash. The
  -- order's own trigger replays the order leg once its stamp lands.
  IF r.order_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.orders oo
     WHERE oo.id = r.order_id
       AND lower(COALESCE(oo.payment_method, '')) = 'cash'
       AND oo.cash_collected_at IS NULL
  ) THEN RETURN; END IF;$q$;
  v_ride_anchor constant text := $q$  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) = 0 THEN
    RAISE EXCEPTION '708 rollback aborted: _record_order_settlement does not carry the 708 gate';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_ord_gate, ''))) / length(v_ord_gate) <> 1 THEN
    RAISE EXCEPTION '708 rollback aborted: order gate not found exactly once in _record_order_settlement';
  END IF;
  EXECUTE replace(v_def, v_ord_gate, v_ord_anchor);
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) > 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: order gate still present';
  END IF;
  IF position(v_ord_anchor in v_def) = 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: order cash anchor missing';
  END IF;

  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) = 0 THEN
    RAISE EXCEPTION '708 rollback aborted: _record_delivery_earnings does not carry the 708 gate';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_ride_gate, ''))) / length(v_ride_gate) <> 1 THEN
    RAISE EXCEPTION '708 rollback aborted: ride gate not found exactly once in _record_delivery_earnings';
  END IF;
  EXECUTE replace(v_def, v_ride_gate, v_ride_anchor);
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) > 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: ride gate still present';
  END IF;
  IF position('708: a linked cash commerce order must also have' in v_def) > 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: ride linked-order guard still present';
  END IF;
  IF position(v_ride_anchor in v_def) = 0 THEN
    RAISE EXCEPTION '708 rollback postcheck failed: ride cash anchor missing';
  END IF;
END
$rollback$;
