-- 772 — coupon reconciliation on a cash order.
--
-- A coupon already took money off the bill. Nothing downstream knew:
--   * the captain's goods obligation was the PRE-coupon subtotal, so he
--     remitted 9 EGP more than the customer ever gave him;
--   * the merchant's 3% was charged on the pre-coupon subtotal, so a shop
--     that funded its own coupon paid commission on money it never saw;
--   * a platform-funded coupon left the shop short by the coupon value with
--     nobody owing it.
--
-- The rule, per funder (coupons.merchant_id tells them apart, and
-- create_order sets orders.discount to the coupon's own discount, one
-- coupon per order):
--
--   merchant-funded  subtotal 90, coupon 9, customer pays 81 goods + 15 delivery
--     captain obligation          81.00  (what he actually collected)
--     merchant commission  3% of  81.00 = 2.43
--     shop net                    81.00 - 2.43 = 78.57
--
--   platform-funded  same numbers
--     captain obligation          81.00
--     merchant commission  3% of  90.00 = 2.70  (the platform paid that 9)
--     platform coupon credit      +9.00 into the shop's goods money
--     shop net                    81.00 + 9.00 - 2.70 = 87.30
--
-- A coupon never changes what the captain owes: his obligation is always the
-- goods money he actually holds.
--
-- Applies on top of 749 (the anchors below are 749's patched text; a missing
-- anchor fails loudly instead of patching the wrong body).
-- No top-level BEGIN/COMMIT.

-- ─── 1. who funded the coupon ────────────────────────────────────────────
-- NULL when there is no coupon, 0 when the shop funded it.
CREATE OR REPLACE FUNCTION public._order_platform_coupon(p_order uuid)
 RETURNS numeric LANGUAGE sql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
  SELECT COALESCE(o.discount, 0)
    FROM public.orders o
    JOIN public.coupons c ON c.id = o.coupon_id
   WHERE o.id = p_order AND c.merchant_id IS NULL;
$function$;
REVOKE ALL ON FUNCTION public._order_platform_coupon(uuid) FROM PUBLIC, anon, authenticated;

-- ─── 2. the shop's goods-money ledger learns a coupon kind ───────────────
DO $ck$
DECLARE c RECORD;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%stop_remittance_shortfall%' LOOP
    EXECUTE format('ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT %I', c.conname);
  END LOOP;
END
$ck$;
ALTER TABLE public.merchant_cash_ledger DROP CONSTRAINT IF EXISTS merchant_cash_ledger_kind_check;
ALTER TABLE public.merchant_cash_ledger ADD CONSTRAINT merchant_cash_ledger_kind_check
  CHECK (kind IN ('stop_remittance_shortfall', 'guarantee_payout', 'customer_refusal',
                  'merchant_borne_excess', 'adjust', 'payout', 'platform_coupon'));

-- ─── 3. the captain owes the goods money he collected, not the list price ─
DO $p_goods$
DECLARE v_def text; v_new text;
  v_a1 constant text := $q$        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0), 0);$q$;
  v_r1 constant text := $q$        -- 772: a coupon is money someone already took off the bill.
        -- The captain only ever collected the discounted goods, so his
        -- obligation is what he holds — never the pre-coupon subtotal.
        v_goods_pre := GREATEST(COALESCE(o.subtotal, 0) - COALESCE(o.discount, 0), 0);$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('772: a coupon is money' in v_def) > 0 THEN
    RAISE NOTICE '772: _record_order_settlement goods base already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a1, ''))) / length(v_a1) <> 1 THEN
      RAISE EXCEPTION '772: _record_order_settlement anchor (goods base) not found exactly once — is 749 applied?';
    END IF;
    v_new := replace(v_def, v_a1, v_r1);
    EXECUTE v_new;
  END IF;
END
$p_goods$;

-- ─── 4. the merchant commission base follows the funder ──────────────────
DO $p_base$
DECLARE v_def text; v_new text;
  v_a2 constant text := $q$      v_gross := COALESCE(o.subtotal, 0);$q$;
  v_r2 constant text := $q$      -- 772: a merchant-funded coupon means the shop set a lower
      -- price, so the platform charges its rate on what the customer actually
      -- paid for goods. A platform-funded coupon is the platform's own money,
      -- so the base stays the full goods value.
      v_gross := COALESCE(o.subtotal, 0);
      IF o.coupon_id IS NOT NULL AND COALESCE(o.discount, 0) > 0
         AND EXISTS (SELECT 1 FROM public.coupons c
                      WHERE c.id = o.coupon_id AND c.merchant_id IS NOT NULL) THEN
        v_gross := GREATEST(v_gross - o.discount, 0);
      END IF;$q$;
BEGIN
  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('772: a merchant-funded coupon means' in v_def) > 0 THEN
    RAISE NOTICE '772: _record_order_settlement commission base already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a2, ''))) / length(v_a2) <> 1 THEN
      RAISE EXCEPTION '772: _record_order_settlement anchor (commission base) not found exactly once — review by hand';
    END IF;
    v_new := replace(v_def, v_a2, v_r2);
    EXECUTE v_new;
  END IF;
END
$p_base$;

-- ─── 5. the QR-scan money moment: split the two bases, fund the coupon ───
DO $p_scan$
DECLARE v_def text; v_new text;
  v_a3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric;$q$;
  v_r3 constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_m_base numeric;$q$;
  v_a4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  v_mc := round(p_goods_total * v_mr / 100, 2);$q$;
  v_r4 constant text := $q$  v_mr := public._resolve_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));
  -- 772: the captain's base (p_goods_total) is what he collected. The
  -- merchant's base is that plus any coupon the platform funded, because the
  -- platform paid that money and still charges its rate on it.
  v_m_base := p_goods_total + COALESCE(public._order_platform_coupon(p_order), 0);
  v_mc := round(v_m_base * v_mr / 100, 2);$q$;
  v_a5 constant text := $q$  PERFORM public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);$q$;
  v_r5 constant text := $q$  PERFORM public._mwallet_post(p_merchant, 'commission', -v_mc, p_order, 'remittance QR scan', NULL);
  -- 772: a platform-funded coupon is the platform's share of the bill; pay it
  -- into the shop's goods money, once per order (_merchant_cash_credit is
  -- idempotent per (order, kind)).
  PERFORM public._merchant_cash_credit(p_merchant,
            COALESCE(public._order_platform_coupon(p_order), 0),
            p_order, 'platform_coupon', 'platform-funded coupon', NULL);$q$;
  v_a6 constant text := $q$          'order', p_order, p_goods_total, v_mr,
          v_mc, p_goods_total - v_mc, 'EGP', 'settled', now())$q$;
  v_r6 constant text := $q$          'order', p_order, v_m_base, v_mr,
          v_mc, v_m_base - v_mc, 'EGP', 'settled', now())$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('772: the captain''s base' in v_def) > 0 THEN
    RAISE NOTICE '772: _749_post_remittance_commissions already patched';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
      RAISE EXCEPTION '772: remittance anchor 1 (declare) not found exactly once';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
      RAISE EXCEPTION '772: remittance anchor 2 (merchant base) not found exactly once';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a5, ''))) / length(v_a5) <> 1 THEN
      RAISE EXCEPTION '772: remittance anchor 3 (merchant debit) not found exactly once';
    END IF;
    IF (length(v_def) - length(replace(v_def, v_a6, ''))) / length(v_a6) <> 1 THEN
      RAISE EXCEPTION '772: remittance anchor 4 (commission row) not found exactly once';
    END IF;
    v_new := replace(replace(replace(replace(v_def, v_a3, v_r3), v_a4, v_r4), v_a5, v_r5), v_a6, v_r6);
    EXECUTE v_new;
  END IF;
END
$p_scan$;

-- ─── 6. postchecks ───────────────────────────────────────────────────────
DO $post$
DECLARE v_def text;
BEGIN
  IF to_regprocedure('public._order_platform_coupon(uuid)') IS NULL THEN
    RAISE EXCEPTION '772 postcheck: _order_platform_coupon is missing';
  END IF;

  v_def := pg_get_functiondef('public._record_order_settlement(uuid)'::regprocedure);
  IF position('772: a coupon is money' in v_def) = 0 THEN
    RAISE EXCEPTION '772 postcheck: the captain goods base was not patched';
  END IF;
  IF position('772: a merchant-funded coupon means' in v_def) = 0 THEN
    RAISE EXCEPTION '772 postcheck: the merchant commission base was not patched';
  END IF;

  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('772: the captain''s base' in v_def) = 0 THEN
    RAISE EXCEPTION '772 postcheck: the remittance split was not patched';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
     WHERE conrelid = 'public.merchant_cash_ledger'::regclass AND contype = 'c'
       AND pg_get_constraintdef(oid) LIKE '%platform_coupon%') THEN
    RAISE EXCEPTION '772 postcheck: merchant_cash_ledger does not accept a platform_coupon row';
  END IF;
END
$post$;
