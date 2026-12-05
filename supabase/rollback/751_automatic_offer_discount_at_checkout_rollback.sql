-- Rollback for migration 751: automatic offer discount at checkout (R5-OFF-02).
--
-- Reverses the create_order surgery (new text -> old text, anchor-gated),
-- drops the _automatic_offer_discount helper and the orders.applied_offer_id
-- column. The 751 block copy below must stay BYTE-IDENTICAL to the
-- v_repl_coupon text in supabase/migrations/751_automatic_offer_discount_at_checkout.sql
-- (the rollback anchors on it). Idempotent: a re-run notices the body is
-- already the pre-751 one and skips the surgery; the drops use IF EXISTS.
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).

DO $apply$
DECLARE
  v_def text;
  v_new text;
  v_n int;
  v_anchor_decl text := $a$  v_coupon_id uuid;
  v_offer jsonb;
  v_offer_id uuid;$a$;
  v_repl_decl text := $a$  v_coupon_id uuid;$a$;
  v_anchor_coupon text := $a$    v_discount := least(v_discount, v_subtotal);
  end if;

  -- 751: automatic offers (R5-OFF-02). A coupon code wins when one is
  -- given (no stacking); otherwise the best live automatic offer for
  -- this merchant applies to the goods subtotal. The helper returns
  -- {discount, offer_id}; an invalid offer (over 100 pct, negative,
  -- zero, wrong type, expired) is never honored at checkout.
  if p_coupon_code is null or btrim(p_coupon_code) = '' then
    v_offer := public._automatic_offer_discount(p_merchant_id, v_lines);
    v_discount := coalesce((v_offer->>'discount')::numeric, 0);
    v_offer_id := (v_offer->>'offer_id')::uuid;
  end if;

  v_total := v_subtotal + v_delivery_fee - v_discount;$a$;
  v_repl_coupon text := $a$    v_discount := least(v_discount, v_subtotal);
  end if;

  v_total := v_subtotal + v_delivery_fee - v_discount;$a$;
  v_anchor_cols text := $a$      stock_decremented, checkout_group_id, applied_offer_id
    ) values ($a$;
  v_repl_cols text := $a$      stock_decremented, checkout_group_id
    ) values ($a$;
  v_anchor_vals text := $a$      v_stock_touched, p_checkout_group_id, v_offer_id
    )
    returning id into v_order_id;$a$;
  v_repl_vals text := $a$      v_stock_touched, p_checkout_group_id
    )
    returning id into v_order_id;$a$;
  v_anchor_ret text := $a$    'discount', v_discount,
    'offer_id', v_offer_id,
    'platform_credit_applied', v_credit,$a$;
  v_repl_ret text := $a$    'discount', v_discount,
    'platform_credit_applied', v_credit,$a$;
BEGIN
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure) INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '751 rollback A0: the 10-arg create_order is missing';
  END IF;
  -- Idempotency: already rolled back (no 751 marker in the body).
  IF position('751:' in v_def) = 0 THEN
    RAISE NOTICE '751 rollback: already rolled back';
    RETURN;
  END IF;
  -- Every reverse anchor exactly once, still before any change.
  v_n := (length(v_def) - length(replace(v_def, v_anchor_decl, ''))) / length(v_anchor_decl);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 rollback A0: create_order declare anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_coupon, ''))) / length(v_anchor_coupon);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 rollback A0: create_order coupon anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_cols, ''))) / length(v_anchor_cols);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 rollback A0: create_order insert-columns anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_vals, ''))) / length(v_anchor_vals);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 rollback A0: create_order insert-values anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_ret, ''))) / length(v_anchor_ret);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 rollback A0: create_order return anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;

  v_new := replace(v_def, v_anchor_decl, v_repl_decl);
  v_new := replace(v_new, v_anchor_coupon, v_repl_coupon);
  v_new := replace(v_new, v_anchor_cols, v_repl_cols);
  v_new := replace(v_new, v_anchor_vals, v_repl_vals);
  v_new := replace(v_new, v_anchor_ret, v_repl_ret);
  EXECUTE v_new;

  -- Postchecks on the restored body.
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure) INTO v_def;
  IF position('751:' in v_def) > 0
     OR position('_automatic_offer_discount' in v_def) > 0
     OR position('applied_offer_id' in v_def) > 0 THEN
    RAISE EXCEPTION '751 rollback postcheck: the restored create_order still carries 751 text';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0
     OR position('672: platform-wide fallback' in v_def) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_def) = 0
     OR position('checkout_group:' in v_def) = 0 THEN
    RAISE EXCEPTION '751 rollback postcheck: the restored create_order lost a block';
  END IF;
END;
$apply$;

DROP FUNCTION IF EXISTS public._automatic_offer_discount(uuid, jsonb);

ALTER TABLE public.orders
  DROP COLUMN IF EXISTS applied_offer_id;
