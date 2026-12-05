-- 816 rollback — removes the due table, the sweep, the payment trigger, and
-- reverses the two anchor patches in the 749/800 bodies it modified.
-- No top-level BEGIN/COMMIT.

-- ─── 1. the trigger, then the functions, then the table ────────────────────
DROP TRIGGER IF EXISTS merchant_cash_ledger_pay_coupon_dues ON public.merchant_cash_ledger;
DROP FUNCTION IF EXISTS public._816_trg_pay_coupon_dues();
DROP FUNCTION IF EXISTS public._816_pay_platform_coupon_dues(uuid);
DROP FUNCTION IF EXISTS public._816_order_platform_coupon(uuid);
DROP TABLE IF EXISTS public.platform_coupon_dues;

-- ─── 2. reverse the completion-path write ──────────────────────────────────
DO $r_due$
DECLARE
  v_def text;
  v_r constant text := $q$  -- recorded rows above keep being written for accounting.

  -- 816: the platform's coupon debt to the shop is written HERE, at completion,
  -- not only at a remittance that a zero-goods order never reaches. No balance
  -- moves: this row is the obligation, and _816_pay_platform_coupon_dues pays it
  -- at the merchant's next settlement moment. ON CONFLICT makes it once per
  -- order however many times the settlement path runs (708's cash replay).
  IF COALESCE(public._order_platform_coupon(p_order_id), 0) > 0 THEN
    INSERT INTO public.platform_coupon_dues (order_id, merchant_id, gross_amount)
    SELECT o.id, o.merchant_id, public._order_platform_coupon(o.id)
      FROM public.orders o
     WHERE o.id = p_order_id AND o.merchant_id IS NOT NULL
    ON CONFLICT (order_id) DO NOTHING;
  END IF;
END;$q$;
  v_a constant text := $q$  -- recorded rows above keep being written for accounting.
END;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('816: the platform''s coupon debt to the shop is written HERE' in v_def) = 0 THEN
    RAISE NOTICE '816 rollback: _record_order_settlement carries no due-row write';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r, ''))) / length(v_r) <> 1 THEN
    RAISE EXCEPTION '816 rollback: the due-row block was not found exactly once';
  END IF;
  EXECUTE replace(v_def, v_r, v_a);
END
$r_due$;

-- ─── 3. restore the zero-goods guard and the captain legs ──────────────────
-- 816's patch to _749_post_remittance_commissions is three edits; undo all
-- three, in reverse order, each counted exactly once.
DO $r_zero$
DECLARE
  v_def text; v_hits integer;
  v_gate constant text := $q$  IF p_goods_total = 0 AND COALESCE(public._order_platform_coupon(p_order), 0) <= 0 THEN
    RETURN jsonb_build_object('ok', true, 'skipped', true);
  END IF;
$q$;
  v_lt constant text := $q$p_goods_total < 0 THEN$q$;
  v_le constant text := $q$p_goods_total <= 0 THEN$q$;
  v_wrap constant text := $q$  -- 816: the captain legs run only when the captain actually collected
  -- goods. On the zero path the sweep must never debit a delivery-fee commission.
  IF p_goods_total > 0 THEN
$q$;
  v_close constant text := $q$
  END IF; -- 816: end of the captain-only legs$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('816: a zero goods total is a real settlement' in v_def) = 0 THEN
    RAISE NOTICE '816 rollback: the zero-goods guard is already the original one';
    RETURN;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_gate, ''))) / length(v_gate);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816 rollback: the zero-path coupon gate was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(v_def, v_gate, '');
  v_hits := (length(v_def) - length(replace(v_def, v_lt, ''))) / length(v_lt);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816 rollback: the "< 0" guard was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(v_def, v_lt, v_le);
  v_hits := (length(v_def) - length(replace(v_def, v_wrap, ''))) / length(v_wrap);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816 rollback: the captain-leg wrap was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(v_def, v_wrap, '');
  v_hits := (length(v_def) - length(replace(v_def, v_close, ''))) / length(v_close);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '816 rollback: the captain-leg close was found % times, expected 1', v_hits;
  END IF;
  v_def := replace(v_def, v_close, '');
  EXECUTE v_def;
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('816: a zero goods total is a real settlement' in v_def) > 0 THEN
    RAISE EXCEPTION '816 rollback: the zero-path guard is still patched';
  END IF;
  IF position('p_goods_total <= 0 THEN' in v_def) = 0 THEN
    RAISE EXCEPTION '816 rollback: the original <= 0 guard was not restored';
  END IF;
  IF position('800: the captain''s base' in v_def) = 0 THEN
    RAISE EXCEPTION '816 rollback: 800''s merchant base was lost — refusing';
  END IF;
END
$r_zero$;
