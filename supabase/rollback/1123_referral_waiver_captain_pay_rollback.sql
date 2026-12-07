-- rollback for 1123 (renumbered off 979 at merge time): a waived referral delivery
-- pays the captain as if the fee were collected. The body markers stay '979' because
-- that is the string the migration wrote and this file removes.
--
-- What this proves, and what it cannot. The postcheck below proves the two function
-- bodies came back to the text they had before 979 - the 979 markers are gone and
-- each original anchor is present exactly once again - and that the column and the
-- table are gone. It cannot restore the values that were in orders.delivery_fee_waived
-- or in platform_promotion_costs: dropping them is the rollback. That data is
-- recomputable from referral_free_deliveries plus the shop's fee only approximately,
-- so a rollback after the feature has been live loses it, and this file says so
-- rather than pretending otherwise.
--
-- Order matters: the bodies are restored first, because they reference the column and
-- the table that are dropped after. A rollback that dropped the column first would
-- leave a body reading a column that no longer exists.

DO $rb979_guard$
DECLARE
  v_orders int; v_captains int; v_waived numeric; v_earned numeric;
BEGIN
  -- Refuse by name when ANY order carries a waived fee, settled or not. Unsettled: dropping the
  -- column erases the amount the captain is owed. Settled: the restored
  -- _driver_withdrawable_balance subtracts the full earning of every cash order, and a waived
  -- order is stored as cash, so each settled waived order would take its earning (18.80 on a 20
  -- fee at 6%) off a captain who was already told it was his. A rollback never moves money to
  -- repair that; the operator reconciles first, and this message sizes the job.
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'orders'
                AND column_name = 'delivery_fee_waived') THEN
    SELECT count(*), count(DISTINCT o.driver_id), COALESCE(sum(o.delivery_fee_waived), 0),
           COALESCE(sum((SELECT sum(de.amount) FROM public.driver_earnings de WHERE de.order_id = o.id)), 0)
      INTO v_orders, v_captains, v_waived, v_earned
      FROM public.orders o
     WHERE COALESCE(o.delivery_fee_waived, 0) > 0;
    IF v_orders > 0 THEN
      RAISE EXCEPTION '979 rollback refused: % order(s) carry a waived fee (% EGP waived in total) across % captain(s); % EGP of earnings on them would drop out of withdrawable balances or lose the amount owed. Reconcile those orders first. This file does not compensate balances.', v_orders, v_waived, v_captains, v_earned;
    END IF;
  END IF;
  -- And stop new waivers before the destructive step. 979 does not change the switch, so
  -- this only refuses when someone else turned it on.
  IF public.referral_free_delivery_enabled() THEN
    RAISE EXCEPTION '979 rollback: referral free delivery is enabled. Turn it off and let in-flight checkouts finish before rolling back, or a waiver written during the rollback loses its amount.';
  END IF;
  RAISE NOTICE '979 rollback: guard passed, no order carries a waived fee and the feature is off';
END
$rb979_guard$;

DO $rb979_bodies$
DECLARE
  v_co_oid oid := 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure;
  v_st_oid oid := 'public._record_order_settlement(uuid)'::regprocedure;
  v_co text := pg_get_functiondef(v_co_oid);
  v_st text := pg_get_functiondef(v_st_oid);
  -- exactly the text 979 inserted, and nothing else
  v_decl_979 text := E'  v_referral_free boolean := false;\n  -- 979: the fee that was given up, recorded on the order so settlement can pay the\n  -- captain as if it had been collected.\n  v_delivery_fee_waived numeric := 0;\n';
  v_decl_old text := E'  v_referral_free boolean := false;\n';
  v_waive_979 text := E'      v_delivery_fee_waived := v_delivery_fee;\n      v_delivery_fee := 0;\n      v_referral_free := true;\n';
  v_waive_old text := E'      v_delivery_fee := 0;\n      v_referral_free := true;\n';
  v_usage_979 text := E'      -- 979: same transaction as the insert, so no reader ever sees the order\n      -- without the amount it gave up.\n      update public.orders set delivery_fee_waived = v_delivery_fee_waived where id = v_order_id;\n';
  v_gross_979 text := E'  -- 979: a waived delivery is settled as if the fee had been collected, so the\n  -- captain''s earning and the commission on it match a normal order of the same fee.\n  v_gross := COALESCE(o.delivery_fee, 0) + COALESCE(o.delivery_fee_waived, 0);\n';
  v_gross_old text := E'  v_gross := COALESCE(o.delivery_fee, 0);\n';
  v_cost_979 text := E'\n  -- 979: the platform''s cost of the promotion, in one line that can be summed. The\n  -- captain was paid as if the fee had been collected; nobody collected it, so the\n  -- whole fee is the platform''s cost and it is not revenue.\n  IF COALESCE(o.delivery_fee_waived, 0) > 0 THEN\n    INSERT INTO public.platform_promotion_costs (order_id, kind, amount, currency)\n    VALUES (p_order_id, ''referral_free_delivery'', o.delivery_fee_waived, v_currency)\n    ON CONFLICT (order_id, kind) DO NOTHING;\n  END IF;\n';
  v_cashbr_979 text := E'  -- 979: a waived delivery is not a collected-cash delivery. The captain took no\n  -- fee from the customer, so the commission cannot be deferred to a remittance\n  -- scan whose debit is computed from delivery_fee, which is 0 on this order. It\n  -- is taken in the earnings row instead, exactly as the non-cash branch does,\n  -- and the captain''s net is identical to a normal order of the same fee.\n  IF v_is_cash AND COALESCE(o.delivery_fee_waived, 0) = 0\n     AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN\n';
  v_cashbr_old text := E'  IF v_is_cash AND GREATEST(COALESCE(o.subtotal, 0) - v_credit, 0) > 0 THEN\n';
  v_new text;
BEGIN
  IF position('979' in v_co) = 0 AND position('979' in v_st) = 0 THEN
    RAISE NOTICE '979 rollback: bodies already restored';
  ELSE
    v_new := replace(v_co, v_decl_979, v_decl_old);
    v_new := replace(v_new, v_waive_979, v_waive_old);
    v_new := replace(v_new, v_usage_979, '');
    IF v_new = v_co THEN
      RAISE EXCEPTION '979 rollback: create_order carries 979 markers but none of its anchors - a later migration patched on top, restore it first';
    END IF;
    EXECUTE v_new;

    v_new := replace(v_st, v_gross_979, v_gross_old);
    v_new := replace(v_new, v_cost_979, '');
    v_new := replace(v_new, v_cashbr_979, v_cashbr_old);
    IF v_new = v_st THEN
      RAISE EXCEPTION '979 rollback: _record_order_settlement carries 979 markers but none of its anchors - a later migration patched on top, restore it first';
    END IF;
    EXECUTE v_new;
  END IF;
END
$rb979_bodies$;

-- The other two bodies 979 patched, reversed the same way.
DO $rb979_bodies2$
DECLARE
  v_wd text := pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure);
  v_ap text := pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure);
  v_wd_979 text := E'                           -- 979: the exclusion is the cash the captain is holding, not the\n                           -- payment method. A referral-waived delivery is a cash order whose\n                           -- fee was 0, so he collected nothing and the earning stays\n                           -- withdrawable.\n                           THEN CASE WHEN de.order_id IS NOT NULL\n                                     THEN LEAST(de.amount, COALESCE(o.delivery_fee, 0))\n                                     ELSE de.amount END\n                                ELSE 0 END), 0)\n';
  v_wd_old text := E'                           THEN de.amount ELSE 0 END), 0)\n';
  v_ap_979 text := E'         -- 979: on a referral-waived delivery the customer was promised no\n         -- delivery charge, so the agreed price does not go back onto the bill.\n         -- It replaces the waived amount instead, and the total is recomputed\n         -- without it.\n         delivery_fee = CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0 THEN 0 ELSE v_fee END,\n         delivery_fee_waived = CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                                    THEN v_fee ELSE COALESCE(o.delivery_fee_waived, 0) END,\n         total_amount = CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                             THEN round(o.subtotal - COALESCE(o.discount, 0), 2)\n                             ELSE v_total END,\n';
  v_ap_old text := E'         delivery_fee = v_fee,\n         total_amount = v_total,\n';
  v_au_979 text := E'                                                -- 979: what the order row now stores, not the unwaived figures\n                                                ''delivery_fee'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0 THEN 0 ELSE v_fee END,\n                                                ''total_amount'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                                                                     THEN round(o.subtotal - COALESCE(o.discount, 0), 2)\n                                                                     ELSE v_total END));\n';
  v_au_old text := E'                                                ''delivery_fee'', v_fee,\n                                                ''total_amount'', v_total));\n';
  v_rt_979 text := E'                            ''delivery_fee'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0 THEN 0 ELSE v_fee END,\n                            ''total_amount'', CASE WHEN COALESCE(o.delivery_fee_waived, 0) > 0\n                                                 THEN round(o.subtotal - COALESCE(o.discount, 0), 2)\n                                                 ELSE v_total END);\n';
  v_rt_old text := E'                            ''delivery_fee'', v_fee, ''total_amount'', v_total);\n';
  v_new text;
BEGIN
  IF position('979' in v_wd) > 0 THEN
    v_new := replace(v_wd, v_wd_979, v_wd_old);
    IF v_new = v_wd THEN
      RAISE EXCEPTION '979 rollback: the withdrawable balance carries 979 markers but not its anchor - a later migration patched on top, restore it first';
    END IF;
    EXECUTE v_new;
  END IF;
  IF position('979' in v_ap) > 0 THEN
    v_new := replace(v_ap, v_ap_979, v_ap_old);
    v_new := replace(v_new, v_au_979, v_au_old);
    v_new := replace(v_new, v_rt_979, v_rt_old);
    IF v_new = v_ap THEN
      RAISE EXCEPTION '979 rollback: delivery_price_accept carries 979 markers but not its anchor - a later migration patched on top, restore it first';
    END IF;
    EXECUTE v_new;
  END IF;
END
$rb979_bodies2$;

DROP TABLE IF EXISTS public.platform_promotion_costs;
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_delivery_fee_waived_non_negative;
ALTER TABLE public.orders DROP COLUMN IF EXISTS delivery_fee_waived;

-- Postcheck: the pre-state came back.
DO $rb979_check$
DECLARE
  v_co text := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  v_st text := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  v_n int;
BEGIN
  IF position('979' in v_co) > 0 OR position('979' in v_st) > 0 THEN
    RAISE EXCEPTION '979 rollback: a 979 marker survived';
  END IF;
  v_n := (length(v_co) - length(replace(v_co, E'  v_referral_free boolean := false;\n', ''))) / length(E'  v_referral_free boolean := false;\n');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '979 rollback: the 941 declaration anchor is present % times', v_n;
  END IF;
  v_n := (length(v_st) - length(replace(v_st, E'  v_gross := COALESCE(o.delivery_fee, 0);\n', ''))) / length(E'  v_gross := COALESCE(o.delivery_fee, 0);\n');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '979 rollback: the settlement gross anchor is present % times', v_n;
  END IF;
  IF to_regclass('public.platform_promotion_costs') IS NOT NULL THEN
    RAISE EXCEPTION '979 rollback: platform_promotion_costs still exists';
  END IF;
  IF position('979' in pg_get_functiondef('public._driver_withdrawable_balance(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '979 rollback: a 979 marker survived in _driver_withdrawable_balance';
  END IF;
  IF position('979' in pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '979 rollback: a 979 marker survived in delivery_price_accept';
  END IF;
  v_n := (length(pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure))
          - length(replace(pg_get_functiondef('public.delivery_price_accept(uuid)'::regprocedure),
                           E'         delivery_fee = v_fee,\n', ''))) / length(E'         delivery_fee = v_fee,\n');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '979 rollback: delivery_price_accept does not carry the agreed-price UPDATE exactly once (% times)', v_n;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='orders' AND column_name='delivery_fee_waived') THEN
    RAISE EXCEPTION '979 rollback: orders.delivery_fee_waived still exists';
  END IF;
  RAISE NOTICE '979 rollback: restored';
END
$rb979_check$;
