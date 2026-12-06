-- rollback for 979: a waived referral delivery pays the captain as if the fee were collected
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
    IF v_new = v_st THEN
      RAISE EXCEPTION '979 rollback: _record_order_settlement carries 979 markers but none of its anchors - a later migration patched on top, restore it first';
    END IF;
    EXECUTE v_new;
  END IF;
END
$rb979_bodies$;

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
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='orders' AND column_name='delivery_fee_waived') THEN
    RAISE EXCEPTION '979 rollback: orders.delivery_fee_waived still exists';
  END IF;
  RAISE NOTICE '979 rollback: restored';
END
$rb979_check$;
