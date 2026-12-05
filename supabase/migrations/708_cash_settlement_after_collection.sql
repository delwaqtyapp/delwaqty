-- 708: commission and settlement are recorded only after the captain collects the cash.
--
-- Owner decision 2026-12-04 00:33 EET (V1-005, confirmed alive in Round 4):
-- the captain's debt must not exist before he has the cash in hand. Today both
-- settlement functions run on delivery and write the money rows immediately:
--   * _record_order_settlement (595) — fired by orders_settlement_after_delivered
--     (172) when an order turns 'delivered': driver_earnings (trip), two
--     platform_commissions rows (order_driver + order), and, for cash orders,
--     driver_obligations 'goods' (what the captain owes for the goods) and
--     'commission' (the platform's cut of his fare), plus the 'تسوية كاش
--     مستحقة' push.
--   * _record_delivery_earnings (595) — called by complete_delivery (147) and
--     the 531/602/614 paths when a ride completes: the same rows ride-scoped,
--     plus the merchant 'order' leg and goods obligation for a linked order.
-- The captain's app therefore shows a debt (and the escalation sweeps start
-- the 24h clock) for cash he has not collected yet. 392 already documents
-- this: "settlement obligations accrue at delivery time".
--
-- Fix: both functions now return early — writing nothing — for a cash
-- order/ride whose cash_collected_at stamp (392, confirm_cash_collection,
-- the captain's "تم التحصيل" tap) is still NULL. Two new triggers replay
-- them the moment the stamp lands:
--   * orders_settlement_after_cash_collected (AFTER UPDATE OF cash_collected_at
--     ON orders) -> _record_order_settlement
--   * rides_settlement_after_cash_collected (AFTER UPDATE OF cash_collected_at
--     ON rides) -> _record_delivery_earnings
-- Both record functions are already idempotent (driver_earnings existence
-- checks + ON CONFLICT guards, 342/609), so a stamp that lands after an
-- early run, a replay-heal (392), or a double tap can never double-post;
-- whichever path runs first wins and the other is a no-op. Non-cash
-- orders/rides are unchanged: they settle at delivery/completion exactly
-- as today. The stamp itself is unchanged (392): a non-owner can only
-- collect a delivered order / completed ride, and the linked order/ride
-- pair is stamped together.
--
-- Deliberately NOT changed:
--   * _direct_commission_post (616/604): direct orders already debit only
--     on order_direct_payments.state = 'confirmed', i.e. only after the
--     merchant confirms the money was received — which presupposes the
--     captain collected and handed it over. No extra gate: a
--     cash_collected_at requirement would strand direct orders whose
--     captain never taps "تم التحصيل" but whose merchant confirms receipt.
--   * merchant_complete_order (616): it refuses ride-linked orders
--     (USE_ASSIGNED_DELIVERY_FLOW), so it has no captain and no collection
--     event — the merchant completing it IS the collector.
--   * direct_handoffs rows (533): the pending handoff record is created at
--     delivery and confirmed by both sides later (confirm_handoff); it is a
--     pending record, not a money posting, and its lifecycle is unchanged.
--   * Rows already written before 708 stay as they are: no backfill, no
--     reversal. An order delivered before 708 already has its settlement
--     rows; a later collect tap replays the record functions, which return
--     on the idempotency checks.
-- Consequences: for cash orders the 24h remittance clock (due_at) now runs
-- from collection, not delivery; the 'تسوية كاش مستحقة' push is sent only
-- after collection; the escalation/overdue sweeps (529) see the obligation
-- only after collection. The captain's debt screens show nothing for a cash
-- order until he taps "تم التحصيل".
--
-- Guards: structural position() + exactly-once anchor checks on the live
-- function definitions (609/676 pattern). No md5 pins: 616 records that
-- md5(prosrc) does not reproduce from file text, so pins are read from
-- live, not computed here — the anchor checks abort the migration if the
-- live body drifted. Re-runnable: an already-patched function is noticed
-- and skipped; triggers are dropped and recreated.
-- Rollback: supabase/rollback/708_cash_settlement_after_collection_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
DECLARE
  v_def text;
  v_ord_anchor constant text := $q$  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';$q$;
  v_ride_anchor constant text := $q$  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';$q$;
BEGIN
  IF to_regprocedure('public._record_order_settlement(uuid)') IS NULL THEN
    RAISE EXCEPTION '708 A0: _record_order_settlement(uuid) is missing';
  END IF;
  IF to_regprocedure('public._record_delivery_earnings(uuid)') IS NULL THEN
    RAISE EXCEPTION '708 A0: _record_delivery_earnings(uuid) is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'cash_collected_at') THEN
    RAISE EXCEPTION '708 A0: orders.cash_collected_at is missing (apply 392 first)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'rides'
                    AND column_name = 'cash_collected_at') THEN
    RAISE EXCEPTION '708 A0: rides.cash_collected_at is missing (apply 392 first)';
  END IF;
  -- The 708 gate anchors must be present exactly once in each live body.
  -- (pg_get_functiondef text; the 609 patch does not touch these lines.)
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_ord_anchor, ''))) / length(v_ord_anchor) <> 1 THEN
    RAISE EXCEPTION '708 A0: _record_order_settlement cash anchor not found exactly once (body drifted)';
  END IF;
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_ride_anchor, ''))) / length(v_ride_anchor) <> 1 THEN
    RAISE EXCEPTION '708 A0: _record_delivery_earnings cash anchor not found exactly once (body drifted)';
  END IF;
END $a0$;

-- ── P1: _record_order_settlement — cash orders wait for the stamp ──────────
DO $p1$
DECLARE
  v_def text;
  v_anchor constant text := $q$  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';$q$;
  v_gate constant text := $q$  v_is_cash := lower(COALESCE(o.payment_method, '')) = 'cash';
  -- 708: cash settles only after the captain collects the cash (owner
  -- decision 2026-12-04 00:33 EET; V1-005). Before the collection stamp
  -- this returns without writing anything; the cash_collected_at trigger
  -- replays it once the stamp lands. Non-cash is unchanged.
  IF v_is_cash AND o.cash_collected_at IS NULL THEN RETURN; END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) > 0 THEN
    RAISE NOTICE '708: _record_order_settlement already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '708: _record_order_settlement is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '708: _record_order_settlement anchor not found exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_anchor, v_gate);
  EXECUTE v_def;
  IF position('708: cash settles only after the captain collects the cash' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '708: _record_order_settlement patch did not land';
  END IF;
END $p1$;

-- ── P2: _record_delivery_earnings — cash rides wait for the stamp ──────────
DO $p2$
DECLARE
  v_def text;
  v_anchor constant text := $q$  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';$q$;
  v_gate constant text := $q$  v_is_cash := lower(COALESCE(r.payment_method, '')) = 'cash';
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
BEGIN
  v_def := pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure);
  IF position('708: cash settles only after the captain collects the cash' in v_def) > 0 THEN
    RAISE NOTICE '708: _record_delivery_earnings already patched';
    RETURN;
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '708: _record_delivery_earnings is not SECURITY DEFINER';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '708: _record_delivery_earnings anchor not found exactly once (body drifted)';
  END IF;
  v_def := replace(v_def, v_anchor, v_gate);
  EXECUTE v_def;
  IF position('708: cash settles only after the captain collects the cash' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '708: _record_delivery_earnings patch did not land';
  END IF;
END $p2$;

-- ── Replay triggers: the stamp lands -> the deferred settlement runs ───────
CREATE OR REPLACE FUNCTION public._trg_order_settlement_cash_collected()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 708: _record_order_settlement guards itself (delivered, driver,
  -- non-direct, idempotent), so this is a no-op for orders whose
  -- settlement already posted or that are not delivered yet.
  PERFORM public._record_order_settlement(NEW.id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_order_settlement_cash_collected() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS orders_settlement_after_cash_collected ON public.orders;
CREATE TRIGGER orders_settlement_after_cash_collected
  AFTER UPDATE OF cash_collected_at ON public.orders
  FOR EACH ROW WHEN (NEW.cash_collected_at IS NOT NULL AND OLD.cash_collected_at IS NULL)
  EXECUTE FUNCTION public._trg_order_settlement_cash_collected();

CREATE OR REPLACE FUNCTION public._trg_ride_settlement_cash_collected()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 708: _record_delivery_earnings guards itself (driver, non-direct,
  -- idempotent), so this is a no-op for rides whose settlement already
  -- posted.
  PERFORM public._record_delivery_earnings(NEW.id);
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._trg_ride_settlement_cash_collected() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS rides_settlement_after_cash_collected ON public.rides;
CREATE TRIGGER rides_settlement_after_cash_collected
  AFTER UPDATE OF cash_collected_at ON public.rides
  FOR EACH ROW WHEN (NEW.cash_collected_at IS NOT NULL AND OLD.cash_collected_at IS NULL)
  EXECUTE FUNCTION public._trg_ride_settlement_cash_collected();

-- ── Postcheck ──────────────────────────────────────────────────────────────
DO $post$
BEGIN
  IF position('708: cash settles only after the captain collects the cash' in pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '708 postcheck: _record_order_settlement gate missing';
  END IF;
  IF position('708: cash settles only after the captain collects the cash' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '708 postcheck: _record_delivery_earnings gate missing';
  END IF;
  IF position('708: a linked cash commerce order must also have' in pg_get_functiondef('public._record_delivery_earnings(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '708 postcheck: _record_delivery_earnings linked-order guard missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'orders_settlement_after_cash_collected') THEN
    RAISE EXCEPTION '708 postcheck: orders_settlement_after_cash_collected trigger missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'rides_settlement_after_cash_collected') THEN
    RAISE EXCEPTION '708 postcheck: rides_settlement_after_cash_collected trigger missing';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_order_settlement(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '708 postcheck: _record_order_settlement lost SECURITY DEFINER';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public._record_delivery_earnings(uuid)'::regprocedure) THEN
    RAISE EXCEPTION '708 postcheck: _record_delivery_earnings lost SECURITY DEFINER';
  END IF;
END $post$;
