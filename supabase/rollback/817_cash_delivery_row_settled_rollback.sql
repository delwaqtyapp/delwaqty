-- Rollback for 817: remove both anchors.
-- 1. _record_order_settlement: remove the cash settle block, prove the
--    'order_driver' INSERT is still there.
-- 2. finalize_driver_earnings: restore the payout WHERE and the settle UPDATE.
-- No top-level BEGIN/COMMIT.

DO $r_cash$
DECLARE
  v_def text; v_hits integer;
  v_r constant text := $q$
  -- 817: a cash order keeps the fee in hand. The captain collected the delivery
  -- fee from the customer, so finalize_driver_earnings must never pay this row
  -- again. Settle it here, the way 616 N4 settles the direct-order rows. The row
  -- is still written above, for accounting and for the statement the captain
  -- reads. Non-cash orders stay 'computed': there the platform holds the fare.
  -- The condition is the payment method and nothing else — not cash_collected_at,
  -- which may never be stamped (see the header).
  IF v_is_cash THEN
    UPDATE public.platform_commissions
       SET status = 'settled',
           settled_via = 'cash_in_hand',
           fulfilled_at = COALESCE(fulfilled_at, now()),
           updated_at = now()
     WHERE reference_type = 'order_driver'
       AND reference_id = p_order_id
       AND member_id = v_driver_uid
       AND status = 'computed';
  END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('817: a cash order keeps the fee in hand' in v_def) = 0 THEN
    RAISE NOTICE '817 rollback: the cash settle is already absent';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '817 rollback: the 817 block was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(v_def, v_r, '');
  EXECUTE v_def;
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('817: a cash order keeps the fee in hand' in v_def) > 0 THEN
    RAISE EXCEPTION '817 rollback: the cash settle is still present';
  END IF;
  IF position('''order_driver''' in v_def) = 0 THEN
    RAISE EXCEPTION '817 rollback: the order_driver row is gone — refusing';
  END IF;
END
$r_cash$;

DO $r_fin$
DECLARE
  v_def text; v_hits integer;
  v_r1 constant text := $q$     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
       -- 817: a cash order's delivery fee is already in the captain's hand, so
       -- its 'order_driver' row is a record, not a payable. This is the backstop
       -- that holds even if the settle at delivery never fired.
       AND NOT (pc.reference_type = 'order_driver' AND EXISTS (
             SELECT 1 FROM public.orders o
              WHERE o.id = pc.reference_id
                AND lower(COALESCE(o.payment_method, '')) = 'cash'))
     GROUP BY pc.member_id, d.id, d.user_id$q$;
  v_a1 constant text := $q$     WHERE pc.status IN ('computed')
       AND pc.settlement_id IS NULL
       AND pc.created_at < p_period_end
     GROUP BY pc.member_id, d.id, d.user_id$q$;
  v_r2 constant text := $q$    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           settled_via = 'platform_settlement',
           fulfilled_at = now(),
           updated_at = now()
     WHERE member_id = v_rec.driver_uid
       AND status IN ('computed')
       AND settlement_id IS NULL
       AND created_at < p_period_end
       -- 817: same exclusion as the payout sum above; a cash delivery fee must
       -- never be marked paid by a transfer that did not include it.
       AND NOT (reference_type = 'order_driver' AND EXISTS (
             SELECT 1 FROM public.orders o
              WHERE o.id = reference_id
                AND lower(COALESCE(o.payment_method, '')) = 'cash'));$q$;
  v_a2 constant text := $q$    UPDATE public.platform_commissions
       SET status = 'settled',
           settlement_id = v_settlement_id,
           fulfilled_at = now(),
           updated_at = now()
     WHERE member_id = v_rec.driver_uid
       AND status IN ('computed')
       AND settlement_id IS NULL
       AND created_at < p_period_end;$q$;
BEGIN
  v_def := pg_get_functiondef('public.finalize_driver_earnings(timestamptz)'::regprocedure);
  IF position('817: a cash order''s delivery fee is already in the captain''s hand' in v_def) = 0 THEN
    RAISE NOTICE '817 rollback: finalize_driver_earnings is already the original body';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_r1, ''))) / length(v_r1);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '817 rollback: the patched payout WHERE was found % times, expected 1', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_r2, ''))) / length(v_r2);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '817 rollback: the patched settle UPDATE was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(replace(v_def, v_r1, v_a1), v_r2, v_a2);
  EXECUTE v_def;
  v_def := pg_get_functiondef('public.finalize_driver_earnings(timestamptz)'::regprocedure);
  IF position('817:' in v_def) > 0 THEN
    RAISE EXCEPTION '817 rollback: an 817 marker is still in finalize_driver_earnings';
  END IF;
  IF position('AND pc.created_at < p_period_end' in v_def) = 0 THEN
    RAISE EXCEPTION '817 rollback: the original payout WHERE was not restored';
  END IF;
END
$r_fin$;

-- ─── the settled_via column and its constraint ────────────────────────────
DO $r_via$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'platform_commissions_settled_via_check') THEN
    ALTER TABLE public.platform_commissions
      DROP CONSTRAINT platform_commissions_settled_via_check;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'platform_commissions'
                AND column_name = 'settled_via') THEN
    ALTER TABLE public.platform_commissions DROP COLUMN settled_via;
  END IF;
END
$r_via$;
