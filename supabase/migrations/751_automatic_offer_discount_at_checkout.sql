-- Migration 751: automatic offer discount applied at checkout (R5-OFF-02).
--
-- Root cause (Round 5 offers track, live test on prod 2026-12-04):
-- create_order computed v_discount ONLY inside the coupon-code branch
-- (redeem_coupon over public.coupons). It never read public.offers at all,
-- so a live automatic offer (is_automatic = true) with no coupon code
-- discounted nothing: order 53147cb0 came back subtotal 50, discount 0,
-- delivery_fee 15, total 65 — expected discount 5, total 60 with the live
-- 10% offer. The offers system and checkout pricing were two unconnected
-- systems; the offer was a promise the checkout never kept.
--
-- What this migration does:
--   A. orders.applied_offer_id uuid (no FK — mirrors coupon_id; a merchant
--      deleting an offer must never be blocked by past orders).
--   B. Helper public._automatic_offer_discount(p_merchant_id, p_lines):
--      the best live automatic offer for the merchant, or zero. An offer
--      counts only if is_active, is_automatic, discount_type percentage
--      (0 < value <= 100) or fixed (value > 0), inside its starts_at /
--      expires_at window, unscoped (branch_id/category_id NULL — checkout
--      carries no branch context), and its product_ids scope (empty = whole
--      order) intersects the order. The discount base is the matching
--      lines' subtotal; minimum_order is checked against that base;
--      maximum_discount caps the amount; the amount is capped at the base.
--      Best = largest amount; ties break by earliest created_at, then id.
--   C. create_order (live 10-arg body, post-673): anchor-gated text
--      surgery (673/705 precedent — no single repo file holds the live
--      text). With no coupon code, the helper's discount applies to the
--      goods subtotal; a coupon code wins and no offer stacks on it
--      (stacking is an owner decision, not part of this finding).
--      The applied offer id is stored on the order and returned as
--      'offer_id' in the create_order JSON.
--
-- Non-goals (separate packages, tracked elsewhere):
--   * Offer validation at creation (150 pct / -20 pct / 0 pct offers
--     creatable — R5-OFF-01 / R5-M02) and the approval workflow (R5-OFF-03,
--     H2/745): checkout never HONORS an invalid value (defense in depth
--     here), but creation-time validation + approval belong to H2.
--   * Coupon/offer stacking, branch/category-scoped offers, free-delivery
--     or buy-X-get-Y offer types, POS (pos_create_sale) discounts,
--     add_order_items re-pricing (discounts are computed at creation).
--   * The fake home banners (R5-OFF-05) — a separate content fix.
--
-- Interaction: 705 (selling units batch 2, open PR) also does anchor-gated
-- surgery on create_order, but on disjoint anchors (order_items insert);
-- the two surgeries compose in either order. 749 does not touch
-- create_order. The A0 gates below abort on any drift.
-- Rollback: supabase/rollback/751_automatic_offer_discount_at_checkout_rollback.sql.
-- No top-level BEGIN/COMMIT (migration_txn_lint.sh).

-- ─── A. orders.applied_offer_id ───
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS applied_offer_id uuid;
COMMENT ON COLUMN public.orders.applied_offer_id IS
  '751: the automatic offer applied at checkout (R5-OFF-02); NULL when no offer applied or a coupon was used. No FK — mirrors coupon_id; deleting an offer must never be blocked by past orders.';

-- ─── B. Helper: best live automatic offer for a priced order ───
CREATE OR REPLACE FUNCTION public._automatic_offer_discount(p_merchant_id uuid, p_lines jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_found jsonb;
BEGIN
  SELECT jsonb_build_object('discount', x.v_amount, 'offer_id', x.id)
    INTO v_found
    FROM (
      SELECT o.id, o.created_at,
             least(
               CASE WHEN o.discount_type = 'percentage'
                    THEN round(c.v_base * o.discount_value / 100.0, 2)
                    ELSE o.discount_value END,
               coalesce(o.maximum_discount, c.v_base),
               c.v_base) AS v_amount
        FROM public.offers o
        JOIN LATERAL (
          SELECT coalesce(sum((l->>'total_price')::numeric), 0) AS v_base
            FROM jsonb_array_elements(p_lines) l
           WHERE o.product_ids IS NULL
              OR jsonb_typeof(o.product_ids) <> 'array'
              OR jsonb_array_length(o.product_ids) = 0
              OR EXISTS (SELECT 1 FROM jsonb_array_elements_text(o.product_ids) pid WHERE pid = l->>'product_id')
        ) c ON true
       WHERE o.merchant_id = p_merchant_id
         AND o.is_active IS TRUE
         AND o.is_automatic IS TRUE
         AND o.discount_type IN ('percentage', 'fixed')
         AND ((o.discount_type = 'percentage' AND o.discount_value > 0 AND o.discount_value <= 100)
           OR (o.discount_type = 'fixed' AND o.discount_value > 0))
         AND (o.starts_at IS NULL OR o.starts_at <= now())
         AND (o.expires_at IS NULL OR o.expires_at > now())
         AND o.branch_id IS NULL
         AND o.category_id IS NULL
         AND c.v_base > 0
         AND c.v_base >= coalesce(o.minimum_order, 0)
    ) x
   ORDER BY x.v_amount DESC, x.created_at ASC, x.id ASC
   LIMIT 1;
  RETURN coalesce(v_found, jsonb_build_object('discount', 0, 'offer_id', NULL));
END;
$function$;
-- Internal helper: only SECURITY DEFINER callers (owned by postgres) use it.
REVOKE EXECUTE ON FUNCTION public._automatic_offer_discount(uuid, jsonb) FROM PUBLIC, anon, authenticated;

-- ─── C. create_order (10-arg): anchor-gated text surgery ───
-- The live 10-arg body is the 9-arg body (230/234/349/350/390/415, plus
-- 550 search_path, 623 wallet debit, 672 reach fallback) plus 673's
-- insertions. Anchors verified against the 415 body (each occurs exactly
-- once there) and the known post-415 surgeries (550/623/672/673/705 touch
-- none of these five anchors). Any drift aborts BEFORE any change.
DO $apply$
DECLARE
  v_def text;
  v_new text;
  v_n int;
  v_anchor_decl text := $a$  v_coupon_id uuid;$a$;
  v_repl_decl text := $a$  v_coupon_id uuid;
  v_offer jsonb;
  v_offer_id uuid;$a$;
  v_anchor_coupon text := $a$    v_discount := least(v_discount, v_subtotal);
  end if;

  v_total := v_subtotal + v_delivery_fee - v_discount;$a$;
  -- The inserted block must stay BYTE-IDENTICAL to the copy in
  -- supabase/rollback/751_automatic_offer_discount_at_checkout_rollback.sql
  -- (the rollback anchors on it), so it carries no comments beyond the
  -- 751 marker line itself.
  v_repl_coupon text := $a$    v_discount := least(v_discount, v_subtotal);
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
  v_anchor_cols text := $a$      stock_decremented, checkout_group_id
    ) values ($a$;
  v_repl_cols text := $a$      stock_decremented, checkout_group_id, applied_offer_id
    ) values ($a$;
  v_anchor_vals text := $a$      v_stock_touched, p_checkout_group_id
    )
    returning id into v_order_id;$a$;
  v_repl_vals text := $a$      v_stock_touched, p_checkout_group_id, v_offer_id
    )
    returning id into v_order_id;$a$;
  v_anchor_ret text := $a$    'discount', v_discount,
    'platform_credit_applied', v_credit,$a$;
  v_repl_ret text := $a$    'discount', v_discount,
    'offer_id', v_offer_id,
    'platform_credit_applied', v_credit,$a$;
BEGIN
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure) INTO v_def;
  IF v_def IS NULL THEN
    RAISE EXCEPTION '751 A0: the 10-arg create_order is missing';
  END IF;
  -- Idempotency: already applied (the 751 marker is in the body).
  IF position('751:' in v_def) > 0 THEN
    RAISE NOTICE '751: already applied';
    RETURN;
  END IF;
  -- Live-body markers (566/623/672/673): abort on drift, before any change.
  IF position('p_checkout_group_id' in v_def) = 0 THEN
    RAISE EXCEPTION '751 A0: create_order body has no checkout_group_id — not the 10-arg body, aborting';
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '751 A0: create_order lost the 566 key mandate — body drifted, aborting';
  END IF;
  IF position('672: platform-wide fallback' in v_def) = 0 THEN
    RAISE EXCEPTION '751 A0: create_order lost the 672 reach fallback — body drifted, aborting';
  END IF;
  IF position('INSUFFICIENT_WALLET_BALANCE' in v_def) = 0 THEN
    RAISE EXCEPTION '751 A0: create_order lost the 623 wallet debit — body drifted, aborting';
  END IF;
  IF position('checkout_group:' in v_def) = 0 THEN
    RAISE EXCEPTION '751 A0: create_order lost the 673 multi-store block — body drifted, aborting';
  END IF;
  -- Every edit anchor exactly once, still before any change.
  v_n := (length(v_def) - length(replace(v_def, v_anchor_decl, ''))) / length(v_anchor_decl);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 A0: create_order declare anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_coupon, ''))) / length(v_anchor_coupon);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 A0: create_order coupon anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_cols, ''))) / length(v_anchor_cols);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 A0: create_order insert-columns anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_vals, ''))) / length(v_anchor_vals);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 A0: create_order insert-values anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;
  v_n := (length(v_def) - length(replace(v_def, v_anchor_ret, ''))) / length(v_anchor_ret);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '751 A0: create_order return anchor occurs % times (expected 1) — body drifted', v_n;
  END IF;

  v_new := replace(v_def, v_anchor_decl, v_repl_decl);
  v_new := replace(v_new, v_anchor_coupon, v_repl_coupon);
  v_new := replace(v_new, v_anchor_cols, v_repl_cols);
  v_new := replace(v_new, v_anchor_vals, v_repl_vals);
  v_new := replace(v_new, v_anchor_ret, v_repl_ret);
  EXECUTE v_new;

  -- Postchecks on the installed body.
  SELECT pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure) INTO v_def;
  IF position('751:' in v_def) = 0
     OR position('_automatic_offer_discount' in v_def) = 0
     OR position('applied_offer_id' in v_def) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0
     OR position('672: platform-wide fallback' in v_def) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_def) = 0
     OR position('checkout_group:' in v_def) = 0 THEN
    RAISE EXCEPTION '751 postcheck: the rebuilt create_order lost a block';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '751 postcheck: authenticated lost EXECUTE on create_order';
  END IF;
  IF has_function_privilege('anon', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '751 postcheck: anon can execute create_order';
  END IF;
END;
$apply$;

-- ─── D. Postchecks: helper + column ───
DO $check$
BEGIN
  IF to_regprocedure('public._automatic_offer_discount(uuid,jsonb)') IS NULL THEN
    RAISE EXCEPTION '751 postcheck: _automatic_offer_discount is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'orders'
                    AND column_name = 'applied_offer_id') THEN
    RAISE EXCEPTION '751 postcheck: orders.applied_offer_id is missing';
  END IF;
END;
$check$;
